import Foundation
import Observation
import FFmpegCore

@MainActor
@Observable
final class AudioViewModel {
    var sources: [MediaInfo] = []
    var isProbing = false
    var probeError: String?

    var selectedPresetID: UUID?
    var mode: AudioOperationMode = .extract
    var audioCodec: AudioCodecOption = .aac
    var audioBitrate: String = "192k"
    var selectedAudioTrackIndex: Int = 0
    var filenameTemplate: String = FilenameTemplateEngine.defaultAudioTemplate
    var outputFolderURL: URL?

    var primarySource: MediaInfo? { sources.first }

    var resolvedExtension: String {
        if mode == .strip {
            return primarySource?.url.pathExtension.isEmpty == false ? primarySource!.url.pathExtension : "mp4"
        }
        switch audioCodec {
        case .aac: return "m4a"
        case .mp3: return "mp3"
        case .opus: return "ogg"
        case .flac: return "flac"
        case .pcm16: return "wav"
        case .copy:
            let codec = primarySource?.audioStreams.first(where: { $0.audioTrackIndex == selectedAudioTrackIndex })?.codecName.lowercased()
            switch codec {
            case "aac": return "m4a"
            case "mp3": return "mp3"
            case "opus": return "opus"
            case "flac": return "flac"
            default: return "mka"
            }
        case .none:
            return "m4a"
        }
    }

    var filenamePreview: String? {
        guard let first = primarySource else { return nil }
        return resolvedOutputURL(for: first, index: 1, preferredDirectory: first.url.deletingLastPathComponent()).lastPathComponent
    }

    func resolvedOutputURL(for source: MediaInfo, index: Int = 1, preferredDirectory: URL?) -> URL {
        let dir = outputFolderURL ?? preferredDirectory ?? source.url.deletingLastPathComponent()
        let ext = mode == .strip ? (source.url.pathExtension.isEmpty ? "mp4" : source.url.pathExtension) : resolvedExtension
        let effectiveTemplate = mode == .strip ? "{name}_muted" : filenameTemplate
        let context = FilenameTemplateContext(
            originalName: source.url.deletingPathExtension().lastPathComponent,
            codec: mode == .strip ? "muted" : audioCodec.rawValue,
            width: source.primaryVideo?.width,
            height: source.primaryVideo?.height,
            fps: source.primaryVideo?.frameRate,
            index: index
        )
        return FilenameTemplateEngine.resolveOutputURL(
            template: effectiveTemplate,
            context: context,
            extension: ext,
            directory: dir
        )
    }

    func outputDisplay(preferredDirectory: URL?) -> String {
        guard let first = sources.first else { return "" }
        if sources.count == 1 {
            return resolvedOutputURL(for: first, index: 1, preferredDirectory: preferredDirectory).path
        }
        let dir = outputFolderURL ?? preferredDirectory ?? first.url.deletingLastPathComponent()
        let preview = resolvedOutputURL(for: first, index: 1, preferredDirectory: dir).lastPathComponent
        return "\(dir.path)/\(preview) (+\(sources.count - 1) more)"
    }

    func loadURLs(_ urls: [URL], ffprobeURL: URL?) async {
        guard let ffprobeURL, !urls.isEmpty else { return }
        isProbing = true
        probeError = nil
        var loaded: [MediaInfo] = []
        for url in urls {
            if let info = try? await MediaProber.probe(url: url, ffprobeURL: ffprobeURL) {
                loaded.append(info)
            }
        }
        sources = loaded
        selectedAudioTrackIndex = 0
        if loaded.isEmpty {
            probeError = "Could not probe selected file(s)."
        }
        isProbing = false
    }

    func restore(from spec: AudioOperationSpec, ffprobeURL: URL?) async {
        mode = spec.mode
        audioCodec = spec.audioCodec
        audioBitrate = spec.audioBitrate ?? ""
        selectedAudioTrackIndex = spec.audioTrackIndex
        if FileManager.default.fileExists(atPath: spec.inputURL.path) {
            await loadURLs([spec.inputURL], ffprobeURL: ffprobeURL)
        }
    }

    func applyPreset(_ preset: SavedPreset) {
        guard case .audio(let s) = preset.payload else { return }
        selectedPresetID = preset.id
        mode = s.mode
        audioCodec = s.audioCodec
        audioBitrate = s.audioBitrate ?? ""
    }

    func previewPlan(preferredDirectory: URL?, collisionPolicy: FileCollisionPolicy) -> Result<ExecutionPlan, Error>? {
        guard let first = primarySource else { return nil }
        do {
            let spec = AudioOperationSpec(
                inputURL: first.url,
                outputURL: resolvedOutputURL(for: first, index: 1, preferredDirectory: preferredDirectory),
                mode: mode,
                audioCodec: audioCodec,
                audioBitrate: audioBitrate.isEmpty ? nil : audioBitrate,
                audioTrackIndex: selectedAudioTrackIndex,
                expectedDuration: first.duration
            )
            return .success(try ExecutionPlanner.plan(audio: spec, collisionPolicy: collisionPolicy))
        } catch {
            return .failure(error)
        }
    }

    func enqueueJobs(appState: AppState) throws {
        let preferredDir = appState.settings.preferredOutputDirectory
        let policy = appState.settings.collisionPolicy

        var reservedPaths = Set(
            appState.jobQueue.jobs
                .filter { !$0.status.isFinished }
                .flatMap(\.plan.outputURLs)
                .map(\.path)
        )

        for (idx, source) in sources.enumerated() {
            let proposedURL = resolvedOutputURL(for: source, index: idx + 1, preferredDirectory: preferredDir)
            let outputURL = OutputPathResolver.resolve(
                proposedURL: proposedURL,
                policy: policy,
                fileExists: { FileManager.default.fileExists(atPath: $0.path) || reservedPaths.contains($0.path) }
            )
            reservedPaths.insert(outputURL.path)
            let spec = AudioOperationSpec(
                inputURL: source.url,
                outputURL: outputURL,
                mode: mode,
                audioCodec: audioCodec,
                audioBitrate: audioBitrate.isEmpty ? nil : audioBitrate,
                audioTrackIndex: selectedAudioTrackIndex,
                expectedDuration: source.duration
            )
            let plan = try ExecutionPlanner.plan(audio: spec, collisionPolicy: .overwrite)
            appState.enqueue(plan: plan, workspace: .audio, originSpec: .audio(spec))
        }
    }
}

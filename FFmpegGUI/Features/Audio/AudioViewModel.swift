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

    func resolvedOutputURL(for source: MediaInfo, preferredDirectory: URL?) -> URL {
        let dir = outputFolderURL ?? preferredDirectory ?? source.url.deletingLastPathComponent()
        let suffix = mode == .strip ? "muted" : "audio"
        let ext = mode == .strip ? (source.url.pathExtension.isEmpty ? "mp4" : source.url.pathExtension) : resolvedExtension
        return OutputPathResolver.suggestedOutputURL(for: source.url, suffix: suffix, extension: ext, preferredFolder: dir)
    }

    func outputDisplay(preferredDirectory: URL?) -> String {
        guard let first = sources.first else { return "" }
        if sources.count == 1 {
            return resolvedOutputURL(for: first, preferredDirectory: preferredDirectory).path
        }
        let dir = outputFolderURL ?? preferredDirectory ?? first.url.deletingLastPathComponent()
        return "\(dir.path) (\(sources.count) files)"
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
                outputURL: resolvedOutputURL(for: first, preferredDirectory: preferredDirectory),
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

        for source in sources {
            let spec = AudioOperationSpec(
                inputURL: source.url,
                outputURL: resolvedOutputURL(for: source, preferredDirectory: preferredDir),
                mode: mode,
                audioCodec: audioCodec,
                audioBitrate: audioBitrate.isEmpty ? nil : audioBitrate,
                audioTrackIndex: selectedAudioTrackIndex,
                expectedDuration: source.duration
            )
            let plan = try ExecutionPlanner.plan(audio: spec, collisionPolicy: policy)
            appState.enqueue(plan: plan, workspace: .audio)
        }
    }
}

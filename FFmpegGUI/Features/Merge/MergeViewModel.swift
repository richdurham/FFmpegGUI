import Foundation
import Observation
import FFmpegCore

@MainActor
@Observable
final class MergeViewModel {
    var clips: [MediaInfo] = []
    var analysis: MergeAnalysis?
    var isAnalyzing = false
    var analyzeError: String?

    var normalize = false
    var targetWidthText = "1920"
    var targetHeightText = "1080"
    var targetFPS: Double = 30
    var fitMode: ResizeFitMode = .fitPad
    var videoCodec: VideoCodecOption = .h264
    var audioCodec: AudioCodecOption = .aac
    var useHardwareAcceleration = true
    var qualityCRF: Int = 20
    var customOutputURL: URL?

    func resolvedOutputURL(preferredDirectory: URL?) -> URL? {
        if let customOutputURL { return customOutputURL }
        guard let first = clips.first else { return nil }
        let ext = normalize ? "mp4" : (first.url.pathExtension.isEmpty ? "mp4" : first.url.pathExtension)
        return OutputPathResolver.suggestedOutputURL(
            for: first.url,
            suffix: "merged",
            extension: ext,
            preferredFolder: preferredDirectory
        )
    }

    func addURLs(_ urls: [URL], ffprobeURL: URL?) async {
        guard let ffprobeURL, !urls.isEmpty else { return }
        isAnalyzing = true
        analyzeError = nil
        var combined = clips.map(\.url)
        for url in urls where !combined.contains(url) {
            combined.append(url)
        }
        await reanalyze(urls: combined, ffprobeURL: ffprobeURL)
    }

    func moveClips(from source: IndexSet, to destination: Int) {
        clips.move(fromOffsets: source, toOffset: destination)
        analysis = MergeAnalyzer.summarize(clips: clips)
    }

    func removeClip(_ clip: MediaInfo) {
        clips.removeAll { $0.id == clip.id }
        if clips.isEmpty {
            analysis = nil
            customOutputURL = nil
        } else {
            let summary = MergeAnalyzer.summarize(clips: clips)
            analysis = summary
            normalize = !summary.canStreamCopy
        }
    }

    func clearAll() {
        clips.removeAll()
        analysis = nil
        customOutputURL = nil
    }

    func applyFix(_ action: FixAction) {
        if case .enableMergeNormalization(let w, let h, let mode) = action.kind {
            normalize = true
            targetWidthText = "\(w)"
            targetHeightText = "\(h)"
            fitMode = mode
        }
    }

    func applyResolutionChoice(width: Int, height: Int) {
        normalize = true
        targetWidthText = "\(width)"
        targetHeightText = "\(height)"
    }

    func previewPlan(
        capabilities: EncoderCapabilities?,
        preferredDirectory: URL?,
        collisionPolicy: FileCollisionPolicy
    ) -> Result<ExecutionPlan, Error>? {
        guard clips.count >= 2, let outputURL = resolvedOutputURL(preferredDirectory: preferredDirectory) else {
            return nil
        }
        do {
            let spec = makeSpec(outputURL: outputURL)
            let plan = try ExecutionPlanner.plan(
                merge: spec,
                capabilities: capabilities,
                collisionPolicy: collisionPolicy
            )
            return .success(plan)
        } catch {
            return .failure(error)
        }
    }

    func restore(from spec: MergeSpec) {
        clips = spec.clipInfos
        let summary = MergeAnalyzer.summarize(clips: clips)
        analysis = summary
        normalize = spec.normalize
        targetWidthText = "\(spec.targetWidth)"
        targetHeightText = "\(spec.targetHeight)"
        targetFPS = spec.targetFrameRate
        fitMode = spec.fitMode
        videoCodec = spec.videoCodec
        audioCodec = spec.audioCodec
        useHardwareAcceleration = spec.useHardwareAcceleration
        qualityCRF = spec.qualityCRF
        customOutputURL = spec.outputURL
    }

    func enqueueJob(appState: AppState) throws {
        guard let outputURL = resolvedOutputURL(preferredDirectory: appState.settings.preferredOutputDirectory) else { return }
        let spec = makeSpec(outputURL: outputURL)
        let plan = try ExecutionPlanner.plan(
            merge: spec,
            capabilities: appState.capabilities,
            collisionPolicy: appState.settings.collisionPolicy
        )
        appState.enqueue(plan: plan, workspace: .merge, originSpec: .merge(spec))
    }

    private func reanalyze(urls: [URL], ffprobeURL: URL) async {
        do {
            let result = try await MergeAnalyzer.analyze(urls: urls, ffprobeURL: ffprobeURL)
            clips = result.clips
            analysis = result
            targetWidthText = "\(result.mostCommonWidth)"
            targetHeightText = "\(result.mostCommonHeight)"
            targetFPS = result.targetFrameRate
            normalize = !result.canStreamCopy
        } catch {
            analyzeError = error.localizedDescription
        }
        isAnalyzing = false
    }

    private func makeSpec(outputURL: URL) -> MergeSpec {
        MergeSpec(
            clipInfos: clips,
            outputURL: outputURL,
            normalize: normalize,
            targetWidth: Int(targetWidthText) ?? 1920,
            targetHeight: Int(targetHeightText) ?? 1080,
            targetFrameRate: targetFPS,
            fitMode: fitMode,
            videoCodec: videoCodec,
            audioCodec: audioCodec,
            useHardwareAcceleration: useHardwareAcceleration,
            qualityCRF: qualityCRF
        )
    }
}

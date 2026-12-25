import Foundation
import Observation
import FFmpegCore

@MainActor
@Observable
final class GifMakerViewModel {
    var source: MediaInfo?
    var isProbing = false
    var probeError: String?

    var selectedPresetID: UUID?
    var format: AnimatedLoopFormat = .gif
    var fps: Double = 15
    var widthText: String = "640"
    var startText: String = ""
    var endText: String = ""
    var loopCount: Int = 0
    var gifMaxColors: Int = 256
    var gifDither: GifDither = .sierra2_4a
    var gifStatsMode: GifStatsMode = .diff
    var webpQuality: Int = 80
    var webpLossless = false
    var customOutputURL: URL?

    func resolvedOutputURL(preferredDirectory: URL?) -> URL? {
        if let customOutputURL {
            return customOutputURL.deletingPathExtension().appendingPathExtension(format.fileExtension)
        }
        guard let source else { return nil }
        return OutputPathResolver.suggestedOutputURL(
            for: source.url,
            suffix: "loop",
            extension: format.fileExtension,
            preferredFolder: preferredDirectory
        )
    }

    func loadFile(_ url: URL, ffprobeURL: URL?) async {
        guard let ffprobeURL else {
            probeError = "FFprobe is not configured."
            return
        }
        isProbing = true
        probeError = nil
        customOutputURL = nil
        do {
            source = try await MediaProber.probe(url: url, ffprobeURL: ffprobeURL)
        } catch {
            source = nil
            probeError = error.localizedDescription
        }
        isProbing = false
    }

    func applyPreset(_ preset: SavedPreset) {
        guard case .animatedLoop(let s) = preset.payload else { return }
        selectedPresetID = preset.id
        format = s.format
        fps = s.fps
        widthText = s.width.map(String.init) ?? ""
        gifMaxColors = s.gifMaxColors
        gifDither = s.gifDither
        gifStatsMode = s.gifStatsMode
    }

    func previewPlan(
        capabilities: EncoderCapabilities?,
        preferredDirectory: URL?,
        collisionPolicy: FileCollisionPolicy
    ) -> Result<ExecutionPlan, Error>? {
        guard let source, let outURL = resolvedOutputURL(preferredDirectory: preferredDirectory) else { return nil }
        do {
            let spec = makeSpec(source: source, outputURL: outURL)
            return .success(
                try ExecutionPlanner.plan(
                    animatedLoop: spec,
                    capabilities: capabilities,
                    collisionPolicy: collisionPolicy
                )
            )
        } catch {
            return .failure(error)
        }
    }

    func restore(from spec: AnimatedLoopSpec, ffprobeURL: URL?) async {
        format = spec.format
        fps = spec.fps
        widthText = spec.width.map(String.init) ?? ""
        startText = spec.startSeconds.map { ArgumentTokenizer.formatTimecode($0) } ?? ""
        endText = spec.endSeconds.map { ArgumentTokenizer.formatTimecode($0) } ?? ""
        loopCount = spec.loopCount
        gifMaxColors = spec.gifMaxColors
        gifDither = spec.gifDither
        gifStatsMode = spec.gifStatsMode
        webpQuality = spec.webpQuality
        webpLossless = spec.webpLossless
        customOutputURL = spec.outputURL
        if FileManager.default.fileExists(atPath: spec.inputURL.path) {
            await loadFile(spec.inputURL, ffprobeURL: ffprobeURL)
            customOutputURL = spec.outputURL
        }
    }

    func enqueueJob(appState: AppState) throws {
        guard let source,
              let outURL = resolvedOutputURL(preferredDirectory: appState.settings.preferredOutputDirectory) else { return }
        let spec = makeSpec(source: source, outputURL: outURL)
        let plan = try ExecutionPlanner.plan(
            animatedLoop: spec,
            capabilities: appState.capabilities,
            collisionPolicy: appState.settings.collisionPolicy
        )
        appState.enqueue(plan: plan, workspace: .gifMaker, originSpec: .animatedLoop(spec))
    }

    private func makeSpec(source: MediaInfo, outputURL: URL) -> AnimatedLoopSpec {
        AnimatedLoopSpec(
            inputURL: source.url,
            outputURL: outputURL,
            format: format,
            fps: fps,
            width: Int(widthText),
            startSeconds: ArgumentTokenizer.parseTimecode(startText),
            endSeconds: ArgumentTokenizer.parseTimecode(endText),
            loopCount: loopCount,
            gifMaxColors: gifMaxColors,
            gifDither: gifDither,
            gifStatsMode: gifStatsMode,
            webpQuality: webpQuality,
            webpLossless: webpLossless,
            sourceDuration: source.duration
        )
    }
}

import Foundation
import Observation
import FFmpegCore

@MainActor
@Observable
final class ConvertViewModel {
    var sources: [MediaInfo] = []
    var isProbing = false
    var probeError: String?

    var selectedPresetID: UUID? = PresetStore.builtInPresets.first?.id
    var container: ContainerFormat = .mp4
    var videoCodec: VideoCodecOption = .h264
    var audioCodec: AudioCodecOption = .aac
    var useHardwareAcceleration = true
    var useTargetBitrate = false
    var qualityCRF: Int = 22
    var targetVideoBitrate: String = "4M"
    var softwarePreset: SoftwareEncodingPreset = .medium
    var audioBitrate: String = "192k"

    var resizeEnabled = false
    var targetWidthText = ""
    var targetHeightText = ""
    var lockAspectRatio = true
    var fitMode: ResizeFitMode = .scale
    var padColor = "black"
    var scaleAlgorithm: ScaleAlgorithm = .lanczos
    var oddDimensionFix: OddDimensionFix = .scaleEven
    var transform: VideoTransform = .none
    var frameRateText = ""
    var fastStart = true
    var customExtraArgs = ""

    var customOutputURL: URL?
    var batchOutputFolderURL: URL?

    var isBatchMode: Bool { sources.count > 1 }
    var primarySource: MediaInfo? { sources.first }

    var warnings: [MediaWarning] {
        guard let primarySource, !container.isAudioOnly else { return [] }
        return MediaProber.warningsForConvert(
            media: primarySource,
            videoCodec: videoCodec,
            resizeEnabled: resizeEnabled,
            oddFix: oddDimensionFix
        )
    }

    func resolvedOutputPathDisplay(preferredDirectory: URL?) -> String {
        if isBatchMode {
            if let folder = batchOutputFolderURL ?? preferredDirectory ?? sources.first?.url.deletingLastPathComponent() {
                return "\(folder.path) (\(sources.count) files)"
            }
            return ""
        }
        return resolvedSingleOutputURL(preferredDirectory: preferredDirectory)?.path ?? ""
    }

    func resolvedSingleOutputURL(preferredDirectory: URL?) -> URL? {
        if let customOutputURL {
            return customOutputURL.deletingPathExtension().appendingPathExtension(container.rawValue)
        }
        guard let source = primarySource else { return nil }
        return OutputPathResolver.suggestedOutputURL(
            for: source.url,
            suffix: "converted",
            extension: container.rawValue,
            preferredFolder: preferredDirectory
        )
    }

    func loadURLs(_ urls: [URL], ffprobeURL: URL?) async {
        guard let ffprobeURL, !urls.isEmpty else {
            if ffprobeURL == nil {
                probeError = "FFprobe is not available. Configure FFmpeg in Settings."
            }
            return
        }

        isProbing = true
        probeError = nil
        customOutputURL = nil

        var loaded: [MediaInfo] = []
        var errors: [String] = []
        for url in urls {
            do {
                let info = try await MediaProber.probe(url: url, ffprobeURL: ffprobeURL)
                loaded.append(info)
            } catch {
                errors.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }

        sources = loaded
        if !errors.isEmpty {
            probeError = errors.joined(separator: "\n")
        }
        if let video = primarySource?.primaryVideo {
            if targetWidthText.isEmpty && targetHeightText.isEmpty {
                targetWidthText = "\(video.width)"
                targetHeightText = "\(video.height)"
            }
        }
        isProbing = false
    }

    func removeSource(_ info: MediaInfo) {
        sources.removeAll { $0.id == info.id }
        if sources.isEmpty {
            customOutputURL = nil
        }
    }

    func clearSources() {
        sources.removeAll()
        customOutputURL = nil
        probeError = nil
    }

    func updateWidth(_ newValue: String) {
        targetWidthText = newValue
        guard lockAspectRatio,
              let video = primarySource?.primaryVideo,
              let w = Int(newValue), w > 0,
              video.height > 0 else { return }
        let rawH = Int((Double(w) / video.aspectRatio).rounded())
        let evenH = max(2, rawH - (rawH % 2))
        targetHeightText = "\(evenH)"
    }

    func updateHeight(_ newValue: String) {
        targetHeightText = newValue
        guard lockAspectRatio,
              let video = primarySource?.primaryVideo,
              let h = Int(newValue), h > 0,
              video.width > 0 else { return }
        let rawW = Int((Double(h) * video.aspectRatio).rounded())
        let evenW = max(2, rawW - (rawW % 2))
        targetWidthText = "\(evenW)"
    }

    func applyPresetSize(width: Int, height: Int) {
        resizeEnabled = true
        lockAspectRatio = false
        targetWidthText = "\(width)"
        targetHeightText = "\(height)"
    }

    func applyFix(_ action: FixAction) {
        switch action.kind {
        case .scaleToEven:
            oddDimensionFix = .scaleEven
        case .cropToEven:
            oddDimensionFix = .crop1px
        case .padToEven:
            oddDimensionFix = .pad1px
        default:
            break
        }
    }

    func applyPreset(_ preset: SavedPreset) {
        guard case .convert(let s) = preset.payload else { return }
        selectedPresetID = preset.id
        container = s.container
        videoCodec = s.videoCodec
        audioCodec = s.audioCodec
        useHardwareAcceleration = s.useHardwareAcceleration
        switch s.quality {
        case .crf(let value):
            useTargetBitrate = false
            qualityCRF = value
        case .bitrate(let value):
            useTargetBitrate = true
            targetVideoBitrate = value
        }
        softwarePreset = s.softwarePreset
        audioBitrate = s.audioBitrate ?? ""
        resizeEnabled = s.resizeEnabled
        if let w = s.targetWidth { targetWidthText = "\(w)" }
        if let h = s.targetHeight { targetHeightText = "\(h)" }
        fitMode = s.fitMode
        scaleAlgorithm = s.scaleAlgorithm
        oddDimensionFix = s.oddDimensionFix
        fastStart = s.fastStart
        customExtraArgs = s.customExtraArgs
    }

    func makePresetSettings() -> ConvertPresetSettings {
        ConvertPresetSettings(
            container: container,
            videoCodec: videoCodec,
            audioCodec: audioCodec,
            useHardwareAcceleration: useHardwareAcceleration,
            quality: useTargetBitrate ? .bitrate(targetVideoBitrate) : .crf(qualityCRF),
            softwarePreset: softwarePreset,
            audioBitrate: audioBitrate.isEmpty ? nil : audioBitrate,
            resizeEnabled: resizeEnabled,
            targetWidth: Int(targetWidthText),
            targetHeight: Int(targetHeightText),
            fitMode: fitMode,
            scaleAlgorithm: scaleAlgorithm,
            oddDimensionFix: oddDimensionFix,
            fastStart: fastStart,
            customExtraArgs: customExtraArgs
        )
    }

    func previewPlan(
        capabilities: EncoderCapabilities?,
        preferredDirectory: URL?,
        collisionPolicy: FileCollisionPolicy
    ) -> Result<ExecutionPlan, Error>? {
        guard let source = primarySource else { return nil }
        do {
            let outputURL = resolvedSingleOutputURL(preferredDirectory: preferredDirectory)
                ?? source.url.deletingPathExtension().appendingPathExtension(container.rawValue)
            let spec = makeSpec(for: source, outputURL: outputURL)
            let plan = try ExecutionPlanner.plan(
                convert: spec,
                capabilities: capabilities,
                collisionPolicy: collisionPolicy
            )
            return .success(plan)
        } catch {
            return .failure(error)
        }
    }

    func enqueueJobs(appState: AppState) throws {
        let preferredDir = appState.settings.preferredOutputDirectory
        let policy = appState.settings.collisionPolicy

        if isBatchMode {
            let targetDir = batchOutputFolderURL ?? preferredDir
            for source in sources {
                let outputURL = OutputPathResolver.suggestedOutputURL(
                    for: source.url,
                    suffix: "converted",
                    extension: container.rawValue,
                    preferredFolder: targetDir
                )
                let spec = makeSpec(for: source, outputURL: outputURL)
                let plan = try ExecutionPlanner.plan(
                    convert: spec,
                    capabilities: appState.capabilities,
                    collisionPolicy: policy
                )
                appState.enqueue(plan: plan, workspace: .convert)
            }
        } else if let source = primarySource,
                  let outputURL = resolvedSingleOutputURL(preferredDirectory: preferredDir) {
            let spec = makeSpec(for: source, outputURL: outputURL)
            let plan = try ExecutionPlanner.plan(
                convert: spec,
                capabilities: appState.capabilities,
                collisionPolicy: policy
            )
            appState.enqueue(plan: plan, workspace: .convert)
        }
    }

    private func makeSpec(for source: MediaInfo, outputURL: URL) -> ConvertSpec {
        ConvertSpec(
            inputURL: source.url,
            outputURL: outputURL,
            container: container,
            videoCodec: videoCodec,
            audioCodec: audioCodec,
            useHardwareAcceleration: useHardwareAcceleration,
            quality: useTargetBitrate ? .bitrate(targetVideoBitrate) : .crf(qualityCRF),
            softwarePreset: softwarePreset,
            audioBitrate: audioBitrate.isEmpty ? nil : audioBitrate,
            resizeEnabled: resizeEnabled,
            targetWidth: Int(targetWidthText),
            targetHeight: Int(targetHeightText),
            fitMode: fitMode,
            padColor: padColor,
            scaleAlgorithm: scaleAlgorithm,
            oddDimensionFix: oddDimensionFix,
            transform: transform,
            frameRateOverride: Double(frameRateText),
            fastStart: fastStart,
            customExtraArgs: customExtraArgs,
            expectedDuration: source.duration,
            hasAudioStream: source.hasAudio
        )
    }
}

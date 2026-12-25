import Foundation
import Observation
import FFmpegCore

enum ConvertQualityInputMode: String, CaseIterable, Identifiable {
    case crf = "Quality (CRF)"
    case bitrate = "Target Bitrate"
    case targetSize = "Fit Under Size"

    var id: String { rawValue }
}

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
    var qualityInputMode: ConvertQualityInputMode = .crf
    var qualityCRF: Int = 22
    var targetVideoBitrate: String = "4M"
    var targetSizePreset: TargetSizePreset = .discord8MB
    var customTargetSizeMB: Double = 15.0
    var softwarePreset: SoftwareEncodingPreset = .medium
    var audioBitrate: String = "192k"
    var filenameTemplate: String = FilenameTemplateEngine.defaultConvertTemplate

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

    var effectiveTargetSizeMB: Double {
        targetSizePreset.megabytes ?? max(0.5, customTargetSizeMB)
    }

    var targetSizeCalculation: TargetSizeCalculation? {
        guard qualityInputMode == .targetSize,
              !container.isAudioOnly,
              videoCodec != .copy,
              let source = primarySource,
              let duration = source.duration else {
            return nil
        }
        let targetH = resizeEnabled ? Int(targetHeightText) : source.primaryVideo?.height
        let targetW = resizeEnabled ? Int(targetWidthText) : source.primaryVideo?.width
        return TargetSizeCalculator.calculate(
            targetMegabytes: effectiveTargetSizeMB,
            durationSeconds: duration,
            sourceWidth: targetW,
            sourceHeight: targetH,
            hasAudio: source.hasAudio && audioCodec != .none
        )
    }

    var warnings: [MediaWarning] {
        guard let primarySource, !container.isAudioOnly else { return [] }
        var list = MediaProber.warningsForConvert(
            media: primarySource,
            videoCodec: videoCodec,
            resizeEnabled: resizeEnabled,
            oddFix: oddDimensionFix
        )
        if let calcWarning = targetSizeCalculation?.warning {
            list.append(calcWarning)
        }
        return list
    }

    var batchFilenamePreview: String? {
        guard let source = primarySource else { return nil }
        return templateOutputURL(for: source, index: 1, directory: source.url.deletingLastPathComponent()).lastPathComponent
    }

    func resolvedOutputPathDisplay(preferredDirectory: URL?) -> String {
        if isBatchMode {
            if let folder = batchOutputFolderURL ?? preferredDirectory ?? sources.first?.url.deletingLastPathComponent() {
                if let preview = batchFilenamePreview {
                    return "\(folder.path)/\(preview) (+\(sources.count - 1) more)"
                }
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
        let dir = preferredDirectory ?? source.url.deletingLastPathComponent()
        return templateOutputURL(for: source, index: 1, directory: dir)
    }

    func templateOutputURL(for source: MediaInfo, index: Int, directory: URL) -> URL {
        let outW = resizeEnabled ? Int(targetWidthText) : source.primaryVideo?.width
        let outH = resizeEnabled ? Int(targetHeightText) : source.primaryVideo?.height
        let outFPS = Double(frameRateText) ?? source.primaryVideo?.frameRate
        let context = FilenameTemplateContext(
            originalName: source.url.deletingPathExtension().lastPathComponent,
            codec: container.isAudioOnly ? audioCodec.ffmpegEncoder : videoCodec.rawValue,
            width: outW,
            height: outH,
            fps: outFPS,
            index: index
        )
        return FilenameTemplateEngine.resolveOutputURL(
            template: filenameTemplate,
            context: context,
            extension: container.rawValue,
            directory: directory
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

    func restore(from spec: ConvertSpec, ffprobeURL: URL?) async {
        container = spec.container
        videoCodec = spec.videoCodec
        audioCodec = spec.audioCodec
        useHardwareAcceleration = spec.useHardwareAcceleration
        switch spec.quality {
        case .crf(let crf):
            qualityInputMode = .crf
            qualityCRF = crf
        case .bitrate(let br):
            qualityInputMode = .bitrate
            targetVideoBitrate = br
        }
        softwarePreset = spec.softwarePreset
        audioBitrate = spec.audioBitrate ?? ""
        resizeEnabled = spec.resizeEnabled
        targetWidthText = spec.targetWidth.map(String.init) ?? ""
        targetHeightText = spec.targetHeight.map(String.init) ?? ""
        fitMode = spec.fitMode
        padColor = spec.padColor
        scaleAlgorithm = spec.scaleAlgorithm
        oddDimensionFix = spec.oddDimensionFix
        transform = spec.transform
        frameRateText = spec.frameRateOverride.map { String(format: "%.2g", $0) } ?? ""
        fastStart = spec.fastStart
        customExtraArgs = spec.customExtraArgs
        customOutputURL = spec.outputURL
        selectedPresetID = nil

        if FileManager.default.fileExists(atPath: spec.inputURL.path) {
            await loadURLs([spec.inputURL], ffprobeURL: ffprobeURL)
            customOutputURL = spec.outputURL
        }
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
        case .downscaleToHeight(let h):
            resizeEnabled = true
            lockAspectRatio = true
            if let video = primarySource?.primaryVideo, video.height > 0 {
                let rawW = Int((Double(h) * video.aspectRatio).rounded())
                let evenW = max(2, rawW - (rawW % 2))
                targetWidthText = "\(evenW)"
            } else {
                targetWidthText = ""
            }
            targetHeightText = "\(h)"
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
            qualityInputMode = .crf
            qualityCRF = value
        case .bitrate(let value):
            qualityInputMode = .bitrate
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
        let quality: QualityMode
        switch qualityInputMode {
        case .crf: quality = .crf(qualityCRF)
        case .bitrate: quality = .bitrate(targetVideoBitrate)
        case .targetSize: quality = .bitrate(targetSizeCalculation?.videoBitrateArgument ?? targetVideoBitrate)
        }
        return ConvertPresetSettings(
            container: container,
            videoCodec: videoCodec,
            audioCodec: audioCodec,
            useHardwareAcceleration: useHardwareAcceleration,
            quality: quality,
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

        var reservedPaths = Set(
            appState.jobQueue.jobs
                .filter { !$0.status.isFinished }
                .flatMap(\.plan.outputURLs)
                .map(\.path)
        )

        if isBatchMode {
            for (idx, source) in sources.enumerated() {
                let targetDir = batchOutputFolderURL ?? preferredDir ?? source.url.deletingLastPathComponent()
                let proposedURL = templateOutputURL(for: source, index: idx + 1, directory: targetDir)
                let outputURL = OutputPathResolver.resolve(
                    proposedURL: proposedURL,
                    policy: policy,
                    fileExists: { FileManager.default.fileExists(atPath: $0.path) || reservedPaths.contains($0.path) }
                )
                reservedPaths.insert(outputURL.path)
                let spec = makeSpec(for: source, outputURL: outputURL)
                let plan = try ExecutionPlanner.plan(
                    convert: spec,
                    capabilities: appState.capabilities,
                    collisionPolicy: .overwrite
                )
                appState.enqueue(plan: plan, workspace: .convert, originSpec: .convert(spec))
            }
        } else if let source = primarySource,
                  let proposedURL = resolvedSingleOutputURL(preferredDirectory: preferredDir) {
            let outputURL = OutputPathResolver.resolve(
                proposedURL: proposedURL,
                policy: policy,
                fileExists: { FileManager.default.fileExists(atPath: $0.path) || reservedPaths.contains($0.path) }
            )
            let spec = makeSpec(for: source, outputURL: outputURL)
            let plan = try ExecutionPlanner.plan(
                convert: spec,
                capabilities: appState.capabilities,
                collisionPolicy: .overwrite
            )
            appState.enqueue(plan: plan, workspace: .convert, originSpec: .convert(spec))
        }
    }

    private func makeSpec(for source: MediaInfo, outputURL: URL) -> ConvertSpec {
        let resolvedQuality: QualityMode
        var resolvedAudioBitrate = audioBitrate.isEmpty ? nil : audioBitrate

        switch qualityInputMode {
        case .crf:
            resolvedQuality = .crf(qualityCRF)
        case .bitrate:
            resolvedQuality = .bitrate(targetVideoBitrate)
        case .targetSize:
            if let duration = source.duration,
               let calc = TargetSizeCalculator.calculate(
                   targetMegabytes: effectiveTargetSizeMB,
                   durationSeconds: duration,
                   sourceWidth: resizeEnabled ? Int(targetWidthText) : source.primaryVideo?.width,
                   sourceHeight: resizeEnabled ? Int(targetHeightText) : source.primaryVideo?.height,
                   hasAudio: source.hasAudio && audioCodec != .none
               ) {
                resolvedQuality = .bitrate(calc.videoBitrateArgument)
                if source.hasAudio && audioCodec != .none && audioCodec.supportsBitrate {
                    resolvedAudioBitrate = calc.audioBitrateArgument
                }
            } else {
                resolvedQuality = .bitrate(targetVideoBitrate)
            }
        }

        return ConvertSpec(
            inputURL: source.url,
            outputURL: outputURL,
            container: container,
            videoCodec: videoCodec,
            audioCodec: audioCodec,
            useHardwareAcceleration: useHardwareAcceleration,
            quality: resolvedQuality,
            softwarePreset: softwarePreset,
            audioBitrate: resolvedAudioBitrate,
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

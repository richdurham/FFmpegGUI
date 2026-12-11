import Foundation
import Observation
import FFmpegCore

enum ImageSequenceDirection: String, CaseIterable, Identifiable {
    case imagesToVideo = "Images → Video"
    case videoToImages = "Video → Images"

    var id: String { rawValue }
}

@MainActor
@Observable
final class ImageSequenceViewModel {
    var direction: ImageSequenceDirection = .imagesToVideo

    // Images -> Video state
    var selectedPresetID: UUID?
    var imageAnalysis: ImageSequenceAnalysis?
    var isProbingImages = false
    var imageProbeError: String?
    var sourceLabel = ""
    var timingMode: ImageTimingMode = .fixedFPS
    var frameRate: Double = 24
    var secondsPerImage: Double = 2.0
    var videoCodec: VideoCodecOption = .h264
    var useHardwareAcceleration = true
    var qualityCRF: Int = 20
    var normalizeSize = false
    var targetWidthText = "1920"
    var targetHeightText = "1080"
    var fitMode: ResizeFitMode = .fitPad
    var padColor = "black"
    var scaleAlgorithm: ScaleAlgorithm = .lanczos
    var oddDimensionFix: OddDimensionFix = .scaleEven
    var pingPong = false
    var reverseOrder = false
    var backgroundAudioURL: URL?
    var matchShortestToAudio = true
    var customVideoOutputURL: URL?

    // Video -> Images state
    var sourceVideo: MediaInfo?
    var isProbingVideo = false
    var videoProbeError: String?
    var extractMode: FrameExtractMode = .fixedFPS
    var extractFPS: Double = 1.0
    var everyNthFrame: Int = 10
    var exactFrameCount: Int = 12
    var imageFormat: ImageOutputFormat = .png
    var jpegQuality: Int = 2
    var filenamePrefix = "frame"
    var resizeWidthText = ""
    var customStartText = ""
    var customEndText = ""
    var customFramesOutputFolderURL: URL?

    var imageSequenceWarnings: [MediaWarning] {
        guard let analysis = imageAnalysis else { return [] }
        if normalizeSize { return [] }
        if !analysis.hasMixedSizes && oddDimensionFix != .none { return [] }
        return analysis.warnings
    }

    var estimatedExtractedFrames: Int? {
        makeVideoToFramesSpec()?.estimatedFrameCount
    }

    var videoToFramesWarnings: [MediaWarning] {
        guard let count = estimatedExtractedFrames, count > 1000 else { return [] }
        return [
            MediaWarning(
                id: "high-frame-count",
                severity: .info,
                title: "High Output Frame Count (~\(count) images)",
                message: "Extracting over 1,000 image files may use significant disk space.",
                actions: [
                    FixAction(id: "reduce-1fps", title: "Switch to 1 fps", kind: .reduceFrameExtractFPS(1.0)),
                    FixAction(id: "reduce-0.5fps", title: "Switch to 0.5 fps", kind: .reduceFrameExtractFPS(0.5))
                ]
            )
        ]
    }

    func resolvedVideoOutputURL(preferredDirectory: URL?) -> URL? {
        if let customVideoOutputURL {
            return customVideoOutputURL.deletingPathExtension().appendingPathExtension(preferredVideoExtension)
        }
        guard let first = imageAnalysis?.entries.first else { return nil }
        let dir = preferredDirectory ?? first.url.deletingLastPathComponent()
        let folderName = first.url.deletingLastPathComponent().lastPathComponent
        let baseName = folderName.isEmpty ? "sequence" : folderName
        return dir.appendingPathComponent("\(baseName)_video.\(preferredVideoExtension)")
    }

    private var preferredVideoExtension: String {
        (videoCodec == .prores422 || videoCodec == .prores4444) ? "mov" : "mp4"
    }

    func resolvedFramesFolderURL(preferredDirectory: URL?) -> URL? {
        if let customFramesOutputFolderURL { return customFramesOutputFolderURL }
        guard let sourceVideo else { return nil }
        let baseDir = preferredDirectory ?? sourceVideo.url.deletingLastPathComponent()
        let stem = sourceVideo.url.deletingPathExtension().lastPathComponent
        return baseDir.appendingPathComponent("\(stem)_frames", isDirectory: true)
    }

    func loadImageInputs(_ urls: [URL]) async {
        guard !urls.isEmpty else { return }
        isProbingImages = true
        imageProbeError = nil
        customVideoOutputURL = nil

        do {
            let analysis: ImageSequenceAnalysis
            if urls.count == 1, isDirectory(urls[0]) {
                sourceLabel = urls[0].lastPathComponent
                analysis = try await ImageSequenceProber.probeFolder(urls[0])
            } else {
                sourceLabel = "\(urls.count) selected image(s)"
                analysis = try await ImageSequenceProber.probeFiles(urls)
            }
            imageAnalysis = analysis
            targetWidthText = "\(analysis.mostCommonDimension.width)"
            targetHeightText = "\(analysis.mostCommonDimension.height)"
            normalizeSize = analysis.hasMixedSizes
            oddDimensionFix = analysis.hasAnyOddDimensions ? .scaleEven : .none
        } catch {
            imageAnalysis = nil
            imageProbeError = error.localizedDescription
        }
        isProbingImages = false
    }

    func loadSourceVideo(_ url: URL, ffprobeURL: URL?) async {
        guard let ffprobeURL else {
            videoProbeError = "FFprobe is not configured."
            return
        }
        isProbingVideo = true
        videoProbeError = nil
        customFramesOutputFolderURL = nil
        do {
            sourceVideo = try await MediaProber.probe(url: url, ffprobeURL: ffprobeURL)
        } catch {
            sourceVideo = nil
            videoProbeError = error.localizedDescription
        }
        isProbingVideo = false
    }

    func applyFix(_ action: FixAction) {
        switch action.kind {
        case .scaleToEven:
            oddDimensionFix = .scaleEven
        case .cropToEven:
            oddDimensionFix = .crop1px
        case .padToEven:
            oddDimensionFix = .pad1px
        case .fitWithPad(let w, let h, let color):
            normalizeSize = true
            fitMode = .fitPad
            targetWidthText = "\(w)"
            targetHeightText = "\(h)"
            padColor = color
        case .cropToFill(let w, let h):
            normalizeSize = true
            fitMode = .cropFill
            targetWidthText = "\(w)"
            targetHeightText = "\(h)"
        case .stretchToSize(let w, let h):
            normalizeSize = true
            fitMode = .scale
            targetWidthText = "\(w)"
            targetHeightText = "\(h)"
        case .reduceFrameExtractFPS(let newFPS):
            extractMode = .fixedFPS
            extractFPS = newFPS
        default:
            break
        }
    }

    func applyPreset(_ preset: SavedPreset) {
        guard case .imageToVideo(let s) = preset.payload else { return }
        selectedPresetID = preset.id
        timingMode = s.timingMode
        frameRate = s.frameRate
        secondsPerImage = s.secondsPerImage
        videoCodec = s.videoCodec
        useHardwareAcceleration = s.useHardwareAcceleration
        qualityCRF = s.qualityCRF
    }

    func previewPlan(
        capabilities: EncoderCapabilities?,
        preferredDirectory: URL?,
        collisionPolicy: FileCollisionPolicy
    ) -> Result<ExecutionPlan, Error>? {
        switch direction {
        case .imagesToVideo:
            guard let analysis = imageAnalysis,
                  let outURL = resolvedVideoOutputURL(preferredDirectory: preferredDirectory) else {
                return nil
            }
            do {
                let spec = ImageToVideoSpec(
                    entries: analysis.entries,
                    outputURL: outURL,
                    timingMode: timingMode,
                    frameRate: frameRate,
                    secondsPerImage: secondsPerImage,
                    videoCodec: videoCodec,
                    useHardwareAcceleration: useHardwareAcceleration,
                    qualityCRF: qualityCRF,
                    normalizeSize: normalizeSize,
                    targetWidth: Int(targetWidthText) ?? analysis.mostCommonDimension.width,
                    targetHeight: Int(targetHeightText) ?? analysis.mostCommonDimension.height,
                    fitMode: fitMode,
                    padColor: padColor,
                    scaleAlgorithm: scaleAlgorithm,
                    oddDimensionFix: oddDimensionFix,
                    pingPong: pingPong,
                    reverseOrder: reverseOrder,
                    backgroundAudioURL: backgroundAudioURL,
                    matchShortestToAudio: matchShortestToAudio
                )
                return .success(
                    try ExecutionPlanner.plan(
                        imageToVideo: spec,
                        capabilities: capabilities,
                        collisionPolicy: collisionPolicy
                    )
                )
            } catch {
                return .failure(error)
            }
        case .videoToImages:
            guard let spec = makeVideoToFramesSpec(preferredDirectory: preferredDirectory) else { return nil }
            do {
                return .success(try ExecutionPlanner.plan(videoToFrames: spec))
            } catch {
                return .failure(error)
            }
        }
    }

    func enqueueJob(appState: AppState) throws {
        let preferredDir = appState.settings.preferredOutputDirectory
        let policy = appState.settings.collisionPolicy

        switch direction {
        case .imagesToVideo:
            guard let analysis = imageAnalysis,
                  let outURL = resolvedVideoOutputURL(preferredDirectory: preferredDir) else { return }
            let spec = ImageToVideoSpec(
                entries: analysis.entries,
                outputURL: outURL,
                timingMode: timingMode,
                frameRate: frameRate,
                secondsPerImage: secondsPerImage,
                videoCodec: videoCodec,
                useHardwareAcceleration: useHardwareAcceleration,
                qualityCRF: qualityCRF,
                normalizeSize: normalizeSize,
                targetWidth: Int(targetWidthText) ?? analysis.mostCommonDimension.width,
                targetHeight: Int(targetHeightText) ?? analysis.mostCommonDimension.height,
                fitMode: fitMode,
                padColor: padColor,
                scaleAlgorithm: scaleAlgorithm,
                oddDimensionFix: oddDimensionFix,
                pingPong: pingPong,
                reverseOrder: reverseOrder,
                backgroundAudioURL: backgroundAudioURL,
                matchShortestToAudio: matchShortestToAudio
            )
            let plan = try ExecutionPlanner.plan(
                imageToVideo: spec,
                capabilities: appState.capabilities,
                collisionPolicy: policy
            )
            appState.enqueue(plan: plan, workspace: .imageSequence)

        case .videoToImages:
            guard let spec = makeVideoToFramesSpec(preferredDirectory: preferredDir) else { return }
            try FileManager.default.createDirectory(at: spec.outputFolderURL, withIntermediateDirectories: true)
            let plan = try ExecutionPlanner.plan(videoToFrames: spec)
            appState.enqueue(plan: plan, workspace: .imageSequence)
        }
    }

    private func makeVideoToFramesSpec(preferredDirectory: URL? = nil) -> VideoToFramesSpec? {
        guard let sourceVideo,
              let folderURL = resolvedFramesFolderURL(preferredDirectory: preferredDirectory) else {
            return nil
        }
        return VideoToFramesSpec(
            inputURL: sourceVideo.url,
            outputFolderURL: folderURL,
            filenamePrefix: filenamePrefix,
            imageFormat: imageFormat,
            jpegQuality: jpegQuality,
            mode: extractMode,
            fps: extractFPS,
            everyNthFrame: everyNthFrame,
            exactFrameCount: exactFrameCount,
            startSeconds: ArgumentTokenizer.parseTimecode(customStartText),
            endSeconds: ArgumentTokenizer.parseTimecode(customEndText),
            resizeWidth: Int(resizeWidthText),
            sourceDuration: sourceVideo.duration,
            sourceFPS: sourceVideo.primaryVideo?.frameRate
        )
    }

    private func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }
}

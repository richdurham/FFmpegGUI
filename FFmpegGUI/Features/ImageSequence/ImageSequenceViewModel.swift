import AppKit
import Foundation
import ImageIO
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
    var excludedImageIDs: Set<String> = []
    var thumbnails: [String: NSImage] = [:]
    private var thumbnailOrder: [String] = []
    private let maxCachedThumbnails = 250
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

    var includedEntries: [ImageFileEntry] {
        guard let analysis = imageAnalysis else { return [] }
        return analysis.entries.filter { !excludedImageIDs.contains($0.id) }
    }

    var estimatedOutputDurationSeconds: Double {
        let count = includedEntries.count
        guard count > 0 else { return 0 }
        let effectiveCount = (pingPong && count > 2) ? (count + count - 2) : count
        let perFrame = timingMode == .fixedFPS ? (1.0 / max(1.0, frameRate)) : max(0.05, secondsPerImage)
        return Double(effectiveCount) * perFrame
    }

    var estimatedOutputDurationText: String {
        let count = includedEntries.count
        let effectiveCount = (pingPong && count > 2) ? (count + count - 2) : count
        let dur = ArgumentTokenizer.formatTimecode(estimatedOutputDurationSeconds, includeMilliseconds: false)
        let suffix = pingPong && count > 2 ? " (ping-pong)" : ""
        if timingMode == .fixedFPS {
            let fpsText = frameRate.rounded() == frameRate ? "\(Int(frameRate))" : String(format: "%.1f", frameRate)
            return "\(effectiveCount) frames\(suffix) @ \(fpsText) fps → \(dur)"
        } else {
            return "\(effectiveCount) slides\(suffix) × \(String(format: "%.1f", secondsPerImage))s → \(dur)"
        }
    }

    var imageSequenceWarnings: [MediaWarning] {
        guard !includedEntries.isEmpty else { return [] }
        let activeAnalysis = excludedImageIDs.isEmpty ? imageAnalysis : ImageSequenceProber.buildAnalysis(from: includedEntries)
        guard let analysis = activeAnalysis else { return [] }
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

    func toggleFrameExclusion(_ entry: ImageFileEntry) {
        if excludedImageIDs.contains(entry.id) {
            excludedImageIDs.remove(entry.id)
        } else {
            excludedImageIDs.insert(entry.id)
        }
    }

    func includeAllFrames() {
        excludedImageIDs.removeAll()
    }

    func excludeOddSizedFrames() {
        guard let entries = imageAnalysis?.entries else { return }
        for entry in entries where entry.hasOddDimensions {
            excludedImageIDs.insert(entry.id)
        }
    }

    func loadThumbnailIfNeeded(for entry: ImageFileEntry) async {
        guard thumbnails[entry.id] == nil else { return }
        let url = entry.url
        let thumb: NSImage? = await Task.detached(priority: .utility) {
            let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
            guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary) else {
                return nil
            }
            let thumbOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 160
            ]
            guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) else {
                return nil
            }
            return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        }.value

        if let thumb {
            thumbnails[entry.id] = thumb
            thumbnailOrder.removeAll { $0 == entry.id }
            thumbnailOrder.append(entry.id)
            while thumbnailOrder.count > maxCachedThumbnails {
                let evictedID = thumbnailOrder.removeFirst()
                thumbnails.removeValue(forKey: evictedID)
            }
        }
    }

    func resolvedVideoOutputURL(preferredDirectory: URL?) -> URL? {
        if let customVideoOutputURL {
            return customVideoOutputURL.deletingPathExtension().appendingPathExtension(preferredVideoExtension)
        }
        guard let first = includedEntries.first ?? imageAnalysis?.entries.first else { return nil }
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
        excludedImageIDs.removeAll()
        thumbnails.removeAll()
        thumbnailOrder.removeAll()
        direction = .imagesToVideo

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
        direction = .videoToImages
        do {
            sourceVideo = try await MediaProber.probe(url: url, ffprobeURL: ffprobeURL)
        } catch {
            sourceVideo = nil
            videoProbeError = error.localizedDescription
        }
        isProbingVideo = false
    }

    func restore(from spec: ImageToVideoSpec) {
        direction = .imagesToVideo
        imageAnalysis = spec.entries.isEmpty ? nil : ImageSequenceProber.buildAnalysis(from: spec.entries)
        excludedImageIDs.removeAll()
        thumbnails.removeAll()
        thumbnailOrder.removeAll()
        sourceLabel = "\(spec.entries.count) restored image(s)"
        timingMode = spec.timingMode
        frameRate = spec.frameRate
        secondsPerImage = spec.secondsPerImage
        videoCodec = spec.videoCodec
        useHardwareAcceleration = spec.useHardwareAcceleration
        qualityCRF = spec.qualityCRF
        normalizeSize = spec.normalizeSize
        targetWidthText = "\(spec.targetWidth)"
        targetHeightText = "\(spec.targetHeight)"
        fitMode = spec.fitMode
        padColor = spec.padColor
        scaleAlgorithm = spec.scaleAlgorithm
        oddDimensionFix = spec.oddDimensionFix
        pingPong = spec.pingPong
        reverseOrder = spec.reverseOrder
        backgroundAudioURL = spec.backgroundAudioURL
        matchShortestToAudio = spec.matchShortestToAudio
        customVideoOutputURL = spec.outputURL
    }

    func restore(from spec: VideoToFramesSpec, ffprobeURL: URL?) async {
        direction = .videoToImages
        filenamePrefix = spec.filenamePrefix
        imageFormat = spec.imageFormat
        jpegQuality = spec.jpegQuality
        extractMode = spec.mode
        extractFPS = spec.fps
        everyNthFrame = spec.everyNthFrame
        exactFrameCount = spec.exactFrameCount
        customStartText = spec.startSeconds.map { ArgumentTokenizer.formatTimecode($0) } ?? ""
        customEndText = spec.endSeconds.map { ArgumentTokenizer.formatTimecode($0) } ?? ""
        resizeWidthText = spec.resizeWidth.map(String.init) ?? ""
        customFramesOutputFolderURL = spec.outputFolderURL
        if FileManager.default.fileExists(atPath: spec.inputURL.path) {
            await loadSourceVideo(spec.inputURL, ffprobeURL: ffprobeURL)
            customFramesOutputFolderURL = spec.outputFolderURL
        }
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
            guard !includedEntries.isEmpty,
                  let analysis = imageAnalysis,
                  let outURL = resolvedVideoOutputURL(preferredDirectory: preferredDirectory) else {
                return nil
            }
            do {
                let spec = makeImageToVideoSpec(analysis: analysis, outputURL: outURL)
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
            guard !includedEntries.isEmpty,
                  let analysis = imageAnalysis,
                  let outURL = resolvedVideoOutputURL(preferredDirectory: preferredDir) else { return }
            let spec = makeImageToVideoSpec(analysis: analysis, outputURL: outURL)
            let plan = try ExecutionPlanner.plan(
                imageToVideo: spec,
                capabilities: appState.capabilities,
                collisionPolicy: policy
            )
            appState.enqueue(plan: plan, workspace: .imageSequence, originSpec: .imageToVideo(spec))

        case .videoToImages:
            guard let spec = makeVideoToFramesSpec(preferredDirectory: preferredDir) else { return }
            try FileManager.default.createDirectory(at: spec.outputFolderURL, withIntermediateDirectories: true)
            let plan = try ExecutionPlanner.plan(videoToFrames: spec)
            appState.enqueue(plan: plan, workspace: .imageSequence, originSpec: .videoToFrames(spec))
        }
    }

    private func makeImageToVideoSpec(analysis: ImageSequenceAnalysis, outputURL: URL) -> ImageToVideoSpec {
        ImageToVideoSpec(
            entries: includedEntries,
            outputURL: outputURL,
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

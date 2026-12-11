import Foundation

// MARK: - Convert & Compress

public struct ConvertSpec: Codable, Sendable, Equatable {
    public var inputURL: URL
    public var outputURL: URL
    public var container: ContainerFormat
    public var videoCodec: VideoCodecOption
    public var audioCodec: AudioCodecOption
    public var useHardwareAcceleration: Bool
    public var quality: QualityMode
    public var softwarePreset: SoftwareEncodingPreset
    public var audioBitrate: String?
    public var resizeEnabled: Bool
    public var targetWidth: Int?
    public var targetHeight: Int?
    public var fitMode: ResizeFitMode
    public var padColor: String
    public var scaleAlgorithm: ScaleAlgorithm
    public var oddDimensionFix: OddDimensionFix
    public var transform: VideoTransform
    public var frameRateOverride: Double?
    public var fastStart: Bool
    public var customExtraArgs: String
    public var expectedDuration: Double?
    public var hasAudioStream: Bool

    public init(
        inputURL: URL,
        outputURL: URL,
        container: ContainerFormat = .mp4,
        videoCodec: VideoCodecOption = .h264,
        audioCodec: AudioCodecOption = .aac,
        useHardwareAcceleration: Bool = true,
        quality: QualityMode = .crf(22),
        softwarePreset: SoftwareEncodingPreset = .medium,
        audioBitrate: String? = "192k",
        resizeEnabled: Bool = false,
        targetWidth: Int? = nil,
        targetHeight: Int? = nil,
        fitMode: ResizeFitMode = .scale,
        padColor: String = "black",
        scaleAlgorithm: ScaleAlgorithm = .lanczos,
        oddDimensionFix: OddDimensionFix = .scaleEven,
        transform: VideoTransform = .none,
        frameRateOverride: Double? = nil,
        fastStart: Bool = true,
        customExtraArgs: String = "",
        expectedDuration: Double? = nil,
        hasAudioStream: Bool = true
    ) {
        self.inputURL = inputURL
        self.outputURL = outputURL
        self.container = container
        self.videoCodec = videoCodec
        self.audioCodec = audioCodec
        self.useHardwareAcceleration = useHardwareAcceleration
        self.quality = quality
        self.softwarePreset = softwarePreset
        self.audioBitrate = audioBitrate
        self.resizeEnabled = resizeEnabled
        self.targetWidth = targetWidth
        self.targetHeight = targetHeight
        self.fitMode = fitMode
        self.padColor = padColor
        self.scaleAlgorithm = scaleAlgorithm
        self.oddDimensionFix = oddDimensionFix
        self.transform = transform
        self.frameRateOverride = frameRateOverride
        self.fastStart = fastStart
        self.customExtraArgs = customExtraArgs
        self.expectedDuration = expectedDuration
        self.hasAudioStream = hasAudioStream
    }
}

// MARK: - Interactive Cut & Trim

public struct TimeSegment: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var startSeconds: Double
    public var endSeconds: Double

    public init(id: UUID = UUID(), startSeconds: Double, endSeconds: Double) {
        self.id = id
        self.startSeconds = startSeconds
        self.endSeconds = endSeconds
    }

    public var duration: Double { max(0, endSeconds - startSeconds) }
    public var isValid: Bool { endSeconds > startSeconds && startSeconds >= 0 }
}

public enum CutMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case singleTrim
    case keepSegments
    case removeSegments

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .singleTrim: return "Single Trim"
        case .keepSegments: return "Keep Segments"
        case .removeSegments: return "Remove Segments"
        }
    }
}

public enum CutAccuracy: String, CaseIterable, Codable, Sendable, Identifiable {
    case fastCopy
    case frameAccurate

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .fastCopy: return "Fast Lossless (Stream Copy)"
        case .frameAccurate: return "Frame-Accurate (Re-encode)"
        }
    }
}

public struct CutTrimSpec: Codable, Sendable, Equatable {
    public var inputURL: URL
    public var outputURL: URL
    public var mode: CutMode
    public var accuracy: CutAccuracy
    public var trimRange: TimeSegment
    public var segments: [TimeSegment]
    public var exportSeparately: Bool
    public var totalDuration: Double
    public var hasAudio: Bool
    public var useHardwareAcceleration: Bool
    public var qualityCRF: Int

    public init(
        inputURL: URL,
        outputURL: URL,
        mode: CutMode = .singleTrim,
        accuracy: CutAccuracy = .fastCopy,
        trimRange: TimeSegment,
        segments: [TimeSegment] = [],
        exportSeparately: Bool = false,
        totalDuration: Double,
        hasAudio: Bool = true,
        useHardwareAcceleration: Bool = true,
        qualityCRF: Int = 20
    ) {
        self.inputURL = inputURL
        self.outputURL = outputURL
        self.mode = mode
        self.accuracy = accuracy
        self.trimRange = trimRange
        self.segments = segments
        self.exportSeparately = exportSeparately
        self.totalDuration = totalDuration
        self.hasAudio = hasAudio
        self.useHardwareAcceleration = useHardwareAcceleration
        self.qualityCRF = qualityCRF
    }
}

// MARK: - Merge Clips

public struct MergeAnalysis: Codable, Sendable, Equatable {
    public let clips: [MediaInfo]
    public let mostCommonWidth: Int
    public let mostCommonHeight: Int
    public let highestWidth: Int
    public let highestHeight: Int
    public let lowestWidth: Int
    public let lowestHeight: Int
    public let targetFrameRate: Double
    public let hasMixedResolutions: Bool
    public let hasMixedCodecs: Bool
    public let hasMixedFrameRates: Bool
    public let hasMixedAudioPresence: Bool
    public let anyClipHasAudio: Bool
    public let canStreamCopy: Bool
    public let warnings: [MediaWarning]

    public init(
        clips: [MediaInfo],
        mostCommonWidth: Int,
        mostCommonHeight: Int,
        highestWidth: Int,
        highestHeight: Int,
        lowestWidth: Int,
        lowestHeight: Int,
        targetFrameRate: Double,
        hasMixedResolutions: Bool,
        hasMixedCodecs: Bool,
        hasMixedFrameRates: Bool,
        hasMixedAudioPresence: Bool,
        anyClipHasAudio: Bool,
        canStreamCopy: Bool,
        warnings: [MediaWarning]
    ) {
        self.clips = clips
        self.mostCommonWidth = mostCommonWidth
        self.mostCommonHeight = mostCommonHeight
        self.highestWidth = highestWidth
        self.highestHeight = highestHeight
        self.lowestWidth = lowestWidth
        self.lowestHeight = lowestHeight
        self.targetFrameRate = targetFrameRate
        self.hasMixedResolutions = hasMixedResolutions
        self.hasMixedCodecs = hasMixedCodecs
        self.hasMixedFrameRates = hasMixedFrameRates
        self.hasMixedAudioPresence = hasMixedAudioPresence
        self.anyClipHasAudio = anyClipHasAudio
        self.canStreamCopy = canStreamCopy
        self.warnings = warnings
    }

    public var totalDuration: Double? {
        let durations = clips.compactMap(\.duration)
        guard durations.count == clips.count, !durations.isEmpty else { return nil }
        return durations.reduce(0, +)
    }
}

public struct MergeSpec: Codable, Sendable, Equatable {
    public var clipInfos: [MediaInfo]
    public var outputURL: URL
    public var normalize: Bool
    public var targetWidth: Int
    public var targetHeight: Int
    public var targetFrameRate: Double
    public var fitMode: ResizeFitMode
    public var padColor: String
    public var scaleAlgorithm: ScaleAlgorithm
    public var videoCodec: VideoCodecOption
    public var audioCodec: AudioCodecOption
    public var useHardwareAcceleration: Bool
    public var qualityCRF: Int

    public init(
        clipInfos: [MediaInfo],
        outputURL: URL,
        normalize: Bool,
        targetWidth: Int,
        targetHeight: Int,
        targetFrameRate: Double = 30,
        fitMode: ResizeFitMode = .fitPad,
        padColor: String = "black",
        scaleAlgorithm: ScaleAlgorithm = .lanczos,
        videoCodec: VideoCodecOption = .h264,
        audioCodec: AudioCodecOption = .aac,
        useHardwareAcceleration: Bool = true,
        qualityCRF: Int = 20
    ) {
        self.clipInfos = clipInfos
        self.outputURL = outputURL
        self.normalize = normalize
        self.targetWidth = targetWidth
        self.targetHeight = targetHeight
        self.targetFrameRate = targetFrameRate
        self.fitMode = fitMode
        self.padColor = padColor
        self.scaleAlgorithm = scaleAlgorithm
        self.videoCodec = videoCodec
        self.audioCodec = audioCodec
        self.useHardwareAcceleration = useHardwareAcceleration
        self.qualityCRF = qualityCRF
    }
}

// MARK: - Extract / Strip Audio

public enum AudioOperationMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case extract
    case strip

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .extract: return "Extract Audio"
        case .strip: return "Strip Audio (Mute Video)"
        }
    }
}

public struct AudioOperationSpec: Codable, Sendable, Equatable {
    public var inputURL: URL
    public var outputURL: URL
    public var mode: AudioOperationMode
    public var audioCodec: AudioCodecOption
    public var audioBitrate: String?
    public var audioTrackIndex: Int
    public var expectedDuration: Double?

    public init(
        inputURL: URL,
        outputURL: URL,
        mode: AudioOperationMode = .extract,
        audioCodec: AudioCodecOption = .aac,
        audioBitrate: String? = "192k",
        audioTrackIndex: Int = 0,
        expectedDuration: Double? = nil
    ) {
        self.inputURL = inputURL
        self.outputURL = outputURL
        self.mode = mode
        self.audioCodec = audioCodec
        self.audioBitrate = audioBitrate
        self.audioTrackIndex = audioTrackIndex
        self.expectedDuration = expectedDuration
    }
}

// MARK: - Image Sequence <-> Video

public enum ImageTimingMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case fixedFPS
    case secondsPerImage

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .fixedFPS: return "Frame Rate (FPS)"
        case .secondsPerImage: return "Seconds per Image (Slideshow)"
        }
    }
}

public struct ImageToVideoSpec: Codable, Sendable, Equatable {
    public var entries: [ImageFileEntry]
    public var outputURL: URL
    public var timingMode: ImageTimingMode
    public var frameRate: Double
    public var secondsPerImage: Double
    public var videoCodec: VideoCodecOption
    public var useHardwareAcceleration: Bool
    public var qualityCRF: Int
    public var normalizeSize: Bool
    public var targetWidth: Int
    public var targetHeight: Int
    public var fitMode: ResizeFitMode
    public var padColor: String
    public var scaleAlgorithm: ScaleAlgorithm
    public var oddDimensionFix: OddDimensionFix
    public var pingPong: Bool
    public var reverseOrder: Bool
    public var backgroundAudioURL: URL?
    public var matchShortestToAudio: Bool

    public init(
        entries: [ImageFileEntry],
        outputURL: URL,
        timingMode: ImageTimingMode = .fixedFPS,
        frameRate: Double = 24,
        secondsPerImage: Double = 2.0,
        videoCodec: VideoCodecOption = .h264,
        useHardwareAcceleration: Bool = true,
        qualityCRF: Int = 20,
        normalizeSize: Bool = false,
        targetWidth: Int = 1920,
        targetHeight: Int = 1080,
        fitMode: ResizeFitMode = .fitPad,
        padColor: String = "black",
        scaleAlgorithm: ScaleAlgorithm = .lanczos,
        oddDimensionFix: OddDimensionFix = .scaleEven,
        pingPong: Bool = false,
        reverseOrder: Bool = false,
        backgroundAudioURL: URL? = nil,
        matchShortestToAudio: Bool = true
    ) {
        self.entries = entries
        self.outputURL = outputURL
        self.timingMode = timingMode
        self.frameRate = frameRate
        self.secondsPerImage = secondsPerImage
        self.videoCodec = videoCodec
        self.useHardwareAcceleration = useHardwareAcceleration
        self.qualityCRF = qualityCRF
        self.normalizeSize = normalizeSize
        self.targetWidth = targetWidth
        self.targetHeight = targetHeight
        self.fitMode = fitMode
        self.padColor = padColor
        self.scaleAlgorithm = scaleAlgorithm
        self.oddDimensionFix = oddDimensionFix
        self.pingPong = pingPong
        self.reverseOrder = reverseOrder
        self.backgroundAudioURL = backgroundAudioURL
        self.matchShortestToAudio = matchShortestToAudio
    }
}

public enum FrameExtractMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case everyFrame
    case fixedFPS
    case everyNthFrame
    case exactCount

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .everyFrame: return "Every Frame"
        case .fixedFPS: return "Fixed FPS"
        case .everyNthFrame: return "Every Nth Frame"
        case .exactCount: return "Exact Frame Count"
        }
    }
}

public struct VideoToFramesSpec: Codable, Sendable, Equatable {
    public var inputURL: URL
    public var outputFolderURL: URL
    public var filenamePrefix: String
    public var imageFormat: ImageOutputFormat
    public var jpegQuality: Int
    public var mode: FrameExtractMode
    public var fps: Double
    public var everyNthFrame: Int
    public var exactFrameCount: Int
    public var startSeconds: Double?
    public var endSeconds: Double?
    public var resizeWidth: Int?
    public var sourceDuration: Double?
    public var sourceFPS: Double?

    public init(
        inputURL: URL,
        outputFolderURL: URL,
        filenamePrefix: String = "frame",
        imageFormat: ImageOutputFormat = .png,
        jpegQuality: Int = 2,
        mode: FrameExtractMode = .fixedFPS,
        fps: Double = 1.0,
        everyNthFrame: Int = 10,
        exactFrameCount: Int = 10,
        startSeconds: Double? = nil,
        endSeconds: Double? = nil,
        resizeWidth: Int? = nil,
        sourceDuration: Double? = nil,
        sourceFPS: Double? = nil
    ) {
        self.inputURL = inputURL
        self.outputFolderURL = outputFolderURL
        self.filenamePrefix = filenamePrefix
        self.imageFormat = imageFormat
        self.jpegQuality = jpegQuality
        self.mode = mode
        self.fps = fps
        self.everyNthFrame = everyNthFrame
        self.exactFrameCount = exactFrameCount
        self.startSeconds = startSeconds
        self.endSeconds = endSeconds
        self.resizeWidth = resizeWidth
        self.sourceDuration = sourceDuration
        self.sourceFPS = sourceFPS
    }

    public var effectiveDuration: Double? {
        guard let sourceDuration else { return nil }
        let start = max(0, startSeconds ?? 0)
        let end = min(sourceDuration, endSeconds ?? sourceDuration)
        return max(0, end - start)
    }

    public var estimatedFrameCount: Int? {
        switch mode {
        case .exactCount:
            return max(1, exactFrameCount)
        case .fixedFPS:
            guard let dur = effectiveDuration else { return nil }
            return max(1, Int((dur * fps).rounded(.up)))
        case .everyFrame:
            guard let dur = effectiveDuration, let srcFPS = sourceFPS else { return nil }
            return max(1, Int((dur * srcFPS).rounded(.up)))
        case .everyNthFrame:
            guard let dur = effectiveDuration, let srcFPS = sourceFPS, everyNthFrame > 0 else { return nil }
            return max(1, Int(((dur * srcFPS) / Double(everyNthFrame)).rounded(.up)))
        }
    }
}

// MARK: - GIF & Animated Loops

public enum AnimatedLoopFormat: String, CaseIterable, Codable, Sendable, Identifiable {
    case gif
    case apng
    case webp

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .gif: return "GIF (2-Pass Palette)"
        case .apng: return "APNG (Lossless Alpha)"
        case .webp: return "Animated WebP"
        }
    }

    public var fileExtension: String { rawValue }
}

public struct AnimatedLoopSpec: Codable, Sendable, Equatable {
    public var inputURL: URL
    public var outputURL: URL
    public var format: AnimatedLoopFormat
    public var fps: Double
    public var width: Int?
    public var startSeconds: Double?
    public var endSeconds: Double?
    public var loopCount: Int // 0 = infinite
    public var gifMaxColors: Int
    public var gifDither: GifDither
    public var gifStatsMode: GifStatsMode
    public var webpQuality: Int
    public var webpLossless: Bool
    public var sourceDuration: Double?

    public init(
        inputURL: URL,
        outputURL: URL,
        format: AnimatedLoopFormat = .gif,
        fps: Double = 15,
        width: Int? = 640,
        startSeconds: Double? = nil,
        endSeconds: Double? = nil,
        loopCount: Int = 0,
        gifMaxColors: Int = 256,
        gifDither: GifDither = .sierra2_4a,
        gifStatsMode: GifStatsMode = .diff,
        webpQuality: Int = 80,
        webpLossless: Bool = false,
        sourceDuration: Double? = nil
    ) {
        self.inputURL = inputURL
        self.outputURL = outputURL
        self.format = format
        self.fps = fps
        self.width = width
        self.startSeconds = startSeconds
        self.endSeconds = endSeconds
        self.loopCount = loopCount
        self.gifMaxColors = gifMaxColors
        self.gifDither = gifDither
        self.gifStatsMode = gifStatsMode
        self.webpQuality = webpQuality
        self.webpLossless = webpLossless
        self.sourceDuration = sourceDuration
    }

    public var effectiveDuration: Double? {
        guard let sourceDuration else { return nil }
        let start = max(0, startSeconds ?? 0)
        let end = min(sourceDuration, endSeconds ?? sourceDuration)
        return max(0.1, end - start)
    }
}

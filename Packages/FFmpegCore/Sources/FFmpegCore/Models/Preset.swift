import Foundation

public enum PresetToolKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case convert
    case audio
    case imageToVideo
    case animatedLoop

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .convert: return "Convert & Compress"
        case .audio: return "Extract / Strip Audio"
        case .imageToVideo: return "Image Sequence → Video"
        case .animatedLoop: return "GIF & Animated Loops"
        }
    }
}

public struct ConvertPresetSettings: Codable, Sendable, Equatable {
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
    public var scaleAlgorithm: ScaleAlgorithm
    public var oddDimensionFix: OddDimensionFix
    public var fastStart: Bool
    public var customExtraArgs: String

    public init(
        container: ContainerFormat,
        videoCodec: VideoCodecOption,
        audioCodec: AudioCodecOption,
        useHardwareAcceleration: Bool,
        quality: QualityMode,
        softwarePreset: SoftwareEncodingPreset = .medium,
        audioBitrate: String? = "192k",
        resizeEnabled: Bool = false,
        targetWidth: Int? = nil,
        targetHeight: Int? = nil,
        fitMode: ResizeFitMode = .scale,
        scaleAlgorithm: ScaleAlgorithm = .lanczos,
        oddDimensionFix: OddDimensionFix = .scaleEven,
        fastStart: Bool = true,
        customExtraArgs: String = ""
    ) {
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
        self.scaleAlgorithm = scaleAlgorithm
        self.oddDimensionFix = oddDimensionFix
        self.fastStart = fastStart
        self.customExtraArgs = customExtraArgs
    }
}

public struct AudioPresetSettings: Codable, Sendable, Equatable {
    public var mode: AudioOperationMode
    public var audioCodec: AudioCodecOption
    public var audioBitrate: String?

    public init(mode: AudioOperationMode, audioCodec: AudioCodecOption, audioBitrate: String? = "192k") {
        self.mode = mode
        self.audioCodec = audioCodec
        self.audioBitrate = audioBitrate
    }
}

public struct ImageToVideoPresetSettings: Codable, Sendable, Equatable {
    public var timingMode: ImageTimingMode
    public var frameRate: Double
    public var secondsPerImage: Double
    public var videoCodec: VideoCodecOption
    public var useHardwareAcceleration: Bool
    public var qualityCRF: Int

    public init(
        timingMode: ImageTimingMode = .fixedFPS,
        frameRate: Double = 24,
        secondsPerImage: Double = 2.0,
        videoCodec: VideoCodecOption = .h264,
        useHardwareAcceleration: Bool = true,
        qualityCRF: Int = 20
    ) {
        self.timingMode = timingMode
        self.frameRate = frameRate
        self.secondsPerImage = secondsPerImage
        self.videoCodec = videoCodec
        self.useHardwareAcceleration = useHardwareAcceleration
        self.qualityCRF = qualityCRF
    }
}

public struct AnimatedLoopPresetSettings: Codable, Sendable, Equatable {
    public var format: AnimatedLoopFormat
    public var fps: Double
    public var width: Int?
    public var gifMaxColors: Int
    public var gifDither: GifDither
    public var gifStatsMode: GifStatsMode

    public init(
        format: AnimatedLoopFormat = .gif,
        fps: Double = 15,
        width: Int? = 640,
        gifMaxColors: Int = 256,
        gifDither: GifDither = .sierra2_4a,
        gifStatsMode: GifStatsMode = .diff
    ) {
        self.format = format
        self.fps = fps
        self.width = width
        self.gifMaxColors = gifMaxColors
        self.gifDither = gifDither
        self.gifStatsMode = gifStatsMode
    }
}

public enum PresetPayload: Codable, Sendable, Equatable {
    case convert(ConvertPresetSettings)
    case audio(AudioPresetSettings)
    case imageToVideo(ImageToVideoPresetSettings)
    case animatedLoop(AnimatedLoopPresetSettings)

    public var toolKind: PresetToolKind {
        switch self {
        case .convert: return .convert
        case .audio: return .audio
        case .imageToVideo: return .imageToVideo
        case .animatedLoop: return .animatedLoop
        }
    }
}

public struct SavedPreset: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var name: String
    public var subtitle: String
    public var isBuiltIn: Bool
    public var payload: PresetPayload

    public init(
        id: UUID = UUID(),
        name: String,
        subtitle: String = "",
        isBuiltIn: Bool = false,
        payload: PresetPayload
    ) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.isBuiltIn = isBuiltIn
        self.payload = payload
    }

    public var toolKind: PresetToolKind { payload.toolKind }
}

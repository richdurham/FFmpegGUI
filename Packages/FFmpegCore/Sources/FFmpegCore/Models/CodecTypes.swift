import Foundation

public enum ContainerFormat: String, CaseIterable, Codable, Sendable, Identifiable {
    case mp4
    case mov
    case mkv
    case webm
    case avi
    case mp3
    case m4a
    case flac
    case wav
    case ogg

    public var id: String { rawValue }

    public var displayName: String { rawValue.uppercased() }

    public var isAudioOnly: Bool {
        switch self {
        case .mp3, .m4a, .flac, .wav, .ogg:
            return true
        case .mp4, .mov, .mkv, .webm, .avi:
            return false
        }
    }

    public static var videoContainers: [ContainerFormat] { [.mp4, .mov, .mkv, .webm, .avi] }
    public static var audioContainers: [ContainerFormat] { [.m4a, .mp3, .flac, .wav, .ogg] }

    public var defaultVideoCodec: VideoCodecOption {
        switch self {
        case .mp4, .mov, .mkv, .avi: return .h264
        case .webm: return .vp9
        case .mp3, .m4a, .flac, .wav, .ogg: return .copy
        }
    }

    public var defaultAudioCodec: AudioCodecOption {
        switch self {
        case .mp4, .mov, .m4a: return .aac
        case .mkv, .avi: return .aac
        case .webm, .ogg: return .opus
        case .mp3: return .mp3
        case .flac: return .flac
        case .wav: return .pcm16
        }
    }

    public var supportsFastStart: Bool {
        self == .mp4 || self == .mov || self == .m4a
    }
}

public enum VideoCodecOption: String, CaseIterable, Codable, Sendable, Identifiable {
    case h264
    case hevc
    case svtAv1
    case vp9
    case prores422
    case prores4444
    case copy

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .h264: return "H.264"
        case .hevc: return "H.265 / HEVC"
        case .svtAv1: return "AV1 (SVT-AV1)"
        case .vp9: return "VP9"
        case .prores422: return "Apple ProRes 422"
        case .prores4444: return "Apple ProRes 4444 (Alpha)"
        case .copy: return "Copy (Stream Remux)"
        }
    }

    public var supportsHardwareAcceleration: Bool {
        self == .h264 || self == .hevc || self == .prores422
    }

    public var softwareEncoder: String {
        switch self {
        case .h264: return "libx264"
        case .hevc: return "libx265"
        case .svtAv1: return "libsvtav1"
        case .vp9: return "libvpx-vp9"
        case .prores422, .prores4444: return "prores_ks"
        case .copy: return "copy"
        }
    }

    public func resolvedEncoder(
        useHardwareAcceleration: Bool,
        capabilities: EncoderCapabilities?
    ) -> String {
        if self == .copy { return "copy" }
        if useHardwareAcceleration {
            switch self {
            case .h264 where capabilities?.hasH264VideoToolbox ?? true:
                return "h264_videotoolbox"
            case .hevc where capabilities?.hasHEVCVideoToolbox ?? true:
                return "hevc_videotoolbox"
            case .prores422 where capabilities?.hasProResVideoToolbox ?? true:
                return "prores_videotoolbox"
            default:
                break
            }
        }
        return softwareEncoder
    }

    public func isAvailable(in capabilities: EncoderCapabilities?) -> Bool {
        guard let capabilities else { return true }
        switch self {
        case .h264: return capabilities.hasLibX264 || capabilities.hasH264VideoToolbox
        case .hevc: return capabilities.hasLibX265 || capabilities.hasHEVCVideoToolbox
        case .svtAv1: return capabilities.hasLibSVTAV1
        case .vp9: return capabilities.hasLibVPXVP9
        case .prores422, .prores4444: return capabilities.hasProResKS || capabilities.hasProResVideoToolbox
        case .copy: return true
        }
    }
}

public enum AudioCodecOption: String, CaseIterable, Codable, Sendable, Identifiable {
    case aac
    case mp3
    case opus
    case flac
    case pcm16
    case copy
    case none

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .aac: return "AAC"
        case .mp3: return "MP3"
        case .opus: return "Opus"
        case .flac: return "FLAC (Lossless)"
        case .pcm16: return "WAV / PCM 16-bit"
        case .copy: return "Copy (Stream)"
        case .none: return "Remove Audio"
        }
    }

    public var ffmpegEncoder: String {
        switch self {
        case .aac: return "aac"
        case .mp3: return "libmp3lame"
        case .opus: return "libopus"
        case .flac: return "flac"
        case .pcm16: return "pcm_s16le"
        case .copy: return "copy"
        case .none: return ""
        }
    }

    public var supportsBitrate: Bool {
        self == .aac || self == .mp3 || self == .opus
    }
}

public enum QualityMode: Codable, Sendable, Equatable {
    /// Quality scale expressed in CRF-like steps (14 = archival, 22 = balanced, 32 = small).
    case crf(Int)
    case bitrate(String)

    public var isBitrate: Bool {
        if case .bitrate = self { return true }
        return false
    }

    public static func videoToolboxQuality(fromCRF crf: Int) -> Int {
        // Map CRF 14..34 to VideoToolbox -q:v 85..35 (higher is better in VT).
        let clamped = min(max(crf, 14), 34)
        let ratio = Double(clamped - 14) / 20.0
        return Int((85.0 - ratio * 50.0).rounded())
    }
}

public enum SoftwareEncodingPreset: String, CaseIterable, Codable, Sendable, Identifiable {
    case ultrafast
    case veryfast
    case fast
    case medium
    case slow
    case slower

    public var id: String { rawValue }
    public var displayName: String { rawValue.capitalized }
}

public enum ResizeFitMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case scale
    case fitPad
    case cropFill

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .scale: return "Scale (Exact / Aspect)"
        case .fitPad: return "Fit + Pad"
        case .cropFill: return "Crop to Fill"
        }
    }
}

public enum OddDimensionFix: String, CaseIterable, Codable, Sendable, Identifiable {
    case none
    case scaleEven
    case crop1px
    case pad1px

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: return "None"
        case .scaleEven: return "Scale to Even"
        case .crop1px: return "Crop 1px"
        case .pad1px: return "Pad 1px"
        }
    }
}

public enum ScaleAlgorithm: String, CaseIterable, Codable, Sendable, Identifiable {
    case lanczos
    case bicubic
    case bilinear
    case fastBilinear

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .lanczos: return "Lanczos (Sharpest)"
        case .bicubic: return "Bicubic"
        case .bilinear: return "Bilinear"
        case .fastBilinear: return "Fast Bilinear"
        }
    }

    public var ffmpegFlag: String {
        switch self {
        case .lanczos: return "lanczos"
        case .bicubic: return "bicubic"
        case .bilinear: return "bilinear"
        case .fastBilinear: return "fast_bilinear"
        }
    }
}

public enum VideoTransform: String, CaseIterable, Codable, Sendable, Identifiable {
    case none
    case rotate90CW
    case rotate90CCW
    case rotate180
    case flipHorizontal
    case flipVertical

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: return "None"
        case .rotate90CW: return "Rotate 90° CW"
        case .rotate90CCW: return "Rotate 90° CCW"
        case .rotate180: return "Rotate 180°"
        case .flipHorizontal: return "Flip Horizontal"
        case .flipVertical: return "Flip Vertical"
        }
    }

    public var ffmpegFilter: String? {
        switch self {
        case .none: return nil
        case .rotate90CW: return "transpose=1"
        case .rotate90CCW: return "transpose=2"
        case .rotate180: return "transpose=2,transpose=2"
        case .flipHorizontal: return "hflip"
        case .flipVertical: return "vflip"
        }
    }
}

public enum FileCollisionPolicy: String, CaseIterable, Codable, Sendable, Identifiable {
    case autoIncrement
    case overwrite

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .autoIncrement: return "Auto-increment (_1, _2)"
        case .overwrite: return "Overwrite existing"
        }
    }
}

public enum GifDither: String, CaseIterable, Codable, Sendable, Identifiable {
    case sierra2_4a
    case floydSteinberg = "floyd_steinberg"
    case bayer
    case none

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .sierra2_4a: return "Sierra 2-4A (Balanced)"
        case .floydSteinberg: return "Floyd-Steinberg (Smooth)"
        case .bayer: return "Bayer (Ordered)"
        case .none: return "None (Crisp Flat Art)"
        }
    }
}

public enum GifStatsMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case diff
    case full

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .diff: return "Motion-Focused (diff)"
        case .full: return "Whole Frame (full)"
        }
    }
}

public enum ImageOutputFormat: String, CaseIterable, Codable, Sendable, Identifiable {
    case png
    case jpg
    case webp
    case tiff

    public var id: String { rawValue }

    public var displayName: String { rawValue.uppercased() }

    public var fileExtension: String { rawValue }
}

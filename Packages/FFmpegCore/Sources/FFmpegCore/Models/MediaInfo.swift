import Foundation

/// Detailed information for a single video stream reported by `ffprobe`.
public struct VideoStreamInfo: Codable, Sendable, Equatable {
    public let index: Int
    public let codecName: String
    public let width: Int
    public let height: Int
    public let frameRate: Double?
    public let pixelFormat: String?
    public let bitrate: Int64?
    public let duration: Double?

    public init(
        index: Int,
        codecName: String,
        width: Int,
        height: Int,
        frameRate: Double? = nil,
        pixelFormat: String? = nil,
        bitrate: Int64? = nil,
        duration: Double? = nil
    ) {
        self.index = index
        self.codecName = codecName
        self.width = width
        self.height = height
        self.frameRate = frameRate
        self.pixelFormat = pixelFormat
        self.bitrate = bitrate
        self.duration = duration
    }

    public var hasOddDimensions: Bool {
        width % 2 != 0 || height % 2 != 0
    }

    public var aspectRatio: Double {
        guard height > 0 else { return 1.0 }
        return Double(width) / Double(height)
    }

    public var resolutionLabel: String {
        "\(width)×\(height)"
    }
}

/// Detailed information for an audio stream reported by `ffprobe`.
public struct AudioStreamInfo: Codable, Sendable, Equatable, Identifiable {
    public var id: Int { index }
    public let index: Int
    public let audioTrackIndex: Int
    public let codecName: String
    public let channels: Int?
    public let sampleRate: Int?
    public let bitrate: Int64?
    public let language: String?
    public let title: String?

    public init(
        index: Int,
        audioTrackIndex: Int,
        codecName: String,
        channels: Int? = nil,
        sampleRate: Int? = nil,
        bitrate: Int64? = nil,
        language: String? = nil,
        title: String? = nil
    ) {
        self.index = index
        self.audioTrackIndex = audioTrackIndex
        self.codecName = codecName
        self.channels = channels
        self.sampleRate = sampleRate
        self.bitrate = bitrate
        self.language = language
        self.title = title
    }

    public var displayLabel: String {
        var parts = ["Track \(audioTrackIndex + 1): \(codecName.uppercased())"]
        if let channels {
            parts.append(channels == 2 ? "Stereo" : (channels == 1 ? "Mono" : "\(channels)ch"))
        }
        if let sampleRate {
            parts.append("\(sampleRate / 1000)kHz")
        }
        if let language, !language.isEmpty {
            parts.append(language.uppercased())
        }
        return parts.joined(separator: " • ")
    }
}

/// Probed container and stream metadata for a media file.
public struct MediaInfo: Codable, Sendable, Equatable, Identifiable {
    public var id: String { url.path }
    public let url: URL
    public let formatName: String
    public let duration: Double?
    public let fileSize: Int64
    public let videoStreams: [VideoStreamInfo]
    public let audioStreams: [AudioStreamInfo]

    public init(
        url: URL,
        formatName: String,
        duration: Double?,
        fileSize: Int64,
        videoStreams: [VideoStreamInfo],
        audioStreams: [AudioStreamInfo]
    ) {
        self.url = url
        self.formatName = formatName
        self.duration = duration
        self.fileSize = fileSize
        self.videoStreams = videoStreams
        self.audioStreams = audioStreams
    }

    public var fileName: String { url.lastPathComponent }
    public var primaryVideo: VideoStreamInfo? { videoStreams.first }
    public var primaryAudio: AudioStreamInfo? { audioStreams.first }
    public var hasVideo: Bool { !videoStreams.isEmpty }
    public var hasAudio: Bool { !audioStreams.isEmpty }
    public var hasOddDimensions: Bool { primaryVideo?.hasOddDimensions ?? false }

    public var isAVFoundationNativeCompatible: Bool {
        let ext = url.pathExtension.lowercased()
        let nativeExtensions: Set<String> = ["mp4", "mov", "m4v", "m4a", "mp3", "wav", "aac", "aiff"]
        guard nativeExtensions.contains(ext) else { return false }
        if let codec = primaryVideo?.codecName.lowercased() {
            let nativeCodecs: Set<String> = ["h264", "hevc", "prores", "mpeg4"]
            return nativeCodecs.contains(codec)
        }
        return true
    }

    public var formattedFileSize: String {
        ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
    }

    public var formattedDuration: String {
        guard let duration, duration.isFinite, duration >= 0 else { return "—" }
        let totalSeconds = Int(duration.rounded(.down))
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }

    public var summaryChips: [String] {
        var chips: [String] = []
        if let video = primaryVideo {
            chips.append(video.resolutionLabel)
            chips.append(video.codecName.uppercased())
            if let fps = video.frameRate {
                chips.append(String(format: "%.2g fps", fps))
            }
        }
        if let audio = primaryAudio {
            chips.append(audio.codecName.uppercased())
        } else if hasVideo {
            chips.append("No Audio")
        }
        if duration != nil {
            chips.append(formattedDuration)
        }
        if fileSize > 0 {
            chips.append(formattedFileSize)
        }
        return chips
    }
}

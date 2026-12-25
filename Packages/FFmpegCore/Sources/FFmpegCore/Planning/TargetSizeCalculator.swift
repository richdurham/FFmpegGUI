import Foundation

/// Quick presets for "Fit Under Size (MB)" target compression.
public enum TargetSizePreset: String, CaseIterable, Codable, Sendable, Identifiable {
    case discord8MB
    case email25MB
    case slack50MB
    case custom

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .discord8MB: return "8 MB (Discord)"
        case .email25MB: return "25 MB (Email)"
        case .slack50MB: return "50 MB (Slack)"
        case .custom: return "Custom"
        }
    }

    public var megabytes: Double? {
        switch self {
        case .discord8MB: return 8
        case .email25MB: return 25
        case .slack50MB: return 50
        case .custom: return nil
        }
    }
}

/// Output of `TargetSizeCalculator`, ready to plug directly into a `ConvertSpec`.
public struct TargetSizeCalculation: Sendable, Equatable {
    public let targetMegabytes: Double
    public let recommendedVideoBitrateKbps: Int
    public let recommendedAudioBitrateKbps: Int
    public let videoBitrateArgument: String
    public let audioBitrateArgument: String
    public let suggestedDownscaleHeight: Int?
    public let warning: MediaWarning?

    public init(
        targetMegabytes: Double,
        recommendedVideoBitrateKbps: Int,
        recommendedAudioBitrateKbps: Int,
        videoBitrateArgument: String,
        audioBitrateArgument: String,
        suggestedDownscaleHeight: Int?,
        warning: MediaWarning?
    ) {
        self.targetMegabytes = targetMegabytes
        self.recommendedVideoBitrateKbps = recommendedVideoBitrateKbps
        self.recommendedAudioBitrateKbps = recommendedAudioBitrateKbps
        self.videoBitrateArgument = videoBitrateArgument
        self.audioBitrateArgument = audioBitrateArgument
        self.suggestedDownscaleHeight = suggestedDownscaleHeight
        self.warning = warning
    }

    public var summaryLabel: String {
        if recommendedAudioBitrateKbps > 0 {
            return "~\(videoBitrateArgument) video + \(audioBitrateArgument) audio"
        }
        return "~\(videoBitrateArgument) video (no audio)"
    }
}

/// Computes safe video and audio bitrates to fit a clip under a target file size in MB.
public enum TargetSizeCalculator {
    public static func calculate(
        targetMegabytes: Double,
        durationSeconds: Double,
        sourceWidth: Int? = nil,
        sourceHeight: Int? = nil,
        hasAudio: Bool = true,
        preferredAudioBitrateKbps: Int = 128
    ) -> TargetSizeCalculation? {
        guard targetMegabytes > 0.1, durationSeconds > 0.1 else {
            return nil
        }

        // Reserve ~5% overhead for MP4/MKV container atoms and bitrate variance.
        let usableBits = targetMegabytes * 1_000_000.0 * 8.0 * 0.95
        let totalKbps = usableBits / (durationSeconds * 1_000.0)

        var audioKbps = 0
        if hasAudio {
            if totalKbps < 350 {
                audioKbps = 48
            } else if totalKbps < 700 {
                audioKbps = min(preferredAudioBitrateKbps, 64)
            } else if totalKbps < 1200 {
                audioKbps = min(preferredAudioBitrateKbps, 96)
            } else {
                audioKbps = preferredAudioBitrateKbps
            }
        }

        let rawVideoKbps = totalKbps - Double(audioKbps)
        let videoKbps = max(150, Int(rawVideoKbps.rounded(.down)))

        var suggestedHeight: Int? = nil
        if let srcH = sourceHeight, srcH >= 1000, videoKbps < 1800 {
            suggestedHeight = videoKbps < 700 ? 480 : 720
        } else if let srcH = sourceHeight, srcH >= 680, videoKbps < 700 {
            suggestedHeight = 480
        }

        let warning: MediaWarning?
        if let h = suggestedHeight {
            let resText = (sourceWidth != nil && sourceHeight != nil) ? "\(sourceWidth!)×\(sourceHeight!)" : "this resolution"
            warning = MediaWarning(
                id: "target-size-low-bitrate",
                severity: .warning,
                title: "Low Bitrate for \(resText) (~\(videoKbps)k)",
                message: String(format: "Fitting under %.0f MB leaves only %dk for video, which may look blocky. Downscaling keeps it sharper:", targetMegabytes, videoKbps),
                actions: [
                    FixAction(
                        id: "downscale-\(h)p",
                        title: "Downscale to \(h)p",
                        kind: .downscaleToHeight(h)
                    )
                ]
            )
        } else {
            warning = nil
        }

        return TargetSizeCalculation(
            targetMegabytes: targetMegabytes,
            recommendedVideoBitrateKbps: videoKbps,
            recommendedAudioBitrateKbps: audioKbps,
            videoBitrateArgument: "\(videoKbps)k",
            audioBitrateArgument: "\(audioKbps)k",
            suggestedDownscaleHeight: suggestedHeight,
            warning: warning
        )
    }
}

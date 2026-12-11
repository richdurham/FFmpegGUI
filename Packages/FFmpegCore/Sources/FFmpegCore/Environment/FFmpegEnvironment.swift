import Foundation

/// Capabilities detected by inspecting `ffmpeg -encoders`.
public struct EncoderCapabilities: Sendable, Equatable, Codable {
    public let availableEncoders: Set<String>

    public init(availableEncoders: Set<String>) {
        self.availableEncoders = availableEncoders
    }

    public var hasH264VideoToolbox: Bool { availableEncoders.contains("h264_videotoolbox") }
    public var hasHEVCVideoToolbox: Bool { availableEncoders.contains("hevc_videotoolbox") }
    public var hasProResVideoToolbox: Bool { availableEncoders.contains("prores_videotoolbox") }
    public var hasLibX264: Bool { availableEncoders.contains("libx264") }
    public var hasLibX265: Bool { availableEncoders.contains("libx265") }
    public var hasLibSVTAV1: Bool { availableEncoders.contains("libsvtav1") }
    public var hasLibVPXVP9: Bool { availableEncoders.contains("libvpx-vp9") }
    public var hasProResKS: Bool { availableEncoders.contains("prores_ks") }
    public var hasLibWebPAnim: Bool { availableEncoders.contains("libwebp_anim") || availableEncoders.contains("libwebp") }
    public var hasLibMP3Lame: Bool { availableEncoders.contains("libmp3lame") }
    public var hasLibOpus: Bool { availableEncoders.contains("libopus") }

    public var hasAnyVideoToolbox: Bool {
        hasH264VideoToolbox || hasHEVCVideoToolbox || hasProResVideoToolbox
    }

    public var hardwareSummary: String {
        var parts: [String] = []
        if hasH264VideoToolbox { parts.append("H.264 VT") }
        if hasHEVCVideoToolbox { parts.append("HEVC VT") }
        if hasProResVideoToolbox { parts.append("ProRes VT") }
        return parts.isEmpty ? "Software Only" : parts.joined(separator: ", ")
    }
}

/// Information about located `ffmpeg` and `ffprobe` binaries.
public struct FFmpegBinaryInfo: Sendable, Equatable {
    public let ffmpegURL: URL
    public let ffprobeURL: URL
    public let versionLine: String
    public let shortVersion: String
    public let capabilities: EncoderCapabilities

    public init(
        ffmpegURL: URL,
        ffprobeURL: URL,
        versionLine: String,
        shortVersion: String,
        capabilities: EncoderCapabilities
    ) {
        self.ffmpegURL = ffmpegURL
        self.ffprobeURL = ffprobeURL
        self.versionLine = versionLine
        self.shortVersion = shortVersion
        self.capabilities = capabilities
    }
}

/// Current state of FFmpeg availability on the system.
public enum FFmpegEnvironmentState: Sendable, Equatable {
    case ready(FFmpegBinaryInfo)
    case missing(searchedPaths: [String])

    public var binaryInfo: FFmpegBinaryInfo? {
        if case .ready(let info) = self { return info }
        return nil
    }

    public var isReady: Bool {
        if case .ready = self { return true }
        return false
    }
}

/// Locates FFmpeg/FFprobe binaries and probes installed encoder capabilities.
public enum FFmpegLocator {
    public static let defaultFFmpegPaths: [String] = [
        "/opt/homebrew/bin/ffmpeg",
        "/usr/local/bin/ffmpeg",
        "/opt/local/bin/ffmpeg",
        "/usr/bin/ffmpeg"
    ]

    public static func locate(
        customFFmpegPath: String? = nil,
        customFFprobePath: String? = nil,
        environmentPATH: String? = ProcessInfo.processInfo.environment["PATH"]
    ) -> (ffmpegURL: URL?, ffprobeURL: URL?, searchedPaths: [String]) {
        var candidates: [String] = []
        if let custom = customFFmpegPath?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            candidates.append(custom)
        }
        candidates.append(contentsOf: defaultFFmpegPaths)

        if let pathEnv = environmentPATH {
            for dir in pathEnv.split(separator: ":") {
                let candidate = URL(fileURLWithPath: String(dir)).appendingPathComponent("ffmpeg").path
                if !candidates.contains(candidate) {
                    candidates.append(candidate)
                }
            }
        }

        let fm = FileManager.default
        let foundFFmpeg = candidates.first { fm.isExecutableFile(atPath: $0) }.map { URL(fileURLWithPath: $0) }

        var foundFFprobe: URL?
        if let customProbe = customFFprobePath?.trimmingCharacters(in: .whitespacesAndNewlines),
           !customProbe.isEmpty,
           fm.isExecutableFile(atPath: customProbe) {
            foundFFprobe = URL(fileURLWithPath: customProbe)
        } else if let ffmpegURL = foundFFmpeg {
            let sibling = ffmpegURL.deletingLastPathComponent().appendingPathComponent("ffprobe")
            if fm.isExecutableFile(atPath: sibling.path) {
                foundFFprobe = sibling
            }
        }

        if foundFFprobe == nil {
            let probeCandidates = candidates.map { path in
                URL(fileURLWithPath: path).deletingLastPathComponent().appendingPathComponent("ffprobe").path
            }
            if let path = probeCandidates.first(where: { fm.isExecutableFile(atPath: $0) }) {
                foundFFprobe = URL(fileURLWithPath: path)
            }
        }

        return (foundFFmpeg, foundFFprobe, candidates)
    }

    public static func probeEnvironment(
        customFFmpegPath: String? = nil,
        customFFprobePath: String? = nil
    ) async -> FFmpegEnvironmentState {
        let located = locate(customFFmpegPath: customFFmpegPath, customFFprobePath: customFFprobePath)
        guard let ffmpegURL = located.ffmpegURL, let ffprobeURL = located.ffprobeURL else {
            return .missing(searchedPaths: located.searchedPaths)
        }

        return await Task.detached(priority: .userInitiated) {
            let versionOut = (try? runSimpleCommand(executable: ffmpegURL, arguments: ["-version"])) ?? ""
            let versionLine = versionOut.components(separatedBy: .newlines).first(where: { !$0.isEmpty }) ?? "FFmpeg"
            let shortVersion = extractShortVersion(from: versionLine)

            let encodersOut = (try? runSimpleCommand(executable: ffmpegURL, arguments: ["-hide_banner", "-encoders"])) ?? ""
            let encoders = parseEncodersOutput(encodersOut)

            return .ready(
                FFmpegBinaryInfo(
                    ffmpegURL: ffmpegURL,
                    ffprobeURL: ffprobeURL,
                    versionLine: versionLine,
                    shortVersion: shortVersion,
                    capabilities: EncoderCapabilities(availableEncoders: encoders)
                )
            )
        }.value
    }

    /// Parses the table emitted by `ffmpeg -hide_banner -encoders`.
    public static func parseEncodersOutput(_ output: String) -> Set<String> {
        var result: Set<String> = []
        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            // Encoder lines begin with 6 capability flags, e.g. "V....D libx264 ..."
            let parts = line.split(maxSplits: 2, omittingEmptySubsequences: true, whereSeparator: { $0.isWhitespace })
            guard parts.count >= 2 else { continue }
            let flags = parts[0]
            if flags.count == 6,
               let first = flags.first,
               first == "V" || first == "A" || first == "S",
               parts[1] != "=" {
                result.insert(String(parts[1]))
            }
        }
        return result
    }

    public static func extractShortVersion(from versionLine: String) -> String {
        let parts = versionLine.split(separator: " ")
        if parts.count >= 3, parts[0] == "ffmpeg", parts[1] == "version" {
            return "FFmpeg \(parts[2])"
        }
        return "FFmpeg"
    }

    private static func runSimpleCommand(executable: URL, arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        try process.run()
        let data = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }
}

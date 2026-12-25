import Foundation

public enum MediaProbeError: Error, LocalizedError, Sendable {
    case fileNotFound(URL)
    case executionFailed(String)
    case decodingFailed(String)
    case noMediaStreamsFound

    public var errorDescription: String? {
        switch self {
        case .fileNotFound(let url):
            return "File does not exist: \(url.lastPathComponent)"
        case .executionFailed(let message):
            return "FFprobe failed: \(message)"
        case .decodingFailed(let message):
            return "Could not parse FFprobe JSON: \(message)"
        case .noMediaStreamsFound:
            return "No video or audio streams were found in this file."
        }
    }
}

/// Asynchronous FFprobe JSON parser and media prober.
public enum MediaProber {
    private struct RawFFprobeResponse: Decodable {
        let streams: [RawStream]?
        let format: RawFormat?
    }

    private struct RawStream: Decodable {
        let index: Int
        let codec_type: String?
        let codec_name: String?
        let width: Int?
        let height: Int?
        let pix_fmt: String?
        let r_frame_rate: String?
        let avg_frame_rate: String?
        let duration: String?
        let bit_rate: String?
        let channels: Int?
        let sample_rate: String?
        let tags: [String: String]?
    }

    private struct RawFormat: Decodable {
        let format_name: String?
        let duration: String?
        let size: String?
    }

    public static func probe(url: URL, ffprobeURL: URL) async throws -> MediaInfo {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw MediaProbeError.fileNotFound(url)
        }

        let fileSize: Int64 = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0

        let data: Data = try await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = ffprobeURL
            process.arguments = [
                "-v", "quiet",
                "-print_format", "json",
                "-show_streams",
                "-show_format",
                url.path
            ]

            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe

            do {
                try process.run()
            } catch {
                throw MediaProbeError.executionFailed(error.localizedDescription)
            }

            let stderrTask = Task.detached(priority: .utility) {
                stderrPipe.fileHandleForReading.readDataToEndOfFile()
            }
            let outData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
            let errData = await stderrTask.value
            process.waitUntilExit()

            if process.terminationStatus != 0 {
                let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Exit code \(process.terminationStatus)"
                throw MediaProbeError.executionFailed(errText)
            }
            return outData
        }.value

        return try parseFFprobeJSON(data, url: url, fileSize: fileSize)
    }

    public static func parseFFprobeJSON(_ data: Data, url: URL, fileSize: Int64 = 0) throws -> MediaInfo {
        let decoded: RawFFprobeResponse
        do {
            decoded = try JSONDecoder().decode(RawFFprobeResponse.self, from: data)
        } catch {
            throw MediaProbeError.decodingFailed(error.localizedDescription)
        }

        let streams = decoded.streams ?? []
        var videoStreams: [VideoStreamInfo] = []
        var audioStreams: [AudioStreamInfo] = []
        var audioCounter = 0

        for stream in streams {
            switch stream.codec_type {
            case "video":
                guard let width = stream.width, let height = stream.height, width > 0, height > 0 else {
                    continue
                }
                let fps = parseFrameRate(stream.avg_frame_rate) ?? parseFrameRate(stream.r_frame_rate)
                let streamDuration = stream.duration.flatMap(Double.init)
                let bitrate = stream.bit_rate.flatMap(Int64.init)
                videoStreams.append(
                    VideoStreamInfo(
                        index: stream.index,
                        codecName: stream.codec_name ?? "unknown",
                        width: width,
                        height: height,
                        frameRate: fps,
                        pixelFormat: stream.pix_fmt,
                        bitrate: bitrate,
                        duration: streamDuration
                    )
                )
            case "audio":
                let sampleRate = stream.sample_rate.flatMap(Int.init)
                let bitrate = stream.bit_rate.flatMap(Int64.init)
                let language = stream.tags?["language"]
                let title = stream.tags?["title"]
                audioStreams.append(
                    AudioStreamInfo(
                        index: stream.index,
                        audioTrackIndex: audioCounter,
                        codecName: stream.codec_name ?? "unknown",
                        channels: stream.channels,
                        sampleRate: sampleRate,
                        bitrate: bitrate,
                        language: language,
                        title: title
                    )
                )
                audioCounter += 1
            default:
                break
            }
        }

        guard !videoStreams.isEmpty || !audioStreams.isEmpty else {
            throw MediaProbeError.noMediaStreamsFound
        }

        let formatDuration = decoded.format?.duration.flatMap(Double.init)
        let resolvedDuration = formatDuration ?? videoStreams.first?.duration
        let resolvedSize = fileSize > 0 ? fileSize : (decoded.format?.size.flatMap(Int64.init) ?? 0)
        let formatName = decoded.format?.format_name ?? url.pathExtension

        return MediaInfo(
            url: url,
            formatName: formatName,
            duration: resolvedDuration,
            fileSize: resolvedSize,
            videoStreams: videoStreams,
            audioStreams: audioStreams
        )
    }

    public static func parseFrameRate(_ raw: String?) -> Double? {
        guard let raw, !raw.isEmpty else { return nil }
        let parts = raw.split(separator: "/")
        if parts.count == 2,
           let num = Double(parts[0]),
           let den = Double(parts[1]),
           den > 0,
           num > 0 {
            return num / den
        }
        if let value = Double(raw), value > 0 {
            return value
        }
        return nil
    }

    /// Generates actionable warnings for Convert & Compress.
    public static func warningsForConvert(
        media: MediaInfo,
        videoCodec: VideoCodecOption,
        resizeEnabled: Bool,
        oddFix: OddDimensionFix
    ) -> [MediaWarning] {
        guard videoCodec != .copy,
              !resizeEnabled,
              oddFix == .none,
              let video = media.primaryVideo,
              video.hasOddDimensions else {
            return []
        }

        return [
            MediaWarning(
                id: "convert-odd-dimensions",
                severity: .warning,
                title: "Odd Video Dimensions (\(video.resolutionLabel))",
                message: "Encoders like H.264/HEVC with yuv420p fail on odd pixel widths or heights. Choose an automatic 1-click fix:",
                actions: [
                    FixAction(id: "scale-even", title: "Scale to Even", kind: .scaleToEven),
                    FixAction(id: "crop-1px", title: "Crop 1px", kind: .cropToEven),
                    FixAction(id: "pad-1px", title: "Pad 1px", kind: .padToEven)
                ]
            )
        ]
    }
}

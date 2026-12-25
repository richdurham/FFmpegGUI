import Foundation

/// Pure FFmpeg filter-graph and concat manifest builders.
public enum FilterGraphBuilder {
    public static func resizeFilter(
        width: Int?,
        height: Int?,
        fitMode: ResizeFitMode,
        padColor: String,
        algorithm: ScaleAlgorithm
    ) -> [String] {
        let flags = algorithm.ffmpegFlag
        switch (width, height) {
        case let (w?, h?) where w > 0 && h > 0:
            switch fitMode {
            case .scale:
                return ["scale=\(w):\(h):flags=\(flags)"]
            case .fitPad:
                return [
                    "scale=\(w):\(h):force_original_aspect_ratio=decrease:flags=\(flags)",
                    "pad=\(w):\(h):(ow-iw)/2:(oh-ih)/2:color=\(padColor)",
                    "setsar=1"
                ]
            case .cropFill:
                return [
                    "scale=\(w):\(h):force_original_aspect_ratio=increase:flags=\(flags)",
                    "crop=\(w):\(h)",
                    "setsar=1"
                ]
            }
        case let (w?, nil) where w > 0:
            return ["scale=\(w):-2:flags=\(flags)"]
        case let (nil, h?) where h > 0:
            return ["scale=-2:\(h):flags=\(flags)"]
        default:
            return []
        }
    }

    public static func oddDimensionFilter(fix: OddDimensionFix) -> String? {
        switch fix {
        case .none:
            return nil
        case .scaleEven:
            return "scale=trunc(iw/2)*2:trunc(ih/2)*2"
        case .crop1px:
            return "crop=trunc(iw/2)*2:trunc(ih/2)*2"
        case .pad1px:
            return "pad=ceil(iw/2)*2:ceil(ih/2)*2"
        }
    }

    /// Escapes a path for FFmpeg's `concat` / `ffconcat` demuxer file directive.
    public static func escapeConcatPath(_ path: String) -> String {
        path
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "'\\''")
    }

    public static func buildConcatFileList(urls: [URL]) -> String {
        urls.map { "file '\(escapeConcatPath($0.path))'" }.joined(separator: "\n") + "\n"
    }

    /// Builds an `ffconcat version 1.0` manifest for an image sequence.
    /// Repeating the final `file` directive ensures FFmpeg honors the duration of the last image.
    public static func buildImageSequenceManifest(
        entries: [ImageFileEntry],
        durationPerFrame: Double,
        reverseOrder: Bool,
        pingPong: Bool
    ) -> String {
        var ordered = reverseOrder ? Array(entries.reversed()) : entries
        if pingPong && ordered.count > 2 {
            let middleReversed = ordered.dropFirst().dropLast().reversed()
            ordered.append(contentsOf: middleReversed)
        }

        let formattedDuration = String(format: "%.6f", max(0.001, durationPerFrame))
        var lines: [String] = ["ffconcat version 1.0"]
        for entry in ordered {
            lines.append("file '\(escapeConcatPath(entry.url.path))'")
            lines.append("duration \(formattedDuration)")
        }
        if let last = ordered.last {
            lines.append("file '\(escapeConcatPath(last.url.path))'")
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

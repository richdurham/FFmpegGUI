import Foundation
import ImageIO

public enum ImageSequenceProbeError: Error, LocalizedError, Sendable {
    case noSupportedImagesFound
    case unreadableImages

    public var errorDescription: String? {
        switch self {
        case .noSupportedImagesFound:
            return "No supported image files (PNG, JPG, WebP, BMP, TIFF, HEIC) were found."
        case .unreadableImages:
            return "Could not read image dimensions from the selected files."
        }
    }
}

/// Real header-only image dimension and alpha prober using ImageIO (no full pixel decoding).
public enum ImageSequenceProber {
    public static let supportedExtensions: Set<String> = [
        "png", "jpg", "jpeg", "bmp", "tiff", "tif", "webp", "heic"
    ]

    public static func probeFolder(_ folderURL: URL) async throws -> ImageSequenceAnalysis {
        let urls = try await Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            let contents = try fm.contentsOfDirectory(
                at: folderURL,
                includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants]
            )
            return contents.filter { url in
                supportedExtensions.contains(url.pathExtension.lowercased())
            }
        }.value

        return try await probeFiles(urls)
    }

    public static func probeFiles(_ urls: [URL]) async throws -> ImageSequenceAnalysis {
        let filtered = urls.filter { supportedExtensions.contains($0.pathExtension.lowercased()) }
        guard !filtered.isEmpty else {
            throw ImageSequenceProbeError.noSupportedImagesFound
        }

        // Natural numeric sort so frame_2.png precedes frame_10.png
        let sorted = filtered.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }

        let entries: [ImageFileEntry] = await Task.detached(priority: .userInitiated) {
            sorted.compactMap { inspectImageHeader(at: $0) }
        }.value

        guard !entries.isEmpty else {
            throw ImageSequenceProbeError.unreadableImages
        }

        return buildAnalysis(from: entries)
    }

    public static func inspectImageHeader(at url: URL) -> ImageFileEntry? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let height = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              width > 0, height > 0 else {
            return nil
        }

        let hasAlpha = (props[kCGImagePropertyHasAlpha] as? Bool) ?? false
        let fileSize = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0
        return ImageFileEntry(url: url, width: width, height: height, hasAlpha: hasAlpha, fileSize: fileSize)
    }

    public static func buildAnalysis(from entries: [ImageFileEntry]) -> ImageSequenceAnalysis {
        var counts: [String: (width: Int, height: Int, count: Int)] = [:]
        var hasAlpha = false
        var hasAnyOdd = false

        for entry in entries {
            if entry.hasAlpha { hasAlpha = true }
            if entry.hasOddDimensions { hasAnyOdd = true }
            let key = "\(entry.width)x\(entry.height)"
            if var bucket = counts[key] {
                bucket.count += 1
                counts[key] = bucket
            } else {
                counts[key] = (entry.width, entry.height, 1)
            }
        }

        let buckets = counts.values
            .map { DimensionBucket(width: $0.width, height: $0.height, count: $0.count) }
            .sorted { lhs, rhs in
                if lhs.count != rhs.count { return lhs.count > rhs.count }
                return (lhs.width * lhs.height) > (rhs.width * rhs.height)
            }

        let mostCommon = buckets[0]
        let hasMixed = buckets.count > 1

        let evenTargetW = mostCommon.width % 2 == 0 ? mostCommon.width : max(2, mostCommon.width - 1)
        let evenTargetH = mostCommon.height % 2 == 0 ? mostCommon.height : max(2, mostCommon.height - 1)

        var warnings: [MediaWarning] = []
        if hasMixed {
            let bucketSummary = buckets.prefix(3).map { "\($0.resolutionLabel) (\($0.count))" }.joined(separator: ", ")
            warnings.append(
                MediaWarning(
                    id: "image-seq-mixed-sizes",
                    severity: .warning,
                    title: "Mixed Image Dimensions (\(buckets.count) sizes detected)",
                    message: "Found \(bucketSummary). Standardize frame dimensions before encoding:",
                    actions: [
                        FixAction(
                            id: "seq-fit-pad",
                            title: "Fit + Pad (\(evenTargetW)×\(evenTargetH))",
                            kind: .fitWithPad(width: evenTargetW, height: evenTargetH, color: "black")
                        ),
                        FixAction(
                            id: "seq-crop-fill",
                            title: "Crop to Fill (\(evenTargetW)×\(evenTargetH))",
                            kind: .cropToFill(width: evenTargetW, height: evenTargetH)
                        ),
                        FixAction(
                            id: "seq-stretch",
                            title: "Stretch (\(evenTargetW)×\(evenTargetH))",
                            kind: .stretchToSize(width: evenTargetW, height: evenTargetH)
                        )
                    ]
                )
            )
        } else if hasAnyOdd {
            warnings.append(
                MediaWarning(
                    id: "image-seq-odd-dimensions",
                    severity: .warning,
                    title: "Odd Image Dimensions (\(mostCommon.resolutionLabel))",
                    message: "Video encoders with yuv420p require even pixel dimensions. Apply a 1-click fix:",
                    actions: [
                        FixAction(id: "seq-scale-even", title: "Scale to Even", kind: .scaleToEven),
                        FixAction(id: "seq-crop-1px", title: "Crop 1px", kind: .cropToEven),
                        FixAction(id: "seq-pad-1px", title: "Pad 1px", kind: .padToEven)
                    ]
                )
            )
        }

        return ImageSequenceAnalysis(
            entries: entries,
            dimensionBuckets: buckets,
            mostCommonDimension: mostCommon,
            hasMixedSizes: hasMixed,
            hasAnyOddDimensions: hasAnyOdd,
            hasAlpha: hasAlpha,
            warnings: warnings
        )
    }
}

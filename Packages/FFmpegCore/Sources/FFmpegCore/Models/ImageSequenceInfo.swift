import Foundation

/// Metadata for a single image file in an image sequence.
public struct ImageFileEntry: Codable, Sendable, Equatable, Identifiable {
    public var id: String { url.path }
    public let url: URL
    public let width: Int
    public let height: Int
    public let hasAlpha: Bool
    public let fileSize: Int64

    public init(url: URL, width: Int, height: Int, hasAlpha: Bool, fileSize: Int64) {
        self.url = url
        self.width = width
        self.height = height
        self.hasAlpha = hasAlpha
        self.fileSize = fileSize
    }

    public var hasOddDimensions: Bool {
        width % 2 != 0 || height % 2 != 0
    }

    public var resolutionLabel: String {
        "\(width)×\(height)"
    }
}

/// Summary count for images sharing the same pixel dimensions.
public struct DimensionBucket: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(width)x\(height)" }
    public let width: Int
    public let height: Int
    public let count: Int

    public init(width: Int, height: Int, count: Int) {
        self.width = width
        self.height = height
        self.count = count
    }

    public var hasOddDimensions: Bool {
        width % 2 != 0 || height % 2 != 0
    }

    public var resolutionLabel: String {
        "\(width)×\(height)"
    }
}

/// Result of inspecting an image folder or file selection via ImageIO.
public struct ImageSequenceAnalysis: Codable, Sendable, Equatable {
    public let entries: [ImageFileEntry]
    public let dimensionBuckets: [DimensionBucket]
    public let mostCommonDimension: DimensionBucket
    public let hasMixedSizes: Bool
    public let hasAnyOddDimensions: Bool
    public let hasAlpha: Bool
    public let warnings: [MediaWarning]

    public init(
        entries: [ImageFileEntry],
        dimensionBuckets: [DimensionBucket],
        mostCommonDimension: DimensionBucket,
        hasMixedSizes: Bool,
        hasAnyOddDimensions: Bool,
        hasAlpha: Bool,
        warnings: [MediaWarning]
    ) {
        self.entries = entries
        self.dimensionBuckets = dimensionBuckets
        self.mostCommonDimension = mostCommonDimension
        self.hasMixedSizes = hasMixedSizes
        self.hasAnyOddDimensions = hasAnyOddDimensions
        self.hasAlpha = hasAlpha
        self.warnings = warnings
    }

    public var totalImages: Int { entries.count }
    public var needsResolutionNormalization: Bool { hasMixedSizes || hasAnyOddDimensions }
}

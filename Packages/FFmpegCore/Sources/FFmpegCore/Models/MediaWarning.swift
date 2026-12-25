import Foundation

public enum WarningSeverity: String, Sendable, Equatable, Codable {
    case warning
    case info
}

/// Concrete 1-click fix actions attached to an actionable warning banner.
public enum FixActionKind: Sendable, Equatable, Codable {
    case scaleToEven
    case cropToEven
    case padToEven
    case fitWithPad(width: Int, height: Int, color: String)
    case cropToFill(width: Int, height: Int)
    case stretchToSize(width: Int, height: Int)
    case enableMergeNormalization(width: Int, height: Int, fitMode: ResizeFitMode)
    case reduceFrameExtractFPS(Double)
    case downscaleToHeight(Int)
}

/// A user-facing button displayed inside a `FixBannerView`.
public struct FixAction: Sendable, Equatable, Identifiable, Codable {
    public let id: String
    public let title: String
    public let kind: FixActionKind

    public init(id: String, title: String, kind: FixActionKind) {
        self.id = id
        self.title = title
        self.kind = kind
    }
}

/// Structured warning with zero or more actionable fixes.
public struct MediaWarning: Sendable, Equatable, Identifiable, Codable {
    public let id: String
    public let severity: WarningSeverity
    public let title: String
    public let message: String
    public let actions: [FixAction]

    public init(
        id: String,
        severity: WarningSeverity,
        title: String,
        message: String,
        actions: [FixAction] = []
    ) {
        self.id = id
        self.severity = severity
        self.title = title
        self.message = message
        self.actions = actions
    }
}

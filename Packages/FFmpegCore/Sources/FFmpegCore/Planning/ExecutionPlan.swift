import Foundation

/// A temporary manifest/list file that must be materialized before running an FFmpeg step.
public struct PreparedTempFile: Sendable, Equatable {
    public let url: URL
    public let contents: String

    public init(url: URL, contents: String) {
        self.url = url
        self.contents = contents
    }
}

/// A single FFmpeg CLI invocation inside an `ExecutionPlan`.
public struct FFmpegStep: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let label: String
    public let arguments: [String]
    public let expectedDuration: Double?
    public let expectedFrames: Int?
    public let weight: Double
    public let preparedFiles: [PreparedTempFile]

    public init(
        id: UUID = UUID(),
        label: String,
        arguments: [String],
        expectedDuration: Double? = nil,
        expectedFrames: Int? = nil,
        weight: Double = 1.0,
        preparedFiles: [PreparedTempFile] = []
    ) {
        self.id = id
        self.label = label
        self.arguments = arguments
        self.expectedDuration = expectedDuration
        self.expectedFrames = expectedFrames
        self.weight = weight
        self.preparedFiles = preparedFiles
    }

    public func displayCommand(executable: String = "ffmpeg") -> String {
        ArgumentTokenizer.formatCommand(executable: executable, arguments: arguments)
    }
}

/// Complete compiled execution plan for any FFmpegGUI operation.
public struct ExecutionPlan: Sendable, Equatable {
    public let title: String
    public let steps: [FFmpegStep]
    public let outputURLs: [URL]
    public let tempArtifacts: [URL]

    public init(
        title: String,
        steps: [FFmpegStep],
        outputURLs: [URL],
        tempArtifacts: [URL] = []
    ) {
        self.title = title
        self.steps = steps
        self.outputURLs = outputURLs
        self.tempArtifacts = tempArtifacts
    }

    public func displayCommands(executable: String = "ffmpeg") -> [String] {
        steps.map { $0.displayCommand(executable: executable) }
    }

    public var combinedDisplayCommand: String {
        displayCommands().joined(separator: "\n")
    }
}

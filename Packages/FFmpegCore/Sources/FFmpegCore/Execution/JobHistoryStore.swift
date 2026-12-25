import Foundation

/// Codable snapshot of a finished job persisted across app restarts.
public struct JobHistoryRecord: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let title: String
    public let workspaceTag: String
    public let status: JobStatus
    public let createdAt: Date
    public let finishedAt: Date?
    public let errorMessage: String?
    public let outputURLs: [URL]
    public let displayCommands: [String]
    public let inputFileSizeBytes: Int64?
    public let outputFileSizeBytes: Int64?
    public let originSpec: JobOriginSpec?

    public init(
        id: UUID,
        title: String,
        workspaceTag: String,
        status: JobStatus,
        createdAt: Date,
        finishedAt: Date?,
        errorMessage: String?,
        outputURLs: [URL],
        displayCommands: [String],
        inputFileSizeBytes: Int64?,
        outputFileSizeBytes: Int64?,
        originSpec: JobOriginSpec?
    ) {
        self.id = id
        self.title = title
        self.workspaceTag = workspaceTag
        self.status = status
        self.createdAt = createdAt
        self.finishedAt = finishedAt
        self.errorMessage = errorMessage
        self.outputURLs = outputURLs
        self.displayCommands = displayCommands
        self.inputFileSizeBytes = inputFileSizeBytes
        self.outputFileSizeBytes = outputFileSizeBytes
        self.originSpec = originSpec
    }
}

/// Persists recent completed/failed/cancelled jobs as JSON inside Application Support.
public final class JobHistoryStore: @unchecked Sendable {
    public let storageURL: URL
    public let maxRecords: Int

    public init(storageURL: URL? = nil, maxRecords: Int = 50) {
        self.maxRecords = max(1, maxRecords)
        if let storageURL {
            self.storageURL = storageURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.storageURL = appSupport
                .appendingPathComponent("FFmpegGUI", isDirectory: true)
                .appendingPathComponent("history.json")
        }
    }

    public func load() -> [JobHistoryRecord] {
        guard FileManager.default.fileExists(atPath: storageURL.path) else {
            return []
        }
        do {
            let data = try Data(contentsOf: storageURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let records = try decoder.decode([JobHistoryRecord].self, from: data)
            return Array(records.prefix(maxRecords))
        } catch {
            return []
        }
    }

    public func save(_ records: [JobHistoryRecord]) {
        do {
            let dir = storageURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let capped = Array(records.prefix(maxRecords))
            let data = try encoder.encode(capped)
            try data.write(to: storageURL, options: .atomic)
        } catch {
            // Non-fatal persistence failure; keep in-memory state intact.
        }
    }

    public func clear() {
        try? FileManager.default.removeItem(at: storageURL)
    }

    /// Computes total byte size across files and directories (summing regular files inside folders).
    public static func totalByteSize(of urls: [URL]) -> Int64? {
        let fm = FileManager.default
        var total: Int64 = 0
        var foundAny = false

        for url in urls {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }
            if isDir.boolValue {
                if let enumerator = fm.enumerator(
                    at: url,
                    includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                    options: [.skipsHiddenFiles]
                ) {
                    for case let fileURL as URL in enumerator {
                        if let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                           values.isRegularFile == true,
                           let size = values.fileSize {
                            total += Int64(size)
                            foundAny = true
                        }
                    }
                }
            } else if let attrs = try? fm.attributesOfItem(atPath: url.path),
                      let size = attrs[.size] as? Int64 {
                total += size
                foundAny = true
            }
        }
        return foundAny ? total : nil
    }
}

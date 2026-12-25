import XCTest
@testable import FFmpegCore

final class JobHistoryStoreTests: XCTestCase {
    @MainActor
    func testSaveReloadAndCapAtMaxRecords() {
        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("ffmpeggui_history_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempFile) }

        let store = JobHistoryStore(storageURL: tempFile, maxRecords: 50)
        var records: [JobHistoryRecord] = []
        for idx in 0..<60 {
            let spec = ConvertSpec(
                inputURL: URL(fileURLWithPath: "/tmp/in_\(idx).mp4"),
                outputURL: URL(fileURLWithPath: "/tmp/out_\(idx).mp4")
            )
            records.append(
                JobHistoryRecord(
                    id: UUID(),
                    title: "Job \(idx)",
                    workspaceTag: "Convert & Compress",
                    status: .completed,
                    createdAt: Date(),
                    finishedAt: Date(),
                    errorMessage: nil,
                    outputURLs: [spec.outputURL],
                    displayCommands: ["ffmpeg -i in.mp4 out.mp4"],
                    inputFileSizeBytes: 10_000_000,
                    outputFileSizeBytes: 2_500_000,
                    originSpec: .convert(spec)
                )
            )
        }

        store.save(records)
        let loaded = store.load()
        XCTAssertEqual(loaded.count, 50)
        XCTAssertEqual(loaded.first?.title, "Job 0")
        XCTAssertNotNil(loaded.first?.originSpec)

        let restoredJob = FFmpegJob(restoredRecord: loaded[0])
        XCTAssertTrue(restoredJob.isRestoredHistory)
        XCTAssertEqual(restoredJob.savedPercentage, 75)
        XCTAssertTrue(restoredJob.sizeComparisonText?.contains("-75%") == true)
        XCTAssertFalse(restoredJob.canRetry)
    }
}

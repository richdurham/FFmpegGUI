import XCTest
@testable import FFmpegCore

final class ProgressParserTests: XCTestCase {
    func testChunkSplitProgressParsing() {
        var parser = ProgressParser(expectedDuration: 10.0)

        let chunk1 = "frame=60\nfps=30.0\nout_time_us=250"
        let snaps1 = parser.feed(chunk1)
        XCTAssertTrue(snaps1.isEmpty)

        let chunk2 = "0000\nspeed=2.5x\ntotal_size=102400\nprogress=continue\n"
        let snaps2 = parser.feed(chunk2)
        XCTAssertEqual(snaps2.count, 1)

        let snap = snaps2[0]
        XCTAssertEqual(snap.frame, 60)
        XCTAssertEqual(snap.fps ?? 0, 30.0, accuracy: 0.01)
        XCTAssertEqual(snap.outTimeSeconds ?? 0, 2.5, accuracy: 0.001)
        XCTAssertEqual(snap.speed ?? 0, 2.5, accuracy: 0.01)
        XCTAssertEqual(snap.fraction, 0.25, accuracy: 0.001)
        XCTAssertEqual(snap.estimatedRemainingSeconds ?? 0, 3.0, accuracy: 0.01)
        XCTAssertFalse(snap.isEnd)

        let endSnaps = parser.feed("out_time_us=10000000\nprogress=end\n")
        XCTAssertEqual(endSnaps.count, 1)
        XCTAssertTrue(endSnaps[0].isEnd)
        XCTAssertEqual(endSnaps[0].fraction, 1.0, accuracy: 0.001)
    }

    func testFrameBasedProgressParsing() {
        var parser = ProgressParser(expectedDuration: nil, expectedFrames: 200)
        let snaps = parser.feed("frame=50\nfps=25.0\nprogress=continue\n")
        XCTAssertEqual(snaps.count, 1)
        XCTAssertEqual(snaps[0].fraction, 0.25, accuracy: 0.001)
        XCTAssertEqual(snaps[0].estimatedRemainingSeconds ?? 0, 6.0, accuracy: 0.01)
    }
}

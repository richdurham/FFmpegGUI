import XCTest
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import FFmpegCore

final class ImageSequenceProberTests: XCTestCase {
    func testRealImageIODimensionsNaturalSortAndWarnings() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ffmpeggui_imgprobe_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        try writeTestPNG(to: tempDir.appendingPathComponent("frame_10.png"), width: 100, height: 80)
        try writeTestPNG(to: tempDir.appendingPathComponent("frame_2.png"), width: 100, height: 80)
        try writeTestPNG(to: tempDir.appendingPathComponent("frame_1.png"), width: 101, height: 80)

        let analysis = try await ImageSequenceProber.probeFolder(tempDir)
        XCTAssertEqual(analysis.totalImages, 3)
        // Natural numeric sort: frame_1, frame_2, frame_10
        XCTAssertEqual(analysis.entries.map(\.url.lastPathComponent), ["frame_1.png", "frame_2.png", "frame_10.png"])
        XCTAssertEqual(analysis.mostCommonDimension.width, 100)
        XCTAssertEqual(analysis.mostCommonDimension.height, 80)
        XCTAssertTrue(analysis.hasMixedSizes)
        XCTAssertTrue(analysis.hasAnyOddDimensions)
        XCTAssertEqual(analysis.warnings.count, 1)
        XCTAssertEqual(analysis.warnings[0].actions.count, 3)
    }

    func testOddOnlyWarningEmitsEvenFixActions() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ffmpeggui_imgodd_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        try writeTestPNG(to: tempDir.appendingPathComponent("a.png"), width: 101, height: 55)
        try writeTestPNG(to: tempDir.appendingPathComponent("b.png"), width: 101, height: 55)

        let analysis = try await ImageSequenceProber.probeFolder(tempDir)
        XCTAssertFalse(analysis.hasMixedSizes)
        XCTAssertTrue(analysis.hasAnyOddDimensions)
        XCTAssertEqual(analysis.warnings.first?.actions.map(\.kind), [.scaleToEven, .cropToEven, .padToEven])
    }

    private func writeTestPNG(to url: URL, width: Int, height: Int) throws {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let cgImage = context.makeImage() else {
            XCTFail("Failed to allocate test CGImage")
            return
        }

        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            XCTFail("Failed to create CGImageDestination")
            return
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
    }
}

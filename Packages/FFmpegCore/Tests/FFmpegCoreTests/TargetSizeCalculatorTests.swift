import XCTest
@testable import FFmpegCore

final class TargetSizeCalculatorTests: XCTestCase {
    func testDiscord8MBLeavesHeadroom() throws {
        let calc = try XCTUnwrap(
            TargetSizeCalculator.calculate(
                targetMegabytes: 8,
                durationSeconds: 30,
                sourceWidth: 1920,
                sourceHeight: 1080,
                hasAudio: true
            )
        )
        // 8 MB * 8000 * 0.95 / 30 = 2026 kbps total
        XCTAssertEqual(calc.recommendedAudioBitrateKbps, 128)
        XCTAssertLessThan(calc.recommendedVideoBitrateKbps + calc.recommendedAudioBitrateKbps, 2030)
        XCTAssertGreaterThan(calc.recommendedVideoBitrateKbps, 1850)
        XCTAssertNil(calc.warning)
    }

    func testTightBudgetReducesAudioAndSuggestsDownscale() throws {
        let calc = try XCTUnwrap(
            TargetSizeCalculator.calculate(
                targetMegabytes: 8,
                durationSeconds: 120,
                sourceWidth: 1920,
                sourceHeight: 1080,
                hasAudio: true
            )
        )
        // 8 MB * 8000 * 0.95 / 120 = 506 kbps total -> tight budget
        XCTAssertEqual(calc.recommendedAudioBitrateKbps, 64)
        XCTAssertEqual(calc.suggestedDownscaleHeight, 480)
        XCTAssertNotNil(calc.warning)
        XCTAssertEqual(calc.warning?.actions.first?.kind, .downscaleToHeight(480))
    }

    func testInvalidInputsReturnNil() {
        XCTAssertNil(TargetSizeCalculator.calculate(targetMegabytes: 0, durationSeconds: 10))
        XCTAssertNil(TargetSizeCalculator.calculate(targetMegabytes: 8, durationSeconds: 0))
    }
}

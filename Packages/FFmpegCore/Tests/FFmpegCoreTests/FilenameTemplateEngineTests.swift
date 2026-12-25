import XCTest
@testable import FFmpegCore

final class FilenameTemplateEngineTests: XCTestCase {
    func testTokenSubstitutionAndFormatting() {
        var components = DateComponents()
        components.year = 2026
        components.month = 12
        components.day = 25
        let fixedDate = Calendar(identifier: .gregorian).date(from: components)!

        let ctx = FilenameTemplateContext(
            originalName: "Vacation:Clip/01",
            codec: "h264_videotoolbox",
            width: 1920,
            height: 1080,
            fps: 30,
            index: 3,
            date: fixedDate
        )

        let result = FilenameTemplateEngine.render(
            template: "{index}_{name}_{height}p_{codec}_{fps}_{date}",
            context: ctx
        )
        XCTAssertEqual(result, "03_Vacation_Clip_01_1080p_h264_30fps_2026-12-25")
    }

    func testMissingOptionalTokensCollapseSeparators() {
        let ctx = FilenameTemplateContext(originalName: "clip")
        let result = FilenameTemplateEngine.render(template: "{name}_{height}_{codec}", context: ctx)
        XCTAssertEqual(result, "clip")
    }

    func testEmptyTemplateFallsBackToOriginalName() {
        let ctx = FilenameTemplateContext(originalName: "raw_video")
        XCTAssertEqual(FilenameTemplateEngine.render(template: "   ", context: ctx), "raw_video")
    }
}

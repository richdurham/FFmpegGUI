import XCTest
@testable import FFmpegCore

final class ArgumentTokenizerTests: XCTestCase {
    func testTokenizeSimpleAndQuotedArgs() throws {
        let tokens = try ArgumentTokenizer.tokenize(#"-vf "drawtext=text='hello world'" -metadata title="My Movie" -tune film"#)
        XCTAssertEqual(tokens, [
            "-vf",
            "drawtext=text='hello world'",
            "-metadata",
            "title=My Movie",
            "-tune",
            "film"
        ])
    }

    func testTokenizeUnterminatedQuoteThrows() {
        XCTAssertThrowsError(try ArgumentTokenizer.tokenize("-metadata title=\"unclosed")) { error in
            XCTAssertEqual(error as? TokenizationError, .unterminatedQuote)
        }
    }

    func testShellQuoteEscapesSpacesAndQuotes() {
        XCTAssertEqual(ArgumentTokenizer.shellQuote("simple.mp4"), "simple.mp4")
        XCTAssertEqual(ArgumentTokenizer.shellQuote("my movie.mp4"), "'my movie.mp4'")
        XCTAssertEqual(ArgumentTokenizer.shellQuote("bob's.mp4"), "'bob'\\''s.mp4'")
    }

    func testBitrateValidation() {
        XCTAssertTrue(ArgumentTokenizer.isValidBitrate(""))
        XCTAssertTrue(ArgumentTokenizer.isValidBitrate("2M"))
        XCTAssertTrue(ArgumentTokenizer.isValidBitrate("192k"))
        XCTAssertTrue(ArgumentTokenizer.isValidBitrate("2.5M"))
        XCTAssertTrue(ArgumentTokenizer.isValidBitrate("1500000"))
        XCTAssertFalse(ArgumentTokenizer.isValidBitrate("abc"))
        XCTAssertFalse(ArgumentTokenizer.isValidBitrate("200x"))
    }

    func testTimecodeParsingAndFormatting() {
        XCTAssertEqual(ArgumentTokenizer.parseTimecode("90.5") ?? -1, 90.5, accuracy: 0.001)
        XCTAssertEqual(ArgumentTokenizer.parseTimecode("01:30") ?? -1, 90.0, accuracy: 0.001)
        XCTAssertEqual(ArgumentTokenizer.parseTimecode("01:02:03.500") ?? -1, 3723.5, accuracy: 0.001)
        XCTAssertNil(ArgumentTokenizer.parseTimecode("bad"))
        XCTAssertEqual(ArgumentTokenizer.formatTimecode(3723.5), "01:02:03.500")
    }
}

import XCTest
@testable import FFmpegCore

final class MediaProberTests: XCTestCase {
    func testParseVideoAndAudioJSON() throws {
        let json = """
        {
          "streams": [
            {
              "index": 0,
              "codec_type": "video",
              "codec_name": "h264",
              "width": 1921,
              "height": 1080,
              "pix_fmt": "yuv420p",
              "r_frame_rate": "30000/1001",
              "avg_frame_rate": "30000/1001",
              "bit_rate": "5000000"
            },
            {
              "index": 1,
              "codec_type": "audio",
              "codec_name": "aac",
              "channels": 2,
              "sample_rate": "48000",
              "tags": { "language": "eng" }
            }
          ],
          "format": {
            "format_name": "mov,mp4,m4a,3gp,3g2,mj2",
            "duration": "12.500",
            "size": "8000000"
          }
        }
        """.data(using: .utf8)!

        let info = try MediaProber.parseFFprobeJSON(json, url: URL(fileURLWithPath: "/tmp/sample.mp4"))
        XCTAssertTrue(info.hasVideo)
        XCTAssertTrue(info.hasAudio)
        XCTAssertTrue(info.hasOddDimensions)
        XCTAssertEqual(info.primaryVideo?.width, 1921)
        XCTAssertEqual(info.primaryVideo?.height, 1080)
        XCTAssertEqual(info.primaryVideo?.frameRate ?? 0, 29.97, accuracy: 0.01)
        XCTAssertEqual(info.duration ?? 0, 12.5, accuracy: 0.001)
        XCTAssertEqual(info.audioStreams.first?.language, "eng")

        let warnings = MediaProber.warningsForConvert(
            media: info,
            videoCodec: .h264,
            resizeEnabled: false,
            oddFix: .none
        )
        XCTAssertEqual(warnings.count, 1)
        XCTAssertEqual(warnings[0].actions.map(\.kind), [.scaleToEven, .cropToEven, .padToEven])
    }

    func testParseAudioOnlyJSON() throws {
        let json = """
        {
          "streams": [
            {
              "index": 0,
              "codec_type": "audio",
              "codec_name": "mp3",
              "channels": 2,
              "sample_rate": "44100"
            }
          ],
          "format": {
            "format_name": "mp3",
            "duration": "180.0"
          }
        }
        """.data(using: .utf8)!

        let info = try MediaProber.parseFFprobeJSON(json, url: URL(fileURLWithPath: "/tmp/song.mp3"), fileSize: 4096)
        XCTAssertFalse(info.hasVideo)
        XCTAssertTrue(info.hasAudio)
        XCTAssertFalse(info.hasOddDimensions)
        XCTAssertEqual(info.fileSize, 4096)
    }

    func testParseEncodersOutput() {
        let sample = """
         V....D libx264              libx264 H.264
         V....D h264_videotoolbox    VideoToolbox H.264
         V....D hevc_videotoolbox    VideoToolbox H.265
         A....D aac                  AAC
        """
        let set = FFmpegLocator.parseEncodersOutput(sample)
        let caps = EncoderCapabilities(availableEncoders: set)
        XCTAssertTrue(caps.hasLibX264)
        XCTAssertTrue(caps.hasH264VideoToolbox)
        XCTAssertTrue(caps.hasHEVCVideoToolbox)
        XCTAssertFalse(caps.hasLibWebPAnim)
    }
}

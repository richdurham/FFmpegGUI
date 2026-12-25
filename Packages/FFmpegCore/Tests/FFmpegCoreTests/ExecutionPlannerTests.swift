import XCTest
@testable import FFmpegCore

final class ExecutionPlannerTests: XCTestCase {
    private let fullCaps = EncoderCapabilities(availableEncoders: [
        "libx264", "libx265", "h264_videotoolbox", "hevc_videotoolbox",
        "prores_ks", "prores_videotoolbox", "libvpx-vp9", "libwebp_anim", "aac"
    ])

    func testConvertVideoToolboxAndBilinearFilter() throws {
        let spec = ConvertSpec(
            inputURL: URL(fileURLWithPath: "/tmp/in.mov"),
            outputURL: URL(fileURLWithPath: "/tmp/out.mp4"),
            container: .mp4,
            videoCodec: .h264,
            audioCodec: .aac,
            useHardwareAcceleration: true,
            quality: .crf(20),
            resizeEnabled: true,
            targetWidth: 1280,
            targetHeight: 720,
            fitMode: .fitPad,
            scaleAlgorithm: .bilinear,
            transform: .rotate90CW,
            fastStart: true,
            customExtraArgs: "-metadata title=\"Demo Clip\""
        )

        let plan = try ExecutionPlanner.plan(convert: spec, capabilities: fullCaps)
        XCTAssertEqual(plan.steps.count, 1)
        let args = plan.steps[0].arguments
        XCTAssertTrue(args.contains("h264_videotoolbox"))
        XCTAssertTrue(args.contains("-q:v"))
        XCTAssertTrue(args.contains("-vf"))
        let vfIndex = args.firstIndex(of: "-vf")!
        let vf = args[vfIndex + 1]
        XCTAssertTrue(vf.contains("transpose=1"))
        XCTAssertTrue(vf.contains("flags=bilinear"))
        XCTAssertTrue(vf.contains("pad=1280:720"))
        XCTAssertTrue(args.contains("title=Demo Clip"))
    }

    func testCutTrimFastSingleAndRemoveSegments() throws {
        let trimSpec = CutTrimSpec(
            inputURL: URL(fileURLWithPath: "/tmp/video.mp4"),
            outputURL: URL(fileURLWithPath: "/tmp/trimmed.mp4"),
            mode: .singleTrim,
            accuracy: .fastCopy,
            trimRange: TimeSegment(startSeconds: 5.0, endSeconds: 15.0),
            totalDuration: 30.0
        )
        let trimPlan = try ExecutionPlanner.plan(cutTrim: trimSpec, capabilities: fullCaps)
        let args = trimPlan.steps[0].arguments
        XCTAssertEqual(args[0], "-ss")
        XCTAssertEqual(args[1], "5.000")
        XCTAssertTrue(args.contains("-t"))
        let tIdx = args.firstIndex(of: "-t")!
        XCTAssertEqual(args[tIdx + 1], "10.000")

        // Remove middle segment [10..20] from 30s silent video -> keeps [0..10] and [20..30], no audio filter!
        let removeSpec = CutTrimSpec(
            inputURL: URL(fileURLWithPath: "/tmp/silent.mp4"),
            outputURL: URL(fileURLWithPath: "/tmp/removed.mp4"),
            mode: .removeSegments,
            accuracy: .frameAccurate,
            trimRange: TimeSegment(startSeconds: 0, endSeconds: 30),
            segments: [TimeSegment(startSeconds: 10, endSeconds: 20)],
            totalDuration: 30,
            hasAudio: false
        )
        let removePlan = try ExecutionPlanner.plan(cutTrim: removeSpec, capabilities: fullCaps)
        let fcIdx = removePlan.steps[0].arguments.firstIndex(of: "-filter_complex")!
        let fc = removePlan.steps[0].arguments[fcIdx + 1]
        XCTAssertTrue(fc.contains("concat=n=2:v=1:a=0[v_out]"))
        XCTAssertFalse(fc.contains("[0:a]"))
        XCTAssertTrue(removePlan.steps[0].arguments.contains("-an"))
    }

    func testMergeNormalizedInjectsSilenceForMutedClip() throws {
        let clip1 = MediaInfo(
            url: URL(fileURLWithPath: "/tmp/a.mp4"),
            formatName: "mp4",
            duration: 5.0,
            fileSize: 1000,
            videoStreams: [VideoStreamInfo(index: 0, codecName: "h264", width: 1920, height: 1080, frameRate: 30)],
            audioStreams: [AudioStreamInfo(index: 1, audioTrackIndex: 0, codecName: "aac")]
        )
        let clip2 = MediaInfo(
            url: URL(fileURLWithPath: "/tmp/b.mov"),
            formatName: "mov",
            duration: 4.0,
            fileSize: 1000,
            videoStreams: [VideoStreamInfo(index: 0, codecName: "hevc", width: 1280, height: 720, frameRate: 60)],
            audioStreams: []
        )

        let analysis = MergeAnalyzer.summarize(clips: [clip1, clip2])
        XCTAssertFalse(analysis.canStreamCopy)
        XCTAssertTrue(analysis.hasMixedResolutions)
        XCTAssertTrue(analysis.hasMixedAudioPresence)
        XCTAssertEqual(analysis.warnings.count, 1)

        let spec = MergeSpec(
            clipInfos: [clip1, clip2],
            outputURL: URL(fileURLWithPath: "/tmp/merged.mp4"),
            normalize: true,
            targetWidth: 1920,
            targetHeight: 1080
        )
        let plan = try ExecutionPlanner.plan(merge: spec, capabilities: fullCaps)
        let fcIdx = plan.steps[0].arguments.firstIndex(of: "-filter_complex")!
        let fc = plan.steps[0].arguments[fcIdx + 1]
        XCTAssertTrue(fc.contains("anullsrc="))
        XCTAssertTrue(fc.contains("concat=n=2:v=1:a=1[v_out][a_out]"))
    }

    func testImageSequencePingPongAndVideoToFrames() throws {
        let entries = [
            ImageFileEntry(url: URL(fileURLWithPath: "/tmp/1.png"), width: 100, height: 100, hasAlpha: true, fileSize: 10),
            ImageFileEntry(url: URL(fileURLWithPath: "/tmp/2.png"), width: 100, height: 100, hasAlpha: true, fileSize: 10),
            ImageFileEntry(url: URL(fileURLWithPath: "/tmp/3.png"), width: 100, height: 100, hasAlpha: true, fileSize: 10)
        ]
        let imgSpec = ImageToVideoSpec(
            entries: entries,
            outputURL: URL(fileURLWithPath: "/tmp/anim.mov"),
            videoCodec: .prores4444,
            pingPong: true
        )
        let imgPlan = try ExecutionPlanner.plan(imageToVideo: imgSpec, capabilities: fullCaps)
        XCTAssertEqual(imgPlan.steps[0].preparedFiles.count, 1)
        let manifest = imgPlan.steps[0].preparedFiles[0].contents
        // 1, 2, 3, 2 + repeated final file line = 5 file lines
        let fileLines = manifest.components(separatedBy: "\n").filter { $0.hasPrefix("file ") }
        XCTAssertEqual(fileLines.count, 5)
        XCTAssertTrue(imgPlan.steps[0].arguments.contains("yuva444p10le"))

        let framesSpec = VideoToFramesSpec(
            inputURL: URL(fileURLWithPath: "/tmp/in.mp4"),
            outputFolderURL: URL(fileURLWithPath: "/tmp/frames"),
            mode: .exactCount,
            exactFrameCount: 12,
            sourceDuration: 6.0
        )
        XCTAssertEqual(framesSpec.estimatedFrameCount, 12)
        let framesPlan = try ExecutionPlanner.plan(videoToFrames: framesSpec)
        XCTAssertTrue(framesPlan.steps[0].arguments.contains("-frames:v"))
        XCTAssertTrue(framesPlan.steps[0].arguments.contains("12"))
    }

    func testTwoPassGifAndMissingWebPEncoderError() throws {
        let gifSpec = AnimatedLoopSpec(
            inputURL: URL(fileURLWithPath: "/tmp/in.mp4"),
            outputURL: URL(fileURLWithPath: "/tmp/out.gif"),
            format: .gif,
            fps: 15,
            width: 480
        )
        let gifPlan = try ExecutionPlanner.plan(animatedLoop: gifSpec, capabilities: fullCaps)
        XCTAssertEqual(gifPlan.steps.count, 2)
        XCTAssertEqual(gifPlan.tempArtifacts.count, 1)
        XCTAssertTrue(gifPlan.steps[0].arguments.contains(where: { $0.contains("palettegen") }))
        XCTAssertTrue(gifPlan.steps[1].arguments.contains(where: { $0.contains("paletteuse") }))

        let noWebPCaps = EncoderCapabilities(availableEncoders: ["libx264"])
        let webpSpec = AnimatedLoopSpec(
            inputURL: URL(fileURLWithPath: "/tmp/in.mp4"),
            outputURL: URL(fileURLWithPath: "/tmp/out.webp"),
            format: .webp
        )
        XCTAssertThrowsError(try ExecutionPlanner.plan(animatedLoop: webpSpec, capabilities: noWebPCaps)) { error in
            XCTAssertEqual(error as? PlanningError, .encoderUnavailable("libwebp_anim"))
        }
    }

    func testEveryNthFrameUsesFPSModeAndSanitizesPrefix() throws {
        let spec = VideoToFramesSpec(
            inputURL: URL(fileURLWithPath: "/tmp/in.mp4"),
            outputFolderURL: URL(fileURLWithPath: "/tmp/frames"),
            filenamePrefix: "../../evil%100",
            mode: .everyNthFrame,
            everyNthFrame: 5
        )
        let plan = try ExecutionPlanner.plan(videoToFrames: spec)
        let args = plan.steps[0].arguments
        XCTAssertTrue(args.contains("-fps_mode"))
        XCTAssertFalse(args.contains("-vsync"))
        let output = try XCTUnwrap(args.last)
        XCTAssertFalse(output.contains(".."))
        XCTAssertTrue(output.contains("%%100_%04d.png"))
    }

    func testInvertedTrimRangesThrowInvalidSegment() {
        let framesSpec = VideoToFramesSpec(
            inputURL: URL(fileURLWithPath: "/tmp/in.mp4"),
            outputFolderURL: URL(fileURLWithPath: "/tmp/frames"),
            startSeconds: 10,
            endSeconds: 5
        )
        XCTAssertThrowsError(try ExecutionPlanner.plan(videoToFrames: framesSpec))

        let gifSpec = AnimatedLoopSpec(
            inputURL: URL(fileURLWithPath: "/tmp/in.mp4"),
            outputURL: URL(fileURLWithPath: "/tmp/out.gif"),
            startSeconds: 5,
            endSeconds: 5
        )
        XCTAssertThrowsError(try ExecutionPlanner.plan(animatedLoop: gifSpec))
    }

    func testNormalizedMergeNeverEmitsCopyEncoder() throws {
        let clip1 = MediaInfo(
            url: URL(fileURLWithPath: "/tmp/a.mp4"),
            formatName: "mp4",
            duration: 2.0,
            fileSize: 100,
            videoStreams: [VideoStreamInfo(index: 0, codecName: "h264", width: 640, height: 480, frameRate: 30)],
            audioStreams: []
        )
        let clip2 = MediaInfo(
            url: URL(fileURLWithPath: "/tmp/b.mp4"),
            formatName: "mp4",
            duration: 2.0,
            fileSize: 100,
            videoStreams: [VideoStreamInfo(index: 0, codecName: "h264", width: 320, height: 240, frameRate: 30)],
            audioStreams: []
        )
        let spec = MergeSpec(
            clipInfos: [clip1, clip2],
            outputURL: URL(fileURLWithPath: "/tmp/merged.mp4"),
            normalize: true,
            targetWidth: 640,
            targetHeight: 480,
            videoCodec: .copy
        )
        let plan = try ExecutionPlanner.plan(merge: spec, capabilities: fullCaps)
        let args = plan.steps[0].arguments
        let cvIndex = try XCTUnwrap(args.firstIndex(of: "-c:v"))
        XCTAssertNotEqual(args[cvIndex + 1], "copy")
    }

    func testEscapeConcatPathStripsNewlinesAndEscapesSpecialChars() {
        let escaped = FilterGraphBuilder.escapeConcatPath("/tmp/a\nb\rc\\d'e.mp4")
        XCTAssertFalse(escaped.contains("\n"))
        XCTAssertFalse(escaped.contains("\r"))
        XCTAssertTrue(escaped.contains(#"\\"#))
        XCTAssertTrue(escaped.contains(#"'\''"#))
    }
}

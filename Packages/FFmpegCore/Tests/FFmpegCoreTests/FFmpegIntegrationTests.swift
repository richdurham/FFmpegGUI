import XCTest
@testable import FFmpegCore

final class FFmpegIntegrationTests: XCTestCase {
    @MainActor
    func testEndToEndSyntheticPipelines() async throws {
        let env = await FFmpegLocator.probeEnvironment()
        guard case .ready(let binaryInfo) = env else {
            throw XCTSkip("FFmpeg binary not found on system; skipping integration tests.")
        }

        let workDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ffmpeggui_int_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: workDir) }

        // 1. Generate a 1-second 320x240 synthetic clip with sine audio
        let sourceURL = workDir.appendingPathComponent("source.mp4")
        let synthStep = FFmpegStep(
            label: "Generate Synthetic Clip",
            arguments: [
                "-f", "lavfi", "-i", "testsrc=duration=1.0:size=320x240:rate=24",
                "-f", "lavfi", "-i", "sine=frequency=440:duration=1.0",
                "-c:v", "libx264", "-pix_fmt", "yuv420p",
                "-c:a", "aac", "-shortest", "-y", sourceURL.path
            ],
            expectedDuration: 1.0
        )

        let queue = JobQueue(ffmpegURL: binaryInfo.ffmpegURL, maxConcurrentJobs: 2)
        let synthJob = queue.enqueue(
            plan: ExecutionPlan(title: "Generate Source", steps: [synthStep], outputURLs: [sourceURL]),
            workspaceTag: "Test"
        )
        await waitUntilFinished(synthJob)
        XCTAssertEqual(synthJob.status, .completed, synthJob.errorMessage ?? "")
        XCTAssertEqual(synthJob.progress, 1.0, accuracy: 0.001)

        // 2. Probe with MediaProber
        let probed = try await MediaProber.probe(url: sourceURL, ffprobeURL: binaryInfo.ffprobeURL)
        XCTAssertEqual(probed.primaryVideo?.width, 320)
        XCTAssertEqual(probed.primaryVideo?.height, 240)
        XCTAssertTrue(probed.hasAudio)

        // 3. Convert
        let convertedURL = workDir.appendingPathComponent("converted.mp4")
        let convertPlan = try ExecutionPlanner.plan(
            convert: ConvertSpec(
                inputURL: sourceURL,
                outputURL: convertedURL,
                container: .mp4,
                videoCodec: .h264,
                audioCodec: .aac,
                useHardwareAcceleration: false,
                quality: .crf(26),
                resizeEnabled: true,
                targetWidth: 160,
                targetHeight: 120,
                expectedDuration: probed.duration
            ),
            capabilities: binaryInfo.capabilities
        )
        let convertJob = queue.enqueue(plan: convertPlan, workspaceTag: "Convert")
        await waitUntilFinished(convertJob)
        XCTAssertEqual(convertJob.status, .completed, convertJob.errorMessage ?? "")
        XCTAssertTrue(FileManager.default.fileExists(atPath: convertedURL.path))

        // 4. Cut / Trim (frame-accurate)
        let trimmedURL = workDir.appendingPathComponent("trimmed.mp4")
        let trimPlan = try ExecutionPlanner.plan(
            cutTrim: CutTrimSpec(
                inputURL: sourceURL,
                outputURL: trimmedURL,
                mode: .singleTrim,
                accuracy: .frameAccurate,
                trimRange: TimeSegment(startSeconds: 0.2, endSeconds: 0.8),
                totalDuration: 1.0,
                hasAudio: true,
                useHardwareAcceleration: false
            ),
            capabilities: binaryInfo.capabilities
        )
        let trimJob = queue.enqueue(plan: trimPlan, workspaceTag: "Cut")
        await waitUntilFinished(trimJob)
        XCTAssertEqual(trimJob.status, .completed, trimJob.errorMessage ?? "")
        XCTAssertTrue(FileManager.default.fileExists(atPath: trimmedURL.path))

        // 5. Extract Audio & Strip Audio
        let extractedAudioURL = workDir.appendingPathComponent("audio.m4a")
        let extractPlan = try ExecutionPlanner.plan(
            audio: AudioOperationSpec(inputURL: sourceURL, outputURL: extractedAudioURL, mode: .extract, audioCodec: .aac)
        )
        let extractJob = queue.enqueue(plan: extractPlan, workspaceTag: "Audio")
        await waitUntilFinished(extractJob)
        XCTAssertEqual(extractJob.status, .completed, extractJob.errorMessage ?? "")
        XCTAssertTrue(FileManager.default.fileExists(atPath: extractedAudioURL.path))

        let mutedURL = workDir.appendingPathComponent("muted.mp4")
        let stripPlan = try ExecutionPlanner.plan(
            audio: AudioOperationSpec(inputURL: sourceURL, outputURL: mutedURL, mode: .strip)
        )
        let stripJob = queue.enqueue(plan: stripPlan, workspaceTag: "Audio")
        await waitUntilFinished(stripJob)
        XCTAssertEqual(stripJob.status, .completed, stripJob.errorMessage ?? "")
        let mutedInfo = try await MediaProber.probe(url: mutedURL, ffprobeURL: binaryInfo.ffprobeURL)
        XCTAssertFalse(mutedInfo.hasAudio)

        // 6. Merge (normalized: audio clip + muted clip)
        let mergedURL = workDir.appendingPathComponent("merged.mp4")
        let mergePlan = try ExecutionPlanner.plan(
            merge: MergeSpec(
                clipInfos: [probed, mutedInfo],
                outputURL: mergedURL,
                normalize: true,
                targetWidth: 320,
                targetHeight: 240,
                targetFrameRate: 24,
                useHardwareAcceleration: false
            ),
            capabilities: binaryInfo.capabilities
        )
        let mergeJob = queue.enqueue(plan: mergePlan, workspaceTag: "Merge")
        await waitUntilFinished(mergeJob)
        XCTAssertEqual(mergeJob.status, .completed, mergeJob.errorMessage ?? "")
        XCTAssertTrue(FileManager.default.fileExists(atPath: mergedURL.path))

        // 7. Video -> Frames -> Video roundtrip
        let framesDir = workDir.appendingPathComponent("frames", isDirectory: true)
        try FileManager.default.createDirectory(at: framesDir, withIntermediateDirectories: true)
        let v2fPlan = try ExecutionPlanner.plan(
            videoToFrames: VideoToFramesSpec(
                inputURL: sourceURL,
                outputFolderURL: framesDir,
                imageFormat: .png,
                mode: .exactCount,
                exactFrameCount: 4,
                sourceDuration: 1.0
            )
        )
        let v2fJob = queue.enqueue(plan: v2fPlan, workspaceTag: "Frames")
        await waitUntilFinished(v2fJob)
        XCTAssertEqual(v2fJob.status, .completed, v2fJob.errorMessage ?? "")

        let probedFrames = try await ImageSequenceProber.probeFolder(framesDir)
        XCTAssertEqual(probedFrames.totalImages, 4)

        let roundtripURL = workDir.appendingPathComponent("roundtrip.mp4")
        let f2vPlan = try ExecutionPlanner.plan(
            imageToVideo: ImageToVideoSpec(
                entries: probedFrames.entries,
                outputURL: roundtripURL,
                frameRate: 8,
                useHardwareAcceleration: false
            ),
            capabilities: binaryInfo.capabilities
        )
        let f2vJob = queue.enqueue(plan: f2vPlan, workspaceTag: "Frames")
        await waitUntilFinished(f2vJob)
        XCTAssertEqual(f2vJob.status, .completed, f2vJob.errorMessage ?? "")
        XCTAssertTrue(FileManager.default.fileExists(atPath: roundtripURL.path))

        // 8. 2-pass GIF
        let gifURL = workDir.appendingPathComponent("loop.gif")
        let gifPlan = try ExecutionPlanner.plan(
            animatedLoop: AnimatedLoopSpec(
                inputURL: sourceURL,
                outputURL: gifURL,
                format: .gif,
                fps: 10,
                width: 160,
                sourceDuration: 1.0
            ),
            capabilities: binaryInfo.capabilities
        )
        let gifJob = queue.enqueue(plan: gifPlan, workspaceTag: "GIF")
        await waitUntilFinished(gifJob)
        XCTAssertEqual(gifJob.status, .completed, gifJob.errorMessage ?? "")
        XCTAssertTrue(FileManager.default.fileExists(atPath: gifURL.path))

        // 9. Video -> Frames (Every Nth Frame using -fps_mode vfr)
        let nthFramesDir = workDir.appendingPathComponent("nth_frames", isDirectory: true)
        try FileManager.default.createDirectory(at: nthFramesDir, withIntermediateDirectories: true)
        let nthPlan = try ExecutionPlanner.plan(
            videoToFrames: VideoToFramesSpec(
                inputURL: sourceURL,
                outputFolderURL: nthFramesDir,
                filenamePrefix: "nth",
                imageFormat: .png,
                mode: .everyNthFrame,
                everyNthFrame: 6,
                sourceDuration: 1.0,
                sourceFPS: 24
            )
        )
        let nthJob = queue.enqueue(plan: nthPlan, workspaceTag: "Frames")
        await waitUntilFinished(nthJob)
        XCTAssertEqual(nthJob.status, .completed, nthJob.errorMessage ?? "")
        let nthProbed = try await ImageSequenceProber.probeFolder(nthFramesDir)
        XCTAssertGreaterThanOrEqual(nthProbed.totalImages, 1)
    }

    @MainActor
    private func waitUntilFinished(_ job: FFmpegJob, timeoutSeconds: Double = 30.0) async {
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while !job.status.isFinished && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }
}

import XCTest
import FFmpegCore
@testable import FFmpegGUI

@MainActor
final class AppViewModelTests: XCTestCase {
    func testConvertViewModelActionableFixesAndPreview() throws {
        let vm = ConvertViewModel()
        let media = MediaInfo(
            url: URL(fileURLWithPath: "/tmp/odd_clip.mp4"),
            formatName: "mp4",
            duration: 10.0,
            fileSize: 2048,
            videoStreams: [VideoStreamInfo(index: 0, codecName: "h264", width: 1921, height: 1081, frameRate: 30)],
            audioStreams: [AudioStreamInfo(index: 1, audioTrackIndex: 0, codecName: "aac")]
        )
        vm.sources = [media]
        vm.oddDimensionFix = .none

        let warnings = vm.warnings
        XCTAssertEqual(warnings.count, 1)

        let cropAction = try XCTUnwrap(warnings[0].actions.first(where: { $0.kind == .cropToEven }))
        vm.applyFix(cropAction)
        XCTAssertEqual(vm.oddDimensionFix, .crop1px)
        XCTAssertTrue(vm.warnings.isEmpty)

        let planResult = vm.previewPlan(
            capabilities: nil,
            preferredDirectory: nil,
            collisionPolicy: .overwrite
        )
        guard case .success(let plan) = planResult else {
            return XCTFail("Expected valid ExecutionPlan")
        }
        XCTAssertTrue(plan.combinedDisplayCommand.contains("crop=trunc(iw/2)*2:trunc(ih/2)*2"))
    }

    func testConvertTargetSizeDownscaleFixAndFilenameTemplate() throws {
        let vm = ConvertViewModel()
        let media = MediaInfo(
            url: URL(fileURLWithPath: "/tmp/long_clip.mp4"),
            formatName: "mp4",
            duration: 120.0,
            fileSize: 50_000_000,
            videoStreams: [VideoStreamInfo(index: 0, codecName: "h264", width: 1920, height: 1080, frameRate: 30)],
            audioStreams: [AudioStreamInfo(index: 1, audioTrackIndex: 0, codecName: "aac")]
        )
        vm.sources = [media]
        vm.qualityInputMode = .targetSize
        vm.targetSizePreset = .discord8MB
        vm.filenameTemplate = "{name}_{height}p"

        let calcWarning = try XCTUnwrap(vm.targetSizeCalculation?.warning)
        let fix = try XCTUnwrap(calcWarning.actions.first)
        vm.applyFix(fix)

        XCTAssertTrue(vm.resizeEnabled)
        XCTAssertEqual(vm.targetHeightText, "480")
        XCTAssertEqual(vm.batchFilenamePreview, "long_clip_480p.mp4")
    }

    func testImageSequenceViewModelAppliesFitPadFixAndExcludesFrames() throws {
        let vm = ImageSequenceViewModel()
        let entries = [
            ImageFileEntry(url: URL(fileURLWithPath: "/tmp/01.png"), width: 1280, height: 720, hasAlpha: false, fileSize: 100),
            ImageFileEntry(url: URL(fileURLWithPath: "/tmp/02.png"), width: 801, height: 600, hasAlpha: false, fileSize: 100),
            ImageFileEntry(url: URL(fileURLWithPath: "/tmp/03.png"), width: 1280, height: 720, hasAlpha: false, fileSize: 100)
        ]
        vm.imageAnalysis = ImageSequenceProber.buildAnalysis(from: entries)
        XCTAssertEqual(vm.imageSequenceWarnings.count, 1)

        let fitPad = try XCTUnwrap(vm.imageSequenceWarnings[0].actions.first)
        vm.applyFix(fitPad)
        XCTAssertTrue(vm.normalizeSize)
        XCTAssertEqual(vm.fitMode, .fitPad)
        XCTAssertEqual(vm.targetWidthText, "1280")
        XCTAssertEqual(vm.targetHeightText, "720")
        XCTAssertTrue(vm.imageSequenceWarnings.isEmpty)

        vm.excludeOddSizedFrames()
        XCTAssertEqual(vm.includedEntries.count, 2)
        XCTAssertTrue(vm.imageSequenceWarnings.isEmpty)
        vm.frameRate = 2
        XCTAssertEqual(vm.estimatedOutputDurationSeconds, 1.0, accuracy: 0.001)
    }

    func testConvertBatchEnqueueAvoidsDuplicateStemCollisions() throws {
        let vm = ConvertViewModel()
        let outDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ffmpeggui_batch_\(UUID().uuidString)", isDirectory: true)
        vm.batchOutputFolderURL = outDir
        vm.filenameTemplate = "{name}_converted"

        let clipA = MediaInfo(
            url: URL(fileURLWithPath: "/tmp/dirA/clip.mp4"),
            formatName: "mp4",
            duration: 5.0,
            fileSize: 1000,
            videoStreams: [VideoStreamInfo(index: 0, codecName: "h264", width: 1280, height: 720, frameRate: 30)],
            audioStreams: []
        )
        let clipB = MediaInfo(
            url: URL(fileURLWithPath: "/tmp/dirB/clip.mp4"),
            formatName: "mp4",
            duration: 5.0,
            fileSize: 1000,
            videoStreams: [VideoStreamInfo(index: 0, codecName: "h264", width: 1280, height: 720, frameRate: 30)],
            audioStreams: []
        )
        vm.sources = [clipA, clipB]

        let appState = AppState(
            settings: SettingsStore(defaults: UserDefaults(suiteName: "ffmpeggui.test.\(UUID().uuidString)")!),
            presetStore: PresetStore(storageURL: outDir.appendingPathComponent("presets.json")),
            historyStore: JobHistoryStore(storageURL: outDir.appendingPathComponent("history.json"))
        )
        appState.settings.collisionPolicy = .autoIncrement
        try vm.enqueueJobs(appState: appState)

        let outputs = Set(appState.jobQueue.jobs.compactMap(\.primaryOutputURL?.lastPathComponent))
        XCTAssertEqual(outputs, Set(["clip_converted.mp4", "clip_converted_1.mp4"]))
    }

    func testMergeViewModelAppliesNormalizationFix() {
        let vm = MergeViewModel()
        let clip1 = MediaInfo(
            url: URL(fileURLWithPath: "/tmp/c1.mp4"),
            formatName: "mp4",
            duration: 5.0,
            fileSize: 500,
            videoStreams: [VideoStreamInfo(index: 0, codecName: "h264", width: 1920, height: 1080, frameRate: 30)],
            audioStreams: []
        )
        let clip2 = MediaInfo(
            url: URL(fileURLWithPath: "/tmp/c2.mp4"),
            formatName: "mp4",
            duration: 5.0,
            fileSize: 500,
            videoStreams: [VideoStreamInfo(index: 0, codecName: "h264", width: 1280, height: 720, frameRate: 30)],
            audioStreams: []
        )
        vm.clips = [clip1, clip2]
        let summary = MergeAnalyzer.summarize(clips: [clip1, clip2])
        vm.analysis = summary
        XCTAssertFalse(summary.canStreamCopy)

        if let action = summary.warnings.first?.actions.first {
            vm.applyFix(action)
        }
        XCTAssertTrue(vm.normalize)
    }
}

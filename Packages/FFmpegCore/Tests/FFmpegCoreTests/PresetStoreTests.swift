import XCTest
@testable import FFmpegCore

final class PresetStoreTests: XCTestCase {
    @MainActor
    func testSaveReloadAndDeleteUserPresets() throws {
        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("ffmpeggui_presets_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempFile) }

        let store = PresetStore(storageURL: tempFile)
        XCTAssertFalse(store.presets(for: .convert).isEmpty)

        store.addUserPreset(
            name: "My Custom H.265",
            subtitle: "MP4 • CRF 20",
            payload: .convert(
                ConvertPresetSettings(
                    container: .mp4,
                    videoCodec: .hevc,
                    audioCodec: .aac,
                    useHardwareAcceleration: true,
                    quality: .crf(20)
                )
            )
        )

        let reloaded = PresetStore(storageURL: tempFile)
        XCTAssertEqual(reloaded.userPresets.count, 1)
        XCTAssertEqual(reloaded.userPresets[0].name, "My Custom H.265")

        reloaded.deleteUserPreset(id: reloaded.userPresets[0].id)
        let afterDelete = PresetStore(storageURL: tempFile)
        XCTAssertTrue(afterDelete.userPresets.isEmpty)
    }
}

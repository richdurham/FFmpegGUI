import Foundation
import Observation

/// Manages built-in presets and user-saved presets persisted as JSON.
@MainActor
@Observable
public final class PresetStore {
    public var userPresets: [SavedPreset] = []
    private let storageURL: URL

    public init(storageURL: URL? = nil) {
        if let storageURL {
            self.storageURL = storageURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.storageURL = appSupport
                .appendingPathComponent("FFmpegGUI", isDirectory: true)
                .appendingPathComponent("presets.json")
        }
        loadUserPresets()
    }

    public static let builtInPresets: [SavedPreset] = [
        SavedPreset(
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111101")!,
            name: "Web H.264 (Fast)",
            subtitle: "MP4 • H.264 • AAC 192k • FastStart",
            isBuiltIn: true,
            payload: .convert(
                ConvertPresetSettings(
                    container: .mp4,
                    videoCodec: .h264,
                    audioCodec: .aac,
                    useHardwareAcceleration: true,
                    quality: .crf(22),
                    audioBitrate: "192k",
                    fastStart: true
                )
            )
        ),
        SavedPreset(
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111102")!,
            name: "Apple Silicon HEVC",
            subtitle: "MP4 • H.265 VideoToolbox • Small & Crisp",
            isBuiltIn: true,
            payload: .convert(
                ConvertPresetSettings(
                    container: .mp4,
                    videoCodec: .hevc,
                    audioCodec: .aac,
                    useHardwareAcceleration: true,
                    quality: .crf(23),
                    audioBitrate: "192k",
                    fastStart: true
                )
            )
        ),
        SavedPreset(
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111103")!,
            name: "High-Quality Archive",
            subtitle: "MKV • x265 CRF 18 • FLAC Audio",
            isBuiltIn: true,
            payload: .convert(
                ConvertPresetSettings(
                    container: .mkv,
                    videoCodec: .hevc,
                    audioCodec: .flac,
                    useHardwareAcceleration: false,
                    quality: .crf(18),
                    softwarePreset: .slow,
                    audioBitrate: nil,
                    fastStart: false
                )
            )
        ),
        SavedPreset(
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111104")!,
            name: "ProRes 422 Editing",
            subtitle: "MOV • ProRes 422 • PCM Audio",
            isBuiltIn: true,
            payload: .convert(
                ConvertPresetSettings(
                    container: .mov,
                    videoCodec: .prores422,
                    audioCodec: .pcm16,
                    useHardwareAcceleration: true,
                    quality: .crf(16),
                    audioBitrate: nil,
                    fastStart: true
                )
            )
        ),
        SavedPreset(
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111105")!,
            name: "Fast Stream Remux",
            subtitle: "MP4 • Copy Video & Audio (Zero Re-encode)",
            isBuiltIn: true,
            payload: .convert(
                ConvertPresetSettings(
                    container: .mp4,
                    videoCodec: .copy,
                    audioCodec: .copy,
                    useHardwareAcceleration: false,
                    quality: .crf(22),
                    audioBitrate: nil,
                    oddDimensionFix: .none,
                    fastStart: true
                )
            )
        ),
        SavedPreset(
            id: UUID(uuidString: "22222222-2222-2222-2222-222222222201")!,
            name: "Podcast / Voice M4A",
            subtitle: "AAC 160k",
            isBuiltIn: true,
            payload: .audio(AudioPresetSettings(mode: .extract, audioCodec: .aac, audioBitrate: "160k"))
        ),
        SavedPreset(
            id: UUID(uuidString: "22222222-2222-2222-2222-222222222202")!,
            name: "Lossless FLAC",
            subtitle: "FLAC",
            isBuiltIn: true,
            payload: .audio(AudioPresetSettings(mode: .extract, audioCodec: .flac, audioBitrate: nil))
        ),
        SavedPreset(
            id: UUID(uuidString: "33333333-3333-3333-3333-333333333301")!,
            name: "24 fps Animation / Film",
            subtitle: "H.264 • 24 fps",
            isBuiltIn: true,
            payload: .imageToVideo(ImageToVideoPresetSettings(timingMode: .fixedFPS, frameRate: 24, videoCodec: .h264))
        ),
        SavedPreset(
            id: UUID(uuidString: "33333333-3333-3333-3333-333333333302")!,
            name: "60 fps Smooth Capture",
            subtitle: "HEVC • 60 fps",
            isBuiltIn: true,
            payload: .imageToVideo(ImageToVideoPresetSettings(timingMode: .fixedFPS, frameRate: 60, videoCodec: .hevc))
        ),
        SavedPreset(
            id: UUID(uuidString: "44444444-4444-4444-4444-444444444401")!,
            name: "Slack / Discord Friendly",
            subtitle: "GIF • 480px • 12 fps • 128 colors",
            isBuiltIn: true,
            payload: .animatedLoop(AnimatedLoopPresetSettings(format: .gif, fps: 12, width: 480, gifMaxColors: 128, gifDither: .bayer))
        ),
        SavedPreset(
            id: UUID(uuidString: "44444444-4444-4444-4444-444444444402")!,
            name: "Crisp Product Demo",
            subtitle: "GIF • 720px • 15 fps • 256 colors",
            isBuiltIn: true,
            payload: .animatedLoop(AnimatedLoopPresetSettings(format: .gif, fps: 15, width: 720, gifMaxColors: 256, gifDither: .sierra2_4a))
        )
    ]

    public func presets(for kind: PresetToolKind) -> [SavedPreset] {
        Self.builtInPresets.filter { $0.toolKind == kind } + userPresets.filter { $0.toolKind == kind }
    }

    public func addUserPreset(name: String, subtitle: String = "", payload: PresetPayload) {
        let preset = SavedPreset(name: name, subtitle: subtitle, isBuiltIn: false, payload: payload)
        userPresets.append(preset)
        saveUserPresets()
    }

    public func renameUserPreset(id: UUID, to newName: String) {
        guard let index = userPresets.firstIndex(where: { $0.id == id }) else { return }
        userPresets[index].name = newName
        saveUserPresets()
    }

    public func deleteUserPreset(id: UUID) {
        userPresets.removeAll { $0.id == id }
        saveUserPresets()
    }

    public func loadUserPresets() {
        guard FileManager.default.fileExists(atPath: storageURL.path) else {
            userPresets = []
            return
        }
        do {
            let data = try Data(contentsOf: storageURL)
            userPresets = try JSONDecoder().decode([SavedPreset].self, from: data)
        } catch {
            userPresets = []
        }
    }

    public func saveUserPresets() {
        do {
            let dir = storageURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(userPresets)
            try data.write(to: storageURL, options: .atomic)
        } catch {
            // Non-fatal persistence failure; keep in-memory state intact.
        }
    }
}

import Foundation
import Observation
import FFmpegCore

@MainActor
@Observable
final class SettingsStore {
    private enum Keys {
        static let customFFmpegPath = "settings.customFFmpegPath"
        static let customFFprobePath = "settings.customFFprobePath"
        static let maxConcurrentJobs = "settings.maxConcurrentJobs"
        static let defaultOutputFolderPath = "settings.defaultOutputFolderPath"
        static let useSameFolderAsInput = "settings.useSameFolderAsInput"
        static let collisionPolicy = "settings.collisionPolicy"
        static let notifyOnCompletion = "settings.notifyOnCompletion"
        static let defaultUseHardwareAccel = "settings.defaultUseHardwareAccel"
        static let preventSleepWhileEncoding = "settings.preventSleepWhileEncoding"
        static let showDockProgress = "settings.showDockProgress"
        static let persistJobHistory = "settings.persistJobHistory"
        static let batchFilenameTemplate = "settings.batchFilenameTemplate"
    }

    private let defaults: UserDefaults

    var customFFmpegPath: String {
        didSet { defaults.set(customFFmpegPath, forKey: Keys.customFFmpegPath) }
    }

    var customFFprobePath: String {
        didSet { defaults.set(customFFprobePath, forKey: Keys.customFFprobePath) }
    }

    var maxConcurrentJobs: Int {
        didSet {
            let clamped = min(max(maxConcurrentJobs, 1), 4)
            if maxConcurrentJobs != clamped {
                maxConcurrentJobs = clamped
            }
            defaults.set(maxConcurrentJobs, forKey: Keys.maxConcurrentJobs)
        }
    }

    var defaultOutputFolderPath: String {
        didSet { defaults.set(defaultOutputFolderPath, forKey: Keys.defaultOutputFolderPath) }
    }

    var useSameFolderAsInput: Bool {
        didSet { defaults.set(useSameFolderAsInput, forKey: Keys.useSameFolderAsInput) }
    }

    var collisionPolicy: FileCollisionPolicy {
        didSet { defaults.set(collisionPolicy.rawValue, forKey: Keys.collisionPolicy) }
    }

    var notifyOnCompletion: Bool {
        didSet { defaults.set(notifyOnCompletion, forKey: Keys.notifyOnCompletion) }
    }

    var defaultUseHardwareAccel: Bool {
        didSet { defaults.set(defaultUseHardwareAccel, forKey: Keys.defaultUseHardwareAccel) }
    }

    var preventSleepWhileEncoding: Bool {
        didSet { defaults.set(preventSleepWhileEncoding, forKey: Keys.preventSleepWhileEncoding) }
    }

    var showDockProgress: Bool {
        didSet { defaults.set(showDockProgress, forKey: Keys.showDockProgress) }
    }

    var persistJobHistory: Bool {
        didSet { defaults.set(persistJobHistory, forKey: Keys.persistJobHistory) }
    }

    var batchFilenameTemplate: String {
        didSet { defaults.set(batchFilenameTemplate, forKey: Keys.batchFilenameTemplate) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.customFFmpegPath = defaults.string(forKey: Keys.customFFmpegPath) ?? ""
        self.customFFprobePath = defaults.string(forKey: Keys.customFFprobePath) ?? ""
        let storedConcurrency = defaults.integer(forKey: Keys.maxConcurrentJobs)
        self.maxConcurrentJobs = storedConcurrency == 0 ? 2 : min(max(storedConcurrency, 1), 4)
        self.defaultOutputFolderPath = defaults.string(forKey: Keys.defaultOutputFolderPath) ?? ""
        self.useSameFolderAsInput = defaults.object(forKey: Keys.useSameFolderAsInput) as? Bool ?? true
        let rawPolicy = defaults.string(forKey: Keys.collisionPolicy) ?? FileCollisionPolicy.autoIncrement.rawValue
        self.collisionPolicy = FileCollisionPolicy(rawValue: rawPolicy) ?? .autoIncrement
        self.notifyOnCompletion = defaults.object(forKey: Keys.notifyOnCompletion) as? Bool ?? true
        self.defaultUseHardwareAccel = defaults.object(forKey: Keys.defaultUseHardwareAccel) as? Bool ?? true
        self.preventSleepWhileEncoding = defaults.object(forKey: Keys.preventSleepWhileEncoding) as? Bool ?? true
        self.showDockProgress = defaults.object(forKey: Keys.showDockProgress) as? Bool ?? true
        self.persistJobHistory = defaults.object(forKey: Keys.persistJobHistory) as? Bool ?? true
        self.batchFilenameTemplate = defaults.string(forKey: Keys.batchFilenameTemplate) ?? FilenameTemplateEngine.defaultConvertTemplate
    }

    var preferredOutputDirectory: URL? {
        guard !useSameFolderAsInput, !defaultOutputFolderPath.isEmpty else { return nil }
        return URL(fileURLWithPath: defaultOutputFolderPath, isDirectory: true)
    }
}

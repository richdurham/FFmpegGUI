import AppKit
import Foundation
import Observation
import UserNotifications
import FFmpegCore

struct SendToToolRequest: Equatable {
    let id = UUID()
    let workspace: Workspace
    let urls: [URL]
    let forceVideoToImages: Bool

    init(workspace: Workspace, urls: [URL], forceVideoToImages: Bool = false) {
        self.workspace = workspace
        self.urls = urls
        self.forceVideoToImages = forceVideoToImages
    }
}

struct LoadOriginSpecRequest: Equatable {
    let id = UUID()
    let spec: JobOriginSpec
}

@MainActor
@Observable
final class AppState {
    let settings: SettingsStore
    let jobQueue: JobQueue
    let presetStore: PresetStore

    var selectedWorkspace: Workspace = .convert
    var isInspectorPresented: Bool = true
    var environmentState: FFmpegEnvironmentState = .missing(searchedPaths: FFmpegLocator.defaultFFmpegPaths)

    var pendingSendToTool: SendToToolRequest?
    var pendingLoadOriginSpec: LoadOriginSpecRequest?

    @ObservationIgnored
    private var environmentProbeTask: Task<Void, Never>?

    init(
        settings: SettingsStore = SettingsStore(),
        presetStore: PresetStore = PresetStore(),
        historyStore: JobHistoryStore = JobHistoryStore()
    ) {
        self.settings = settings
        self.presetStore = presetStore
        self.jobQueue = JobQueue(
            ffmpegURL: nil,
            maxConcurrentJobs: settings.maxConcurrentJobs,
            historyStore: historyStore,
            persistHistory: settings.persistJobHistory
        )
        self.jobQueue.onJobCompleted = { [weak self] job in
            self?.handleJobCompletion(job)
        }
        self.jobQueue.restoreHistory()
        environmentProbeTask = Task {
            await refreshEnvironment()
        }
    }

    var binaryInfo: FFmpegBinaryInfo? { environmentState.binaryInfo }
    var capabilities: EncoderCapabilities? { binaryInfo?.capabilities }
    var ffmpegURL: URL? { binaryInfo?.ffmpegURL }
    var ffprobeURL: URL? { binaryInfo?.ffprobeURL }

    func ensureEnvironmentReady() async {
        if environmentState.isReady { return }
        if let task = environmentProbeTask {
            await task.value
        }
        if !environmentState.isReady {
            await refreshEnvironment()
        }
    }

    func refreshEnvironment() async {
        let state = await FFmpegLocator.probeEnvironment(
            customFFmpegPath: settings.customFFmpegPath.isEmpty ? nil : settings.customFFmpegPath,
            customFFprobePath: settings.customFFprobePath.isEmpty ? nil : settings.customFFprobePath
        )
        environmentState = state
        jobQueue.ffmpegURL = state.binaryInfo?.ffmpegURL
        syncQueueSettings()
    }

    func syncQueueSettings() {
        jobQueue.maxConcurrentJobs = settings.maxConcurrentJobs
        jobQueue.persistHistory = settings.persistJobHistory
    }

    func enqueue(plan: ExecutionPlan, workspace: Workspace, originSpec: JobOriginSpec? = nil) {
        jobQueue.enqueue(plan: plan, workspaceTag: workspace.title, originSpec: originSpec)
        isInspectorPresented = true
    }

    func sendFiles(_ urls: [URL], to workspace: Workspace, forceVideoToImages: Bool = false) {
        guard !urls.isEmpty else { return }
        selectedWorkspace = workspace
        pendingSendToTool = SendToToolRequest(
            workspace: workspace,
            urls: urls,
            forceVideoToImages: forceVideoToImages
        )
    }

    func loadSettingsFromJob(_ job: FFmpegJob) {
        guard let spec = job.originSpec else { return }
        switch spec {
        case .convert: selectedWorkspace = .convert
        case .cutTrim: selectedWorkspace = .cutTrim
        case .merge: selectedWorkspace = .merge
        case .audio: selectedWorkspace = .audio
        case .imageToVideo, .videoToFrames: selectedWorkspace = .imageSequence
        case .animatedLoop: selectedWorkspace = .gifMaker
        }
        pendingLoadOriginSpec = LoadOriginSpecRequest(spec: spec)
    }

    /// Smart routing for Dock icon drops and Finder "Open With -> FFmpegGUI".
    func handleExternalOpenURLs(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        let fm = FileManager.default
        let imageExts = ImageSequenceProber.supportedExtensions

        let allDirectories = urls.allSatisfy { url in
            var isDir: ObjCBool = false
            return fm.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
        }
        let allImages = urls.allSatisfy { imageExts.contains($0.pathExtension.lowercased()) }

        if allDirectories || allImages {
            sendFiles(urls, to: .imageSequence)
            return
        }

        if urls.count > 1 {
            let target: Workspace = selectedWorkspace == .merge ? .merge : .convert
            sendFiles(urls, to: target)
            return
        }

        let target: Workspace = selectedWorkspace == .imageSequence ? .convert : selectedWorkspace
        sendFiles(urls, to: target)
    }

    private func handleJobCompletion(_ job: FFmpegJob) {
        if !NSApp.isActive {
            NSApp.requestUserAttention(.informationalRequest)
        }
        guard settings.notifyOnCompletion else { return }
        let content = UNMutableNotificationContent()
        if job.status == .completed {
            content.title = "FFmpegGUI: Finished"
            if let savings = job.sizeComparisonText {
                content.body = "\(job.title) (\(savings))"
            } else {
                content.body = job.title
            }
        } else if job.status == .failed {
            content.title = "FFmpegGUI: Failed"
            content.body = job.errorMessage ?? job.title
        } else {
            return
        }
        let request = UNNotificationRequest(identifier: job.id.uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}

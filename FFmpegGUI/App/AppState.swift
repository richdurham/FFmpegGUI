import Foundation
import Observation
import UserNotifications
import FFmpegCore

@MainActor
@Observable
final class AppState {
    let settings: SettingsStore
    let jobQueue: JobQueue
    let presetStore: PresetStore

    var selectedWorkspace: Workspace = .convert
    var isInspectorPresented: Bool = true
    var environmentState: FFmpegEnvironmentState = .missing(searchedPaths: FFmpegLocator.defaultFFmpegPaths)

    init(
        settings: SettingsStore = SettingsStore(),
        presetStore: PresetStore = PresetStore()
    ) {
        self.settings = settings
        self.presetStore = presetStore
        self.jobQueue = JobQueue(ffmpegURL: nil, maxConcurrentJobs: settings.maxConcurrentJobs)
        self.jobQueue.onJobCompleted = { [weak self] job in
            self?.handleJobCompletion(job)
        }
        Task {
            await refreshEnvironment()
        }
    }

    var binaryInfo: FFmpegBinaryInfo? { environmentState.binaryInfo }
    var capabilities: EncoderCapabilities? { binaryInfo?.capabilities }
    var ffmpegURL: URL? { binaryInfo?.ffmpegURL }
    var ffprobeURL: URL? { binaryInfo?.ffprobeURL }

    func refreshEnvironment() async {
        let state = await FFmpegLocator.probeEnvironment(
            customFFmpegPath: settings.customFFmpegPath.isEmpty ? nil : settings.customFFmpegPath,
            customFFprobePath: settings.customFFprobePath.isEmpty ? nil : settings.customFFprobePath
        )
        environmentState = state
        jobQueue.ffmpegURL = state.binaryInfo?.ffmpegURL
        jobQueue.maxConcurrentJobs = settings.maxConcurrentJobs
    }

    func syncQueueSettings() {
        jobQueue.maxConcurrentJobs = settings.maxConcurrentJobs
    }

    func enqueue(plan: ExecutionPlan, workspace: Workspace) {
        jobQueue.enqueue(plan: plan, workspaceTag: workspace.title)
        isInspectorPresented = true
    }

    private func handleJobCompletion(_ job: FFmpegJob) {
        guard settings.notifyOnCompletion else { return }
        let content = UNMutableNotificationContent()
        if job.status == .completed {
            content.title = "FFmpegGUI: Finished"
            content.body = job.title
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

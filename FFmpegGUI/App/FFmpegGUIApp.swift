import AppKit
import SwiftUI
import UserNotifications
import FFmpegCore

@MainActor
final class AppLifecycleDelegate: NSObject, NSApplicationDelegate {
    weak var appState: AppState?

    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let appState, appState.jobQueue.hasRunningJobs else {
            return .terminateNow
        }

        let alert = NSAlert()
        alert.messageText = "FFmpeg jobs are still running"
        alert.informativeText = "Quitting now will stop active encodes and clean up temporary files."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Stop Jobs & Quit")
        alert.addButton(withTitle: "Cancel")

        if alert.runModal() == .alertFirstButtonReturn {
            appState.jobQueue.terminateAllActiveProcesses()
            return .terminateNow
        }
        return .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        appState?.jobQueue.terminateAllActiveProcesses()
    }
}

@main
struct FFmpegGUIApp: App {
    @NSApplicationDelegateAdaptor(AppLifecycleDelegate.self) private var appDelegate
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            MainStudioView(appState: appState)
                .onAppear {
                    appDelegate.appState = appState
                }
        }
        .defaultSize(width: 1180, height: 780)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }

        Settings {
            SettingsView(appState: appState)
        }
    }
}

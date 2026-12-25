import AppKit
import SwiftUI
import UserNotifications
import FFmpegCore

@MainActor
final class AppLifecycleDelegate: NSObject, NSApplicationDelegate {
    weak var appState: AppState? {
        didSet {
            flushPendingOpenURLs()
        }
    }
    private var pendingOpenURLs: [URL] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard !urls.isEmpty else { return }
        if let appState {
            appState.handleExternalOpenURLs(urls)
            application.activate(ignoringOtherApps: true)
        } else {
            pendingOpenURLs.append(contentsOf: urls)
        }
    }

    private func flushPendingOpenURLs() {
        guard let appState, !pendingOpenURLs.isEmpty else { return }
        let urls = pendingOpenURLs
        pendingOpenURLs.removeAll()
        Task { @MainActor in
            appState.handleExternalOpenURLs(urls)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let appState else { return .terminateNow }
        let hasJobs = appState.jobQueue.hasPendingOrRunningJobs
        let isUpgrading = appState.isUpgradingHomebrew
        guard hasJobs || isUpgrading else {
            return .terminateNow
        }

        let alert = NSAlert()
        if hasJobs && isUpgrading {
            alert.messageText = "Encoding jobs and Homebrew update are running"
            alert.informativeText = "Quitting now will stop active encodes and cancel the Homebrew update."
            alert.addButton(withTitle: "Stop All & Quit")
        } else if isUpgrading {
            alert.messageText = "Homebrew update is in progress"
            alert.informativeText = "Quitting now will cancel the FFmpeg update."
            alert.addButton(withTitle: "Cancel Update & Quit")
        } else {
            alert.messageText = "FFmpeg jobs are still running"
            alert.informativeText = "Quitting now will stop active encodes and clean up temporary files."
            alert.addButton(withTitle: "Stop Jobs & Quit")
        }
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Cancel")

        if alert.runModal() == .alertFirstButtonReturn {
            appState.jobQueue.terminateAllActiveProcesses()
            appState.terminateHomebrewProcesses()
            return .terminateNow
        }
        return .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        appState?.jobQueue.terminateAllActiveProcesses()
        appState?.terminateHomebrewProcesses()
        NSApp.dockTile.contentView = nil
        NSApp.dockTile.display()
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
        .defaultSize(width: 1080, height: 760)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            CommandGroup(replacing: .newItem) {}

            CommandMenu("Tools") {
                ForEach(Workspace.allCases) { workspace in
                    Button {
                        appState.selectedWorkspace = workspace
                    } label: {
                        Label(workspace.title, systemImage: workspace.systemImage)
                    }
                    .keyboardShortcut(workspace.shortcutDigit, modifiers: .command)
                }

                Divider()

                Button("Next Tool") {
                    appState.selectNextWorkspace()
                }
                .keyboardShortcut("]", modifiers: .command)

                Button("Previous Tool") {
                    appState.selectPreviousWorkspace()
                }
                .keyboardShortcut("[", modifiers: .command)

                Divider()

                Button(appState.isInspectorPresented ? "Hide Job Queue" : "Show Job Queue") {
                    appState.isInspectorPresented.toggle()
                }
                .keyboardShortcut("j", modifiers: [.command, .shift])

                Button(appState.showCommandPreview ? "Hide FFmpeg Command" : "Show FFmpeg Command") {
                    appState.showCommandPreview.toggle()
                }
                .keyboardShortcut("k", modifiers: .command)
            }
        }

        Settings {
            SettingsView(appState: appState)
        }
    }
}

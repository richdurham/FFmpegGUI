import SwiftUI
import FFmpegCore

struct SettingsView: View {
    @Bindable var appState: AppState

    var body: some View {
        TabView {
            binariesTab
                .tabItem {
                    Label("FFmpeg", systemImage: "terminal")
                }

            queueOutputTab
                .tabItem {
                    Label("Queue & Output", systemImage: "slider.horizontal.3")
                }

            presetsTab
                .tabItem {
                    Label("Presets", systemImage: "star")
                }
        }
        .frame(width: 580, height: 470)
        .padding()
    }

    private var binariesTab: some View {
        Form {
            Section("Detected Environment") {
                switch appState.environmentState {
                case .ready(let info):
                    LabeledContent("Status", value: info.shortVersion)
                    LabeledContent("FFmpeg Path", value: info.ffmpegURL.path)
                    LabeledContent("FFprobe Path", value: info.ffprobeURL.path)
                    LabeledContent("Hardware Accel", value: info.capabilities.hardwareSummary)
                    LabeledContent("WebP Encoder", value: info.capabilities.hasLibWebPAnim ? "Available" : "Not built in")
                case .missing(let searched):
                    Text("FFmpeg was not found. Install via Homebrew (`brew install ffmpeg`) or specify custom paths below.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Text("Searched: \(searched.joined(separator: ", "))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Custom Binary Overrides (Optional)") {
                HStack {
                    TextField("Auto-detect ffmpeg", text: Binding(
                        get: { appState.settings.customFFmpegPath },
                        set: { appState.settings.customFFmpegPath = $0 }
                    ))
                    Button("Choose…") {
                        if let url = FilePanelHelper.pickFiles(title: "Locate ffmpeg binary").first {
                            appState.settings.customFFmpegPath = url.path
                            Task { await appState.refreshEnvironment() }
                        }
                    }
                }
                HStack {
                    TextField("Auto-detect ffprobe", text: Binding(
                        get: { appState.settings.customFFprobePath },
                        set: { appState.settings.customFFprobePath = $0 }
                    ))
                    Button("Choose…") {
                        if let url = FilePanelHelper.pickFiles(title: "Locate ffprobe binary").first {
                            appState.settings.customFFprobePath = url.path
                            Task { await appState.refreshEnvironment() }
                        }
                    }
                }
                Button("Re-scan Binaries") {
                    Task { await appState.refreshEnvironment() }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var queueOutputTab: some View {
        Form {
            Section("Concurrency & System") {
                Stepper(
                    "Max Parallel Jobs: \(appState.settings.maxConcurrentJobs)",
                    value: Binding(
                        get: { appState.settings.maxConcurrentJobs },
                        set: {
                            appState.settings.maxConcurrentJobs = $0
                            appState.syncQueueSettings()
                        }
                    ),
                    in: 1...4
                )

                Toggle("Prevent Mac sleep while encoding", isOn: Binding(
                    get: { appState.settings.preventSleepWhileEncoding },
                    set: { appState.settings.preventSleepWhileEncoding = $0 }
                ))

                Toggle("Show progress bar on Dock icon", isOn: Binding(
                    get: { appState.settings.showDockProgress },
                    set: { appState.settings.showDockProgress = $0 }
                ))

                Toggle("Notify on job completion", isOn: Binding(
                    get: { appState.settings.notifyOnCompletion },
                    set: { appState.settings.notifyOnCompletion = $0 }
                ))
            }

            Section("Job History") {
                Toggle("Remember job history across restarts", isOn: Binding(
                    get: { appState.settings.persistJobHistory },
                    set: {
                        appState.settings.persistJobHistory = $0
                        appState.syncQueueSettings()
                    }
                ))

                Button("Clear Saved History", role: .destructive) {
                    appState.jobQueue.clearSavedHistory()
                }
                .controlSize(.small)
            }

            Section("Output Destination & Naming") {
                Toggle("Save output next to source file", isOn: Binding(
                    get: { appState.settings.useSameFolderAsInput },
                    set: { appState.settings.useSameFolderAsInput = $0 }
                ))

                if !appState.settings.useSameFolderAsInput {
                    HStack {
                        Text(appState.settings.defaultOutputFolderPath.isEmpty ? "No folder chosen" : appState.settings.defaultOutputFolderPath)
                            .font(.caption)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button("Choose Folder…") {
                            if let folder = FilePanelHelper.pickFolder(title: "Default Output Folder") {
                                appState.settings.defaultOutputFolderPath = folder.path
                            }
                        }
                    }
                }

                Picker("If Output Exists", selection: Binding(
                    get: { appState.settings.collisionPolicy },
                    set: { appState.settings.collisionPolicy = $0 }
                )) {
                    ForEach(FileCollisionPolicy.allCases) { policy in
                        Text(policy.displayName).tag(policy)
                    }
                }

                TextField("Default Filename Template", text: Binding(
                    get: { appState.settings.batchFilenameTemplate },
                    set: { appState.settings.batchFilenameTemplate = $0 }
                ))
                .font(.system(.body, design: .monospaced))
                Text("Tokens: \(FilenameTemplateEngine.availableTokens.joined(separator: "  "))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var presetsTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            if appState.presetStore.userPresets.isEmpty {
                ContentUnavailableView(
                    "No Custom Presets",
                    systemImage: "star",
                    description: Text("Use \"Save Preset…\" in any tool to store reusable configurations.")
                )
            } else {
                List {
                    ForEach(appState.presetStore.userPresets) { preset in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(preset.name).font(.headline)
                                Text("\(preset.toolKind.displayName) • \(preset.subtitle)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                appState.presetStore.deleteUserPreset(id: preset.id)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
            }
        }
    }
}

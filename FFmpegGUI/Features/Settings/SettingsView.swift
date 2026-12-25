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
        .frame(width: 580, height: 540)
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

            homebrewUpdatesSection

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
        .task {
            if appState.homebrewStatus == nil && !appState.isCheckingHomebrew {
                await appState.checkHomebrewUpdates(refreshIndex: false)
            }
        }
    }

    private var homebrewUpdatesSection: some View {
        Section("Homebrew Updates") {
            homebrewStatusRow

            HStack(spacing: 10) {
                Button("Check for Updates") {
                    Task { await appState.checkHomebrewUpdates(refreshIndex: true) }
                }
                .disabled(appState.isCheckingHomebrew || appState.isUpgradingHomebrew)

                switch appState.homebrewStatus {
                case .updateAvailable:
                    Button("Upgrade via Homebrew") {
                        Task { await appState.runHomebrewUpgradeOrInstall() }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(
                        appState.isUpgradingHomebrew ||
                        appState.isCheckingHomebrew ||
                        appState.jobQueue.hasPendingOrRunningJobs
                    )
                case .formulaNotInstalled:
                    Button("Install via Homebrew") {
                        Task { await appState.runHomebrewUpgradeOrInstall() }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(
                        appState.isUpgradingHomebrew ||
                        appState.isCheckingHomebrew ||
                        appState.jobQueue.hasPendingOrRunningJobs
                    )
                default:
                    EmptyView()
                }

                if appState.isUpgradingHomebrew {
                    ProgressView()
                        .controlSize(.small)
                    Button("Cancel", role: .destructive) {
                        appState.cancelHomebrewUpgrade()
                    }
                }

                Spacer()

                if !appState.homebrewLogLines.isEmpty && !appState.isUpgradingHomebrew {
                    Button("Clear Log") {
                        appState.clearHomebrewLog()
                    }
                    .controlSize(.small)
                }
            }

            if appState.jobQueue.hasPendingOrRunningJobs {
                Text("Finish or cancel active encoding jobs before updating FFmpeg.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if !appState.settings.customFFmpegPath.isEmpty {
                Text("Custom FFmpeg override is active below; Homebrew updates Homebrew's binary.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let statusMessage = appState.homebrewStatusMessage {
                Text(statusMessage)
                    .font(.caption)
                    .foregroundStyle(.green)
            }

            if let errorMessage = appState.homebrewErrorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            if !appState.homebrewLogLines.isEmpty {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(appState.homebrewLogLines.enumerated()), id: \.offset) { index, line in
                                Text(line)
                                    .font(.system(.caption2, design: .monospaced))
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .id(index)
                            }
                        }
                        .padding(6)
                    }
                    .frame(height: 130)
                    .background(StudioTheme.codeSurface)
                    .clipShape(RoundedRectangle(cornerRadius: StudioTheme.Radius.chip, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: StudioTheme.Radius.chip, style: .continuous)
                            .stroke(StudioTheme.hairlineBorder, lineWidth: 1)
                    )
                    .onChange(of: appState.homebrewLogLines.count) { _, newCount in
                        if newCount > 0 {
                            withAnimation(.easeOut(duration: 0.12)) {
                                proxy.scrollTo(newCount - 1, anchor: .bottom)
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var homebrewStatusRow: some View {
        if appState.isCheckingHomebrew {
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("Checking Homebrew…")
                    .foregroundStyle(.secondary)
            }
        } else {
            switch appState.homebrewStatus {
            case .none:
                Text("Not checked yet")
                    .foregroundStyle(.secondary)
            case .notInstalled:
                VStack(alignment: .leading, spacing: 2) {
                    Label("Homebrew not found", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                    Text("Install Homebrew from brew.sh to update FFmpeg from Settings.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            case .formulaNotInstalled(_, let latest):
                Label("FFmpeg is not installed via Homebrew (latest: \(latest))", systemImage: "arrow.down.circle")
                    .foregroundStyle(.secondary)
            case .upToDate(_, let installed, _):
                Label("Up to date (Homebrew \(installed))", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            case .updateAvailable(_, let installed, let latest):
                Label("Update available: \(installed) → \(latest)", systemImage: "arrow.up.circle.fill")
                    .foregroundStyle(.blue)
            }
        }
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

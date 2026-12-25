import AppKit
import SwiftUI
import FFmpegCore

struct MainStudioView: View {
    @Bindable var appState: AppState
    @Environment(\.openSettings) private var openSettings

    @State private var convertVM = ConvertViewModel()
    @State private var cutTrimVM = CutTrimViewModel()
    @State private var mergeVM = MergeViewModel()
    @State private var audioVM = AudioViewModel()
    @State private var imageSequenceVM = ImageSequenceViewModel()
    @State private var gifMakerVM = GifMakerViewModel()

    @State private var dockProgress = DockProgressRenderer()
    @State private var sleepPrevention = SleepPreventionManager()

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            detailContent
        }
        .inspector(isPresented: $appState.isInspectorPresented) {
            JobQueueInspectorView(appState: appState, jobQueue: appState.jobQueue)
                .inspectorColumnWidth(min: 290, ideal: 340, max: 450)
        }
        .frame(minWidth: 960, minHeight: 640)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if !appState.jobQueue.activeJobs.isEmpty {
                    HStack(spacing: 6) {
                        ProgressView(value: appState.jobQueue.aggregateProgress)
                            .progressViewStyle(.circular)
                            .controlSize(.small)
                        Text("\(appState.jobQueue.activeJobs.count) active")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 6)
                }

                Button {
                    appState.isInspectorPresented.toggle()
                } label: {
                    Label("Job Queue", systemImage: "sidebar.right")
                }
                .help("Toggle Job Queue Inspector")
            }
        }
        .onAppear {
            convertVM.filenameTemplate = appState.settings.batchFilenameTemplate
            syncSystemIntegrations()
        }
        .onChange(of: appState.jobQueue.hasPendingOrRunningJobs) { _, _ in
            syncSystemIntegrations()
        }
        .onChange(of: appState.jobQueue.aggregateProgress) { _, _ in
            syncSystemIntegrations()
        }
        .onChange(of: appState.settings.showDockProgress) { _, _ in
            syncSystemIntegrations()
        }
        .onChange(of: appState.settings.preventSleepWhileEncoding) { _, _ in
            syncSystemIntegrations()
        }
        .onChange(of: appState.settings.batchFilenameTemplate) { _, newValue in
            convertVM.filenameTemplate = newValue
        }
        .onChange(of: appState.pendingSendToTool) { _, request in
            guard let request else { return }
            appState.pendingSendToTool = nil
            Task {
                await routeSendToTool(request)
            }
        }
        .onChange(of: appState.pendingLoadOriginSpec) { _, request in
            guard let request else { return }
            appState.pendingLoadOriginSpec = nil
            Task {
                await routeLoadOriginSpec(request.spec)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            cutTrimVM.cleanupPlayerAndProxy()
        }
    }

    private func syncSystemIntegrations() {
        let active = appState.jobQueue.hasPendingOrRunningJobs
        dockProgress.update(
            isActive: appState.jobQueue.hasRunningJobs,
            progress: appState.jobQueue.aggregateProgress,
            enabled: appState.settings.showDockProgress
        )
        sleepPrevention.update(
            shouldPreventSleep: active && appState.settings.preventSleepWhileEncoding
        )
    }

    private func routeSendToTool(_ request: SendToToolRequest) async {
        await appState.ensureEnvironmentReady()
        switch request.workspace {
        case .convert:
            await convertVM.loadURLs(request.urls, ffprobeURL: appState.ffprobeURL)
        case .cutTrim:
            if let first = request.urls.first {
                await cutTrimVM.loadFile(first, ffprobeURL: appState.ffprobeURL, ffmpegURL: appState.ffmpegURL)
            }
        case .merge:
            await mergeVM.addURLs(request.urls, ffprobeURL: appState.ffprobeURL)
        case .audio:
            await audioVM.loadURLs(request.urls, ffprobeURL: appState.ffprobeURL)
        case .imageSequence:
            if request.forceVideoToImages, let first = request.urls.first {
                await imageSequenceVM.loadSourceVideo(first, ffprobeURL: appState.ffprobeURL)
            } else {
                await imageSequenceVM.loadImageInputs(request.urls)
            }
        case .gifMaker:
            if let first = request.urls.first {
                await gifMakerVM.loadFile(first, ffprobeURL: appState.ffprobeURL)
            }
        }
    }

    private func routeLoadOriginSpec(_ spec: JobOriginSpec) async {
        await appState.ensureEnvironmentReady()
        switch spec {
        case .convert(let convertSpec):
            await convertVM.restore(from: convertSpec, ffprobeURL: appState.ffprobeURL)
        case .cutTrim(let cutSpec):
            await cutTrimVM.restore(from: cutSpec, ffprobeURL: appState.ffprobeURL, ffmpegURL: appState.ffmpegURL)
        case .merge(let mergeSpec):
            mergeVM.restore(from: mergeSpec)
        case .audio(let audioSpec):
            await audioVM.restore(from: audioSpec, ffprobeURL: appState.ffprobeURL)
        case .imageToVideo(let imgSpec):
            imageSequenceVM.restore(from: imgSpec)
        case .videoToFrames(let framesSpec):
            await imageSequenceVM.restore(from: framesSpec, ffprobeURL: appState.ffprobeURL)
        case .animatedLoop(let gifSpec):
            await gifMakerVM.restore(from: gifSpec, ffprobeURL: appState.ffprobeURL)
        }
    }

    private var sidebar: some View {
        List(selection: $appState.selectedWorkspace) {
            Section("Media") {
                ForEach(Workspace.mediaWorkspaces) { workspace in
                    Label(workspace.title, systemImage: workspace.systemImage)
                        .tag(workspace)
                }
            }

            Section("Frames & Loops") {
                ForEach(Workspace.frameWorkspaces) { workspace in
                    Label(workspace.title, systemImage: workspace.systemImage)
                        .tag(workspace)
                }
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 205, ideal: 230, max: 270)
        .safeAreaInset(edge: .bottom) {
            ffmpegStatusFooter
        }
    }

    private var ffmpegStatusFooter: some View {
        Button {
            openSettings()
        } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(appState.environmentState.isReady ? Color.green : Color.orange)
                    .frame(width: 8, height: 8)

                VStack(alignment: .leading, spacing: 2) {
                    if let info = appState.binaryInfo {
                        Text(info.shortVersion)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.primary)
                        Text(info.capabilities.hardwareSummary)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else {
                        Text("FFmpeg Not Found")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.orange)
                        Text("Click to configure in Settings")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: "gearshape")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(10)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
            .padding(10)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var detailContent: some View {
        switch appState.selectedWorkspace {
        case .convert:
            ConvertWorkspaceView(appState: appState, viewModel: convertVM)
        case .cutTrim:
            CutTrimWorkspaceView(appState: appState, viewModel: cutTrimVM)
        case .merge:
            MergeWorkspaceView(appState: appState, viewModel: mergeVM)
        case .audio:
            AudioWorkspaceView(appState: appState, viewModel: audioVM)
        case .imageSequence:
            ImageSequenceWorkspaceView(appState: appState, viewModel: imageSequenceVM)
        case .gifMaker:
            GifMakerWorkspaceView(appState: appState, viewModel: gifMakerVM)
        }
    }
}

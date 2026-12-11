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

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            detailContent
        }
        .inspector(isPresented: $appState.isInspectorPresented) {
            JobQueueInspectorView(jobQueue: appState.jobQueue)
                .inspectorColumnWidth(min: 280, ideal: 330, max: 440)
        }
        .frame(minWidth: 960, minHeight: 640)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if appState.jobQueue.hasRunningJobs {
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

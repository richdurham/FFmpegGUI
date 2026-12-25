import AppKit
import SwiftUI
import FFmpegCore

struct MainStudioView: View {
    @Bindable var appState: AppState
    @Environment(\.openSettings) private var openSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var convertVM = ConvertViewModel()
    @State private var cutTrimVM = CutTrimViewModel()
    @State private var mergeVM = MergeViewModel()
    @State private var audioVM = AudioViewModel()
    @State private var imageSequenceVM = ImageSequenceViewModel()
    @State private var gifMakerVM = GifMakerViewModel()

    @State private var dockProgress = DockProgressRenderer()
    @State private var sleepPrevention = SleepPreventionManager()

    var body: some View {
        VStack(spacing: 0) {
            StudioTabBar(
                selectedWorkspace: $appState.selectedWorkspace,
                fileCounts: workspaceFileCounts
            )

            detailContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(reduceMotion ? .identity : .opacity)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .inspector(isPresented: $appState.isInspectorPresented) {
            JobQueueInspectorView(appState: appState, jobQueue: appState.jobQueue)
                .inspectorColumnWidth(min: 300, ideal: 340, max: 440)
        }
        .frame(minWidth: 880, minHeight: 620)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                HStack(spacing: 7) {
                    Image(systemName: "slider.horizontal.below.square.filled.and.square")
                        .font(.subheadline.weight(.semibold))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(Color.accentColor)
                    Text("FFmpegGUI")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                }
                .padding(.leading, 4)
                .accessibilityElement(children: .combine)
            }

            ToolbarItemGroup(placement: .primaryAction) {
                ffmpegStatusPill

                if !appState.jobQueue.activeJobs.isEmpty {
                    Button {
                        appState.isInspectorPresented = true
                    } label: {
                        HStack(spacing: 6) {
                            ProgressView(value: appState.jobQueue.aggregateProgress)
                                .progressViewStyle(.circular)
                                .controlSize(.small)
                            Text("\(appState.jobQueue.activeJobs.count) active")
                                .font(.caption.monospacedDigit().weight(.medium))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(StudioTheme.infoSurface, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("Show active jobs in queue")
                }

                Button {
                    withAnimation(StudioTheme.smoothAnimation(reduceMotion: reduceMotion)) {
                        appState.isInspectorPresented.toggle()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "sidebar.right")
                        if !appState.jobQueue.jobs.isEmpty {
                            Text("\(appState.jobQueue.jobs.count)")
                                .font(.caption2.monospacedDigit().weight(.semibold))
                        }
                    }
                }
                .help("Toggle Job Queue (⌘⇧J)")
                .accessibilityLabel(
                    appState.jobQueue.jobs.isEmpty
                        ? "Toggle Job Queue"
                        : "Toggle Job Queue, \(appState.jobQueue.jobs.count) jobs"
                )
            }
        }
        .onKeyPress(keys: [.tab]) { press in
            guard press.modifiers.contains(.control) else { return .ignored }
            withAnimation(StudioTheme.smoothAnimation(reduceMotion: reduceMotion)) {
                if press.modifiers.contains(.shift) {
                    appState.selectPreviousWorkspace()
                } else {
                    appState.selectNextWorkspace()
                }
            }
            return .handled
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

    private var workspaceFileCounts: [Workspace: Int] {
        var counts: [Workspace: Int] = [:]
        if !convertVM.sources.isEmpty { counts[.convert] = convertVM.sources.count }
        if cutTrimVM.mediaInfo != nil { counts[.cutTrim] = 1 }
        if !mergeVM.clips.isEmpty { counts[.merge] = mergeVM.clips.count }
        if !audioVM.sources.isEmpty { counts[.audio] = audioVM.sources.count }
        let imageSeqCount = imageSequenceVM.direction == .imagesToVideo
            ? imageSequenceVM.includedEntries.count
            : (imageSequenceVM.sourceVideo != nil ? 1 : 0)
        if imageSeqCount > 0 { counts[.imageSequence] = imageSeqCount }
        if gifMakerVM.source != nil { counts[.gifMaker] = 1 }
        return counts
    }

    private var hasHomebrewUpdate: Bool {
        if case .updateAvailable = appState.homebrewStatus { return true }
        return false
    }

    private var ffmpegStatusPill: some View {
        Button {
            openSettings()
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(appState.environmentState.isReady ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)

                if let info = appState.binaryInfo {
                    Text(info.shortVersion)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.primary)
                } else {
                    Text("Install FFmpeg")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.orange)
                }

                if hasHomebrewUpdate {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 6, height: 6)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(StudioTheme.subtleSurface, in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(StudioTheme.hairlineBorder, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .help(
            appState.binaryInfo.map {
                "\($0.shortVersion) · \($0.capabilities.hardwareSummary)\(hasHomebrewUpdate ? " · Update available" : "") — Click to open Settings"
            } ?? "FFmpeg not found — Click to configure or install in Settings"
        )
        .accessibilityLabel(
            appState.binaryInfo.map {
                "\($0.shortVersion) ready\(hasHomebrewUpdate ? ", update available" : "")"
            } ?? "FFmpeg not found"
        )
        .accessibilityHint("Opens Settings to configure or update FFmpeg")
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

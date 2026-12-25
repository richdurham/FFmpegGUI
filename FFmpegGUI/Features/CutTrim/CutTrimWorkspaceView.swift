import AVKit
import SwiftUI
import UniformTypeIdentifiers
import FFmpegCore

struct CutTrimWorkspaceView: View {
    @Bindable var appState: AppState
    @Bindable var viewModel: CutTrimViewModel

    @State private var errorAlert: String?
    @State private var trimStartText = "00:00:00.000"
    @State private var trimEndText = "00:00:00.000"

    var body: some View {
        VStack(spacing: 0) {
            StudioWorkspaceCanvas {
                sourceSection

                if viewModel.isGeneratingProxy {
                    proxySection
                }

                if let player = viewModel.player {
                    playerSection(player: player)
                }

                cutModeCard

                StudioDisclosureCard(
                    title: "Precision & Encoding",
                    summary: viewModel.accuracy == .frameAccurate
                        ? "\(viewModel.accuracy.displayName) · \(viewModel.useHardwareAcceleration ? "Hardware" : "Software")"
                        : viewModel.accuracy.displayName,
                    systemImage: "cpu",
                    accentColor: Workspace.cutTrim.accentColor
                ) {
                    StudioControlRow("Cut Precision", caption: "Lossless is instant; Frame-Accurate cuts on the exact frame") {
                        Picker("Precision", selection: $viewModel.accuracy) {
                            ForEach(CutAccuracy.allCases) { acc in
                                Text(acc.displayName).tag(acc)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 260)
                    }

                    if viewModel.accuracy == .frameAccurate {
                        StudioControlRow("Apple Silicon VideoToolbox") {
                            Toggle("", isOn: $viewModel.useHardwareAcceleration)
                                .labelsHidden()
                        }
                    }
                }
            }
            .onDisappear {
                viewModel.player?.pause()
            }

            CommandPreviewBar(
                planResult: viewModel.previewPlan(
                    capabilities: appState.capabilities,
                    preferredDirectory: appState.settings.preferredOutputDirectory,
                    collisionPolicy: appState.settings.collisionPolicy
                ),
                outputLabel: "Output:",
                outputPath: viewModel.resolvedOutputURL(preferredDirectory: appState.settings.preferredOutputDirectory)?.path ?? "",
                canChooseOutput: viewModel.mediaInfo != nil,
                actionTitle: "Queue & Run",
                isActionDisabled: viewModel.mediaInfo == nil || !appState.environmentState.isReady,
                showCommand: $appState.showCommandPreview,
                onChooseOutput: chooseOutput,
                onRun: enqueueCutTrim
            )
        }
        .alert("Could Not Queue Job", isPresented: Binding(
            get: { errorAlert != nil },
            set: { if !$0 { errorAlert = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorAlert ?? "")
        }
    }

    @ViewBuilder
    private var sourceSection: some View {
        DropZoneView(
            title: viewModel.mediaInfo?.fileName ?? "Drop a Video to Cut or Trim",
            subtitle: viewModel.mediaInfo == nil
                ? "Drag trim handles, mark In & Out points, or cut out middle sections."
                : "MP4/MOV play directly; MKV/WebM build a temporary preview proxy.",
            systemImage: Workspace.cutTrim.systemImage,
            allowsMultiple: false,
            isCompact: viewModel.mediaInfo != nil,
            accentColor: Workspace.cutTrim.accentColor,
            supportedFormatsHint: "MP4 · MOV · MKV · WebM",
            onSelectBrowse: browseInput,
            onDropURLs: { urls in
                if let url = urls.first {
                    Task {
                        await viewModel.loadFile(url, ffprobeURL: appState.ffprobeURL, ffmpegURL: appState.ffmpegURL)
                    }
                }
            }
        )

        if let info = viewModel.mediaInfo {
            MediaBadgeBar(media: info)
                .padding(.horizontal, 4)
        }
        if let err = viewModel.probeError ?? viewModel.proxyError {
            Text(err)
                .font(.caption)
                .foregroundStyle(.red)
                .padding(.horizontal, 4)
        }
    }

    private var proxySection: some View {
        StudioCard(
            title: "Preparing Preview Proxy",
            systemImage: "hourglass",
            accentColor: Workspace.cutTrim.accentColor
        ) {
            HStack(spacing: 12) {
                ProgressView(value: viewModel.proxyProgress)
                Button("Cancel") {
                    viewModel.cancelProxyGeneration()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }

    private func playerSection(player: AVPlayer) -> some View {
        StudioCard(
            title: "Player & Timeline",
            subtitle: "Space to play/pause · ←/→ step frame · I/O set markers",
            systemImage: "play.rectangle",
            accentColor: Workspace.cutTrim.accentColor
        ) {
            VStack(spacing: StudioTheme.Spacing.md) {
                VideoPlayer(player: player)
                    .frame(height: 300)
                    .clipShape(RoundedRectangle(cornerRadius: StudioTheme.Radius.control, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: StudioTheme.Radius.control, style: .continuous)
                            .strokeBorder(StudioTheme.hairlineBorder, lineWidth: 1)
                    )

                InteractiveTimelineView(
                    duration: viewModel.duration,
                    currentTime: $viewModel.currentTime,
                    trimStart: $viewModel.trimStartSeconds,
                    trimEnd: $viewModel.trimEndSeconds,
                    mode: viewModel.mode,
                    segments: viewModel.segments,
                    thumbnails: viewModel.timelineThumbnails,
                    onSeek: { viewModel.seek(to: $0) }
                )

                playbackControlsBar
            }
            .focusable()
            .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
                let isShift = press.modifiers.contains(.shift)
                if press.key == .leftArrow {
                    if isShift { viewModel.stepSeconds(-1) } else { viewModel.stepFrames(-1) }
                } else {
                    if isShift { viewModel.stepSeconds(1) } else { viewModel.stepFrames(1) }
                }
                return .handled
            }
        }
    }

    private var playbackControlsBar: some View {
        HStack(spacing: 6) {
            Button { viewModel.stepSeconds(-1) } label: { Image(systemName: "gobackward") }
                .help("Back 1 second (Shift+←)")
                .accessibilityLabel("Back 1 second")
            Button { viewModel.stepFrames(-1) } label: { Image(systemName: "backward.frame") }
                .help("Previous frame (←)")
                .accessibilityLabel("Previous frame")
            Button { viewModel.togglePlayPause() } label: {
                Label(
                    viewModel.isPlaying ? "Pause" : "Play",
                    systemImage: viewModel.isPlaying ? "pause.fill" : "play.fill"
                )
            }
            .keyboardShortcut(.space, modifiers: [])
            Button { viewModel.stepFrames(1) } label: { Image(systemName: "forward.frame") }
                .help("Next frame (→)")
                .accessibilityLabel("Next frame")
            Button { viewModel.stepSeconds(1) } label: { Image(systemName: "goforward") }
                .help("Forward 1 second (Shift+→)")
                .accessibilityLabel("Forward 1 second")

            Spacer()

            markerControls
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    @ViewBuilder
    private var markerControls: some View {
        if viewModel.mode == .singleTrim {
            Button {
                viewModel.toggleLoopTrimPreview()
            } label: {
                Label("Loop Trim", systemImage: "repeat")
            }
            .tint(viewModel.loopTrimPreview ? Workspace.cutTrim.accentColor : .secondary)
            .help("Loop playback strictly between In and Out markers")

            Button("Mark In (I)") {
                viewModel.markIn()
            }
            .keyboardShortcut("i", modifiers: [])

            Button("Mark Out (O)") {
                viewModel.markOut()
            }
            .keyboardShortcut("o", modifiers: [])
        } else {
            Button("Add Segment at Playhead") {
                viewModel.addSegmentAtPlayhead()
            }
        }
    }

    private var cutModeCard: some View {
        StudioCard(
            title: "Trim Range",
            systemImage: "scissors",
            accentColor: Workspace.cutTrim.accentColor
        ) {
            Picker("Mode", selection: $viewModel.mode) {
                ForEach(CutMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)

            Divider()

            if viewModel.mode == .singleTrim {
                singleTrimFields
            } else {
                multiSegmentEditor
            }
        }
    }

    private var singleTrimFields: some View {
        HStack(spacing: StudioTheme.Spacing.md) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Start")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                TextField("00:00:00.000", text: $trimStartText)
                    .textFieldStyle(.roundedBorder)
                    .font(.body.monospacedDigit())
                    .frame(width: 125)
                    .onSubmit {
                        viewModel.applyTrimStartText(trimStartText)
                        trimStartText = ArgumentTokenizer.formatTimecode(viewModel.trimStartSeconds)
                    }
            }

            Image(systemName: "arrow.right")
                .foregroundStyle(.tertiary)
                .padding(.top, 14)

            VStack(alignment: .leading, spacing: 3) {
                Text("End")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                TextField("00:00:00.000", text: $trimEndText)
                    .textFieldStyle(.roundedBorder)
                    .font(.body.monospacedDigit())
                    .frame(width: 125)
                    .onSubmit {
                        viewModel.applyTrimEndText(trimEndText)
                        trimEndText = ArgumentTokenizer.formatTimecode(viewModel.trimEndSeconds)
                    }
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 3) {
                Text("Clip Length")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                Text(ArgumentTokenizer.formatTimecode(max(0, viewModel.trimEndSeconds - viewModel.trimStartSeconds)))
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(StudioTheme.subtleSurface, in: Capsule())
            }
        }
        .onAppear {
            trimStartText = ArgumentTokenizer.formatTimecode(viewModel.trimStartSeconds)
            trimEndText = ArgumentTokenizer.formatTimecode(viewModel.trimEndSeconds)
        }
        .onChange(of: viewModel.trimStartSeconds) { _, newValue in
            trimStartText = ArgumentTokenizer.formatTimecode(newValue)
        }
        .onChange(of: viewModel.trimEndSeconds) { _, newValue in
            trimEndText = ArgumentTokenizer.formatTimecode(newValue)
        }
    }

    private var multiSegmentEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(viewModel.mode == .keepSegments ? "Segments to Keep" : "Segments to Remove")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button {
                    viewModel.addSegmentAtPlayhead()
                } label: {
                    Label("Add Segment", systemImage: "plus")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            ForEach($viewModel.segments) { $seg in
                HStack(spacing: 8) {
                    TextField("Start", value: $seg.startSeconds, format: .number.precision(.fractionLength(0...2)))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 82)
                    Button("In") {
                        viewModel.setSegmentStart(seg.id, to: viewModel.currentTime)
                    }
                    .controlSize(.mini)

                    Text("→").foregroundStyle(.secondary)

                    TextField("End", value: $seg.endSeconds, format: .number.precision(.fractionLength(0...2)))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 82)
                    Button("Out") {
                        viewModel.setSegmentEnd(seg.id, to: viewModel.currentTime)
                    }
                    .controlSize(.mini)

                    Spacer()

                    Button(role: .destructive) {
                        viewModel.removeSegment(seg.id)
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Remove segment")
                }
            }

            Divider()

            StudioControlRow("Export each segment as a separate file") {
                Toggle("", isOn: $viewModel.exportSeparately)
                    .labelsHidden()
            }
        }
    }

    private func browseInput() {
        let urls = FilePanelHelper.pickFiles(
            allowsMultipleSelection: false,
            allowedContentTypes: [.movie, .audiovisualContent],
            title: "Select Video"
        )
        if let url = urls.first {
            Task {
                await viewModel.loadFile(url, ffprobeURL: appState.ffprobeURL, ffmpegURL: appState.ffmpegURL)
            }
        }
    }

    private func chooseOutput() {
        guard let suggested = viewModel.resolvedOutputURL(preferredDirectory: appState.settings.preferredOutputDirectory) else { return }
        let extType = UTType(filenameExtension: suggested.pathExtension) ?? .movie
        if let chosen = FilePanelHelper.saveFile(
            defaultName: suggested.lastPathComponent,
            directoryURL: suggested.deletingLastPathComponent(),
            allowedContentTypes: [extType]
        ) {
            viewModel.customOutputURL = chosen
        }
    }

    private func enqueueCutTrim() {
        do {
            try viewModel.enqueueJob(appState: appState)
        } catch {
            errorAlert = error.localizedDescription
        }
    }
}

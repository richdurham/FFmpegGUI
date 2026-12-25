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
            Form {
                sourceSection

                if viewModel.isGeneratingProxy {
                    proxySection
                }

                if let player = viewModel.player {
                    playerSection(player: player)
                }

                cutModeSection
            }
            .formStyle(.grouped)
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
                onChooseOutput: chooseOutput,
                onRun: enqueueCutTrim
            )
        }
        .navigationTitle("Cut & Trim")
        .alert("Could Not Queue Job", isPresented: Binding(
            get: { errorAlert != nil },
            set: { if !$0 { errorAlert = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorAlert ?? "")
        }
    }

    private var sourceSection: some View {
        Section("Source Video") {
            DropZoneView(
                title: viewModel.mediaInfo?.fileName ?? "Drop Video File to Cut or Trim",
                subtitle: "MP4/MOV play directly; MKV/WebM generate a temporary preview proxy",
                systemImage: "scissors",
                allowsMultiple: false,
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
            }
            if let err = viewModel.probeError ?? viewModel.proxyError {
                Text(err).font(.caption).foregroundStyle(.red)
            }
        }
    }

    private var proxySection: some View {
        Section("Preview Proxy") {
            HStack(spacing: 12) {
                ProgressView(value: viewModel.proxyProgress)
                Text("Preparing scrubbable preview…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Cancel") {
                    viewModel.cancelProxyGeneration()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }

    private func playerSection(player: AVPlayer) -> some View {
        Section("Player & Timeline") {
            VStack(spacing: 12) {
                VideoPlayer(player: player)
                    .frame(height: 290)
                    .clipShape(RoundedRectangle(cornerRadius: 8))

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
            .padding(.vertical, 4)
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
        HStack(spacing: 8) {
            Button {
                viewModel.stepSeconds(-1)
            } label: {
                Label("-1s", systemImage: "gobackward")
            }
            Button {
                viewModel.stepFrames(-1)
            } label: {
                Label("-1f", systemImage: "backward.frame")
            }
            Button {
                viewModel.togglePlayPause()
            } label: {
                Label(
                    viewModel.isPlaying ? "Pause" : "Play",
                    systemImage: viewModel.isPlaying ? "pause.fill" : "play.fill"
                )
            }
            .keyboardShortcut(.space, modifiers: [])
            Button {
                viewModel.stepFrames(1)
            } label: {
                Label("+1f", systemImage: "forward.frame")
            }
            Button {
                viewModel.stepSeconds(1)
            } label: {
                Label("+1s", systemImage: "goforward")
            }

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
            .tint(viewModel.loopTrimPreview ? Color.accentColor : .secondary)
            .help("Play and loop strictly between In and Out markers")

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

    private var cutModeSection: some View {
        Section("Cut / Trim Mode") {
            Picker("Mode", selection: $viewModel.mode) {
                ForEach(CutMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            Picker("Precision", selection: $viewModel.accuracy) {
                ForEach(CutAccuracy.allCases) { acc in
                    Text(acc.displayName).tag(acc)
                }
            }

            if viewModel.accuracy == .frameAccurate {
                Toggle("Use Apple Silicon VideoToolbox", isOn: $viewModel.useHardwareAcceleration)
            }

            if viewModel.mode == .singleTrim {
                singleTrimFields
            } else {
                multiSegmentEditor
            }
        }
    }

    private var singleTrimFields: some View {
        HStack {
            Text("Start")
            TextField("00:00:00.000", text: $trimStartText)
                .font(.body.monospacedDigit())
                .frame(width: 115)
                .onSubmit {
                    viewModel.applyTrimStartText(trimStartText)
                    trimStartText = ArgumentTokenizer.formatTimecode(viewModel.trimStartSeconds)
                }
            Spacer().frame(width: 18)
            Text("End")
            TextField("00:00:00.000", text: $trimEndText)
                .font(.body.monospacedDigit())
                .frame(width: 115)
                .onSubmit {
                    viewModel.applyTrimEndText(trimEndText)
                    trimEndText = ArgumentTokenizer.formatTimecode(viewModel.trimEndSeconds)
                }
            Spacer()
            Text("Duration: \(ArgumentTokenizer.formatTimecode(max(0, viewModel.trimEndSeconds - viewModel.trimStartSeconds)))")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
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
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(viewModel.mode == .keepSegments ? "Segments to Keep" : "Segments to Remove")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button("Add Segment") {
                    viewModel.addSegmentAtPlayhead()
                }
                .controlSize(.small)
            }

            ForEach($viewModel.segments) { $seg in
                HStack(spacing: 8) {
                    TextField("Start", value: $seg.startSeconds, format: .number.precision(.fractionLength(0...2)))
                        .frame(width: 80)
                    Button("In") {
                        viewModel.setSegmentStart(seg.id, to: viewModel.currentTime)
                    }
                    .controlSize(.mini)

                    Text("→")

                    TextField("End", value: $seg.endSeconds, format: .number.precision(.fractionLength(0...2)))
                        .frame(width: 80)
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
                }
            }

            Toggle("Export each segment as a separate file", isOn: $viewModel.exportSeparately)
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

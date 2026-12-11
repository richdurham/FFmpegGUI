import AVKit
import SwiftUI
import UniformTypeIdentifiers
import FFmpegCore

struct CutTrimWorkspaceView: View {
    @Bindable var appState: AppState
    @Bindable var viewModel: CutTrimViewModel

    @State private var errorAlert: String?

    var body: some View {
        VStack(spacing: 0) {
            Form {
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

                if viewModel.isGeneratingProxy {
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

                if let player = viewModel.player {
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
                                onSeek: { viewModel.seek(to: $0) }
                            )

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

                                if viewModel.mode == .singleTrim {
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
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .padding(.vertical, 4)
                    }
                }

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
                        HStack {
                            Text("Start (s)")
                            TextField("0", value: $viewModel.trimStartSeconds, format: .number.precision(.fractionLength(0...3)))
                                .frame(width: 90)
                            Spacer().frame(width: 24)
                            Text("End (s)")
                            TextField("0", value: $viewModel.trimEndSeconds, format: .number.precision(.fractionLength(0...3)))
                                .frame(width: 90)
                            Spacer()
                            Text("Duration: \(ArgumentTokenizer.formatTimecode(max(0, viewModel.trimEndSeconds - viewModel.trimStartSeconds)))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else {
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
                }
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
                onRun: {
                    do {
                        try viewModel.enqueueJob(appState: appState)
                    } catch {
                        errorAlert = error.localizedDescription
                    }
                }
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
}

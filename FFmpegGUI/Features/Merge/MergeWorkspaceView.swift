import SwiftUI
import UniformTypeIdentifiers
import FFmpegCore

struct MergeWorkspaceView: View {
    @Bindable var appState: AppState
    @Bindable var viewModel: MergeViewModel
    @State private var errorAlert: String?

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("Clips (Drag to Reorder)") {
                    DropZoneView(
                        title: viewModel.clips.isEmpty ? "Drop Video Clips to Merge" : "\(viewModel.clips.count) Clips Queued for Merge",
                        subtitle: "Automatically detects resolution, codec, FPS, and audio mismatches",
                        systemImage: "film.stack",
                        allowsMultiple: true,
                        onSelectBrowse: browseClips,
                        onDropURLs: { urls in
                            Task { await viewModel.addURLs(urls, ffprobeURL: appState.ffprobeURL) }
                        }
                    )

                    if viewModel.isAnalyzing {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Analyzing clip compatibility…").font(.caption).foregroundStyle(.secondary)
                        }
                    }

                    if let err = viewModel.analyzeError {
                        Text(err).font(.caption).foregroundStyle(.red)
                    }

                    if !viewModel.clips.isEmpty {
                        List {
                            ForEach(viewModel.clips) { clip in
                                HStack(spacing: 10) {
                                    Image(systemName: "line.3.horizontal")
                                        .foregroundStyle(.tertiary)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(clip.fileName)
                                            .font(.subheadline.weight(.medium))
                                        MediaBadgeBar(media: clip)
                                    }
                                    Spacer()
                                    Button {
                                        viewModel.removeClip(clip)
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.vertical, 3)
                            }
                            .onMove { viewModel.moveClips(from: $0, to: $1) }
                        }
                        .frame(minHeight: 140, maxHeight: 240)

                        Button("Clear Clips", role: .destructive) {
                            viewModel.clearAll()
                        }
                        .font(.caption)
                    }
                }

                if let analysis = viewModel.analysis {
                    if analysis.canStreamCopy {
                        Section("Compatibility") {
                            Label("All clips match — ready for instant lossless merge!", systemImage: "checkmark.seal.fill")
                                .foregroundStyle(.green)
                        }
                    } else if !analysis.warnings.isEmpty {
                        Section("Compatibility Warnings") {
                            ForEach(analysis.warnings) { warning in
                                FixBannerView(warning: warning) { action in
                                    viewModel.applyFix(action)
                                }
                            }
                        }
                    }

                    Section("Merge Settings") {
                        Toggle("Normalize & Re-encode Clips", isOn: $viewModel.normalize)

                        if viewModel.normalize {
                            HStack(spacing: 8) {
                                Text("Target Size:")
                                TextField("Width", text: $viewModel.targetWidthText)
                                    .frame(width: 80)
                                Text("×")
                                TextField("Height", text: $viewModel.targetHeightText)
                                    .frame(width: 80)
                                Spacer()
                                Button("Common") {
                                    viewModel.applyResolutionChoice(width: analysis.mostCommonWidth, height: analysis.mostCommonHeight)
                                }
                                Button("Highest") {
                                    viewModel.applyResolutionChoice(width: analysis.highestWidth, height: analysis.highestHeight)
                                }
                                Button("Lowest") {
                                    viewModel.applyResolutionChoice(width: analysis.lowestWidth, height: analysis.lowestHeight)
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Picker("Fit Mode", selection: $viewModel.fitMode) {
                                ForEach(ResizeFitMode.allCases) { mode in
                                    Text(mode.displayName).tag(mode)
                                }
                            }

                            TextField("Target FPS", value: $viewModel.targetFPS, format: .number.precision(.fractionLength(0...2)))

                            Picker("Video Codec", selection: $viewModel.videoCodec) {
                                ForEach(VideoCodecOption.allCases.filter { $0 != .copy }) { codec in
                                    Text(codec.displayName).tag(codec)
                                }
                            }
                            Toggle("Use Apple Silicon VideoToolbox", isOn: $viewModel.useHardwareAcceleration)
                        }
                    }
                }
            }
            .formStyle(.grouped)

            CommandPreviewBar(
                planResult: viewModel.previewPlan(
                    capabilities: appState.capabilities,
                    preferredDirectory: appState.settings.preferredOutputDirectory,
                    collisionPolicy: appState.settings.collisionPolicy
                ),
                outputLabel: "Output:",
                outputPath: viewModel.resolvedOutputURL(preferredDirectory: appState.settings.preferredOutputDirectory)?.path ?? "",
                canChooseOutput: viewModel.clips.count >= 2,
                actionTitle: "Queue & Merge",
                isActionDisabled: viewModel.clips.count < 2 || !appState.environmentState.isReady,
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
        .navigationTitle("Merge Clips")
        .alert("Could Not Queue Merge", isPresented: Binding(
            get: { errorAlert != nil },
            set: { if !$0 { errorAlert = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorAlert ?? "")
        }
    }

    private func browseClips() {
        let urls = FilePanelHelper.pickFiles(
            allowsMultipleSelection: true,
            allowedContentTypes: [.movie, .audiovisualContent],
            title: "Select Video Clips to Merge"
        )
        Task { await viewModel.addURLs(urls, ffprobeURL: appState.ffprobeURL) }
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

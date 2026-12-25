import SwiftUI
import UniformTypeIdentifiers
import FFmpegCore

struct MergeWorkspaceView: View {
    @Bindable var appState: AppState
    @Bindable var viewModel: MergeViewModel
    @State private var errorAlert: String?

    var body: some View {
        VStack(spacing: 0) {
            StudioWorkspaceCanvas {
                clipsSection

                if let analysis = viewModel.analysis {
                    compatibilitySection(analysis: analysis)

                    StudioDisclosureCard(
                        title: "Normalization & Encoding",
                        summary: viewModel.normalize
                            ? "Normalize to \(viewModel.targetWidthText)×\(viewModel.targetHeightText) · \(viewModel.videoCodec.displayName)"
                            : "Instant lossless merge (no re-encoding)",
                        systemImage: "slider.horizontal.3",
                        accentColor: Workspace.merge.accentColor,
                        initiallyExpanded: viewModel.normalize
                    ) {
                        StudioControlRow("Normalize & Re-encode Clips", caption: "Turn on when clips have different sizes, FPS, or codecs") {
                            Toggle("", isOn: $viewModel.normalize)
                                .labelsHidden()
                        }

                        if viewModel.normalize {
                            Divider()

                            StudioControlRow("Target Size (px)") {
                                HStack(spacing: 8) {
                                    TextField("Width", text: $viewModel.targetWidthText)
                                        .textFieldStyle(.roundedBorder)
                                        .frame(width: 78)
                                    Text("×").foregroundStyle(.secondary)
                                    TextField("Height", text: $viewModel.targetHeightText)
                                        .textFieldStyle(.roundedBorder)
                                        .frame(width: 78)
                                }
                            }

                            HStack(spacing: 8) {
                                Spacer()
                                Button("Most Common") {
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

                            StudioControlRow("Fit Mode") {
                                Picker("Fit Mode", selection: $viewModel.fitMode) {
                                    ForEach(ResizeFitMode.allCases) { mode in
                                        Text(mode.displayName).tag(mode)
                                    }
                                }
                                .labelsHidden()
                                .frame(maxWidth: 220)
                            }

                            StudioControlRow("Target FPS") {
                                TextField("30", value: $viewModel.targetFPS, format: .number.precision(.fractionLength(0...2)))
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 90)
                            }

                            StudioControlRow("Video Codec") {
                                Picker("Video Codec", selection: $viewModel.videoCodec) {
                                    ForEach(VideoCodecOption.allCases.filter { $0 != .copy }) { codec in
                                        Text(codec.displayName).tag(codec)
                                    }
                                }
                                .labelsHidden()
                                .frame(maxWidth: 220)
                            }

                            StudioControlRow("Apple Silicon VideoToolbox") {
                                Toggle("", isOn: $viewModel.useHardwareAcceleration)
                                    .labelsHidden()
                            }
                        }
                    }
                }
            }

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
                showCommand: $appState.showCommandPreview,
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
        .alert("Could Not Queue Merge", isPresented: Binding(
            get: { errorAlert != nil },
            set: { if !$0 { errorAlert = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorAlert ?? "")
        }
    }

    @ViewBuilder
    private var clipsSection: some View {
        DropZoneView(
            title: viewModel.clips.isEmpty ? "Drop Video Clips to Merge" : "\(viewModel.clips.count) Clip\(viewModel.clips.count == 1 ? "" : "s") Ready to Merge",
            subtitle: viewModel.clips.isEmpty
                ? "Automatically checks whether clips can join instantly without re-encoding."
                : "Drag rows below to reorder your final video.",
            systemImage: Workspace.merge.systemImage,
            allowsMultiple: true,
            isCompact: !viewModel.clips.isEmpty,
            accentColor: Workspace.merge.accentColor,
            supportedFormatsHint: "Drop 2 or more clips · MP4 · MOV · MKV",
            onClear: !viewModel.clips.isEmpty ? { viewModel.clearAll() } : nil,
            onSelectBrowse: browseClips,
            onDropURLs: { urls in
                Task { await viewModel.addURLs(urls, ffprobeURL: appState.ffprobeURL) }
            }
        )

        if viewModel.isAnalyzing {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Analyzing clip compatibility…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 4)
        }

        if let err = viewModel.analyzeError {
            Text(err)
                .font(.caption)
                .foregroundStyle(.red)
                .padding(.horizontal, 4)
        }

        if !viewModel.clips.isEmpty {
            StudioCard(
                title: "Clip Order",
                subtitle: "Drag handles to change playback sequence",
                systemImage: "list.number",
                accentColor: Workspace.merge.accentColor
            ) {
                List {
                    ForEach(viewModel.clips) { clip in
                        HStack(spacing: 10) {
                            Image(systemName: "line.3.horizontal")
                                .foregroundStyle(.tertiary)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(clip.fileName)
                                    .font(.subheadline.weight(.medium))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                MediaBadgeBar(media: clip)
                            }
                            Spacer()
                            Button {
                                viewModel.removeClip(clip)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .symbolRenderingMode(.hierarchical)
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove \(clip.fileName)")
                        }
                        .padding(.vertical, 3)
                    }
                    .onMove { viewModel.moveClips(from: $0, to: $1) }
                }
                .listStyle(.plain)
                .frame(minHeight: 120, maxHeight: 240)
                .background(StudioTheme.subtleSurface, in: RoundedRectangle(cornerRadius: StudioTheme.Radius.control, style: .continuous))
            }
        }
    }

    @ViewBuilder
    private func compatibilitySection(analysis: MergeAnalysis) -> some View {
        if analysis.canStreamCopy {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.title3)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ready for Instant Lossless Merge")
                        .font(.subheadline.weight(.semibold))
                    Text("All clips share matching resolution, frame rate, and codec.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(StudioTheme.Spacing.md)
            .background(Color.green.opacity(0.10), in: RoundedRectangle(cornerRadius: StudioTheme.Radius.control + 2, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: StudioTheme.Radius.control + 2, style: .continuous)
                    .strokeBorder(Color.green.opacity(0.30), lineWidth: 1)
            )
        } else if !analysis.warnings.isEmpty {
            VStack(spacing: StudioTheme.Spacing.sm) {
                ForEach(analysis.warnings) { warning in
                    FixBannerView(warning: warning) { action in
                        viewModel.applyFix(action)
                    }
                }
            }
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

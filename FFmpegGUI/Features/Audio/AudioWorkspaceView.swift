import SwiftUI
import FFmpegCore

struct AudioWorkspaceView: View {
    @Bindable var appState: AppState
    @Bindable var viewModel: AudioViewModel
    @State private var errorAlert: String?

    var body: some View {
        VStack(spacing: 0) {
            StudioWorkspaceCanvas {
                sourceSection
                quickGoalsCard
                essentialOperationCard
                qualityAndNamingDisclosure
            }

            CommandPreviewBar(
                planResult: viewModel.previewPlan(
                    preferredDirectory: appState.settings.preferredOutputDirectory,
                    collisionPolicy: appState.settings.collisionPolicy
                ),
                outputLabel: viewModel.sources.count > 1 ? "Folder:" : "Output:",
                outputPath: viewModel.outputDisplay(preferredDirectory: appState.settings.preferredOutputDirectory),
                canChooseOutput: !viewModel.sources.isEmpty,
                actionTitle: viewModel.sources.count > 1 ? "Queue \(viewModel.sources.count) Jobs" : "Queue & Run",
                isActionDisabled: viewModel.sources.isEmpty || !appState.environmentState.isReady,
                showCommand: $appState.showCommandPreview,
                onChooseOutput: {
                    if let folder = FilePanelHelper.pickFolder(title: "Choose Output Folder") {
                        viewModel.outputFolderURL = folder
                    }
                },
                onRun: {
                    do {
                        try viewModel.enqueueJobs(appState: appState)
                    } catch {
                        errorAlert = error.localizedDescription
                    }
                }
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
            title: viewModel.sources.isEmpty ? "Drop Video or Audio Files" : "\(viewModel.sources.count) File\(viewModel.sources.count == 1 ? "" : "s") Ready",
            subtitle: viewModel.sources.isEmpty
                ? "Pull audio tracks out of videos or remove sound without losing quality."
                : "Drop more files anytime to process as a batch.",
            systemImage: Workspace.audio.systemImage,
            allowsMultiple: true,
            isCompact: !viewModel.sources.isEmpty,
            accentColor: Workspace.audio.accentColor,
            supportedFormatsHint: "MP4 · MOV · MKV · WAV · MP3 · FLAC · Batch",
            onClear: viewModel.sources.count > 1 ? { viewModel.sources.removeAll() } : nil,
            onSelectBrowse: browseInputs,
            onDropURLs: { urls in
                Task { await viewModel.loadURLs(urls, ffprobeURL: appState.ffprobeURL) }
            }
        )

        if !viewModel.sources.isEmpty {
            StudioCard {
                VStack(spacing: StudioTheme.Spacing.sm) {
                    ForEach(Array(viewModel.sources.enumerated()), id: \.element.id) { idx, source in
                        if idx > 0 { Divider() }
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                Image(systemName: source.hasVideo ? "film" : "waveform")
                                    .symbolRenderingMode(.hierarchical)
                                    .foregroundStyle(Workspace.audio.accentColor)
                                Text(source.fileName)
                                    .font(.subheadline.weight(.medium))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                Button {
                                    viewModel.sources.removeAll { $0.id == source.id }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .symbolRenderingMode(.hierarchical)
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Remove \(source.fileName)")
                            }
                            MediaBadgeBar(media: source)
                        }
                    }
                }
            }
        }
    }

    private var quickGoalsCard: some View {
        StudioCard(
            title: "Quick Audio Goals",
            subtitle: "Choose what you want to end up with.",
            systemImage: "sparkles",
            accentColor: Workspace.audio.accentColor
        ) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 155), spacing: StudioTheme.Spacing.sm + 2)], spacing: StudioTheme.Spacing.sm + 2) {
                StudioQuickGoalButton(
                    title: "Extract MP3",
                    subtitle: "Works everywhere",
                    systemImage: "music.note",
                    accentColor: Workspace.audio.accentColor,
                    isSelected: viewModel.mode == .extract && viewModel.audioCodec == .mp3
                ) {
                    viewModel.selectedPresetID = nil
                    viewModel.mode = .extract
                    viewModel.audioCodec = .mp3
                    viewModel.audioBitrate = "192k"
                }

                StudioQuickGoalButton(
                    title: "Extract M4A",
                    subtitle: "Apple & podcast friendly",
                    systemImage: "waveform.circle",
                    accentColor: Workspace.audio.accentColor,
                    isSelected: viewModel.mode == .extract && viewModel.audioCodec == .aac
                ) {
                    viewModel.selectedPresetID = nil
                    viewModel.mode = .extract
                    viewModel.audioCodec = .aac
                    viewModel.audioBitrate = "192k"
                }

                StudioQuickGoalButton(
                    title: "Lossless FLAC",
                    subtitle: "Uncompressed quality",
                    systemImage: "sparkles.tv",
                    accentColor: Workspace.audio.accentColor,
                    isSelected: viewModel.mode == .extract && viewModel.audioCodec == .flac
                ) {
                    viewModel.selectedPresetID = nil
                    viewModel.mode = .extract
                    viewModel.audioCodec = .flac
                }

                StudioQuickGoalButton(
                    title: "Mute Video",
                    subtitle: "Strip audio instantly",
                    systemImage: "speaker.slash.fill",
                    accentColor: Workspace.audio.accentColor,
                    isSelected: viewModel.mode == .strip
                ) {
                    viewModel.selectedPresetID = nil
                    viewModel.mode = .strip
                }
            }
        }
    }

    private var essentialOperationCard: some View {
        StudioCard(
            title: "Audio Operation",
            systemImage: "waveform",
            accentColor: Workspace.audio.accentColor
        ) {
            Picker("Mode", selection: $viewModel.mode) {
                ForEach(AudioOperationMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)

            Divider()

            if viewModel.mode == .extract {
                if let tracks = viewModel.primarySource?.audioStreams, tracks.count > 1 {
                    StudioControlRow("Audio Track") {
                        Picker("Audio Track", selection: $viewModel.selectedAudioTrackIndex) {
                            ForEach(tracks) { track in
                                Text(track.displayLabel).tag(track.audioTrackIndex)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 260)
                    }
                }

                StudioControlRow("Output Format / Codec") {
                    Picker("Output Format / Codec", selection: $viewModel.audioCodec) {
                        ForEach(AudioCodecOption.allCases.filter { $0 != .none }) { codec in
                            Text(codec.displayName).tag(codec)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 240)
                }
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "bolt.fill")
                        .foregroundStyle(Workspace.audio.accentColor)
                    Text("Removes all audio tracks and copies the video stream directly without re-encoding.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private var qualityAndNamingDisclosure: some View {
        if viewModel.mode == .extract {
            StudioDisclosureCard(
                title: "Quality, Presets & Output Naming",
                summary: viewModel.audioCodec.supportsBitrate
                    ? "\(viewModel.audioBitrate) · \(viewModel.filenameTemplate)"
                    : viewModel.filenameTemplate,
                systemImage: "slider.horizontal.3",
                accentColor: Workspace.audio.accentColor
            ) {
                PresetBar(
                    presets: appState.presetStore.presets(for: .audio),
                    selectedPresetID: viewModel.selectedPresetID,
                    onSelectPreset: { viewModel.applyPreset($0) },
                    onSavePreset: { name in
                        appState.presetStore.addUserPreset(
                            name: name,
                            subtitle: viewModel.audioCodec.displayName,
                            payload: .audio(AudioPresetSettings(
                                mode: viewModel.mode,
                                audioCodec: viewModel.audioCodec,
                                audioBitrate: viewModel.audioBitrate.isEmpty ? nil : viewModel.audioBitrate
                            ))
                        )
                    }
                )

                if viewModel.audioCodec.supportsBitrate {
                    Divider()
                    StudioControlRow("Bitrate", caption: "Example: 192k or 320k") {
                        TextField("192k", text: $viewModel.audioBitrate)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 120)
                    }
                }

                Divider()

                FilenameTemplateField(
                    template: $viewModel.filenameTemplate,
                    previewFilename: viewModel.filenamePreview
                )
            }
        }
    }

    private func browseInputs() {
        let urls = FilePanelHelper.pickFiles(
            allowsMultipleSelection: true,
            allowedContentTypes: [.audiovisualContent, .movie, .audio],
            title: "Select Source Files"
        )
        Task { await viewModel.loadURLs(urls, ffprobeURL: appState.ffprobeURL) }
    }
}

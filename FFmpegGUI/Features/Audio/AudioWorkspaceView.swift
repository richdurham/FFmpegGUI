import SwiftUI
import FFmpegCore

struct AudioWorkspaceView: View {
    @Bindable var appState: AppState
    @Bindable var viewModel: AudioViewModel
    @State private var errorAlert: String?

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("Source Files") {
                    DropZoneView(
                        title: viewModel.sources.isEmpty ? "Drop Video or Audio Files" : "\(viewModel.sources.count) File(s) Loaded",
                        subtitle: "Batch extract audio tracks or strip audio losslessly",
                        systemImage: "waveform",
                        allowsMultiple: true,
                        onSelectBrowse: browseInputs,
                        onDropURLs: { urls in
                            Task { await viewModel.loadURLs(urls, ffprobeURL: appState.ffprobeURL) }
                        }
                    )

                    ForEach(viewModel.sources) { source in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(source.fileName)
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                                Button {
                                    viewModel.sources.removeAll { $0.id == source.id }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            MediaBadgeBar(media: source)
                        }
                    }
                }

                if viewModel.mode == .extract {
                    Section("Preset") {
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
                    }
                }

                Section("Audio Operation") {
                    Picker("Mode", selection: $viewModel.mode) {
                        ForEach(AudioOperationMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    if viewModel.mode == .extract {
                        if let tracks = viewModel.primarySource?.audioStreams, tracks.count > 1 {
                            Picker("Audio Track", selection: $viewModel.selectedAudioTrackIndex) {
                                ForEach(tracks) { track in
                                    Text(track.displayLabel).tag(track.audioTrackIndex)
                                }
                            }
                        }

                        Picker("Output Format / Codec", selection: $viewModel.audioCodec) {
                            ForEach(AudioCodecOption.allCases.filter { $0 != .none }) { codec in
                                Text(codec.displayName).tag(codec)
                            }
                        }

                        if viewModel.audioCodec.supportsBitrate {
                            TextField("Bitrate (e.g. 192k, 320k)", text: $viewModel.audioBitrate)
                        }
                    } else {
                        Text("Removes all audio tracks and copies the video stream directly without re-encoding.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if viewModel.mode == .extract {
                    Section("Output Naming") {
                        FilenameTemplateField(
                            template: $viewModel.filenameTemplate,
                            previewFilename: viewModel.filenamePreview
                        )
                    }
                }
            }
            .formStyle(.grouped)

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
        .navigationTitle("Extract / Strip Audio")
        .alert("Could Not Queue Job", isPresented: Binding(
            get: { errorAlert != nil },
            set: { if !$0 { errorAlert = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorAlert ?? "")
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

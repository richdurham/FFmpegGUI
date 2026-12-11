import SwiftUI
import UniformTypeIdentifiers
import FFmpegCore

struct GifMakerWorkspaceView: View {
    @Bindable var appState: AppState
    @Bindable var viewModel: GifMakerViewModel
    @State private var errorAlert: String?

    private var isWebPAvailable: Bool {
        appState.capabilities?.hasLibWebPAnim ?? false
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("Source Video") {
                    DropZoneView(
                        title: viewModel.source?.fileName ?? "Drop Video for GIF / Loop Export",
                        subtitle: "Uses 2-pass palette generation for crisp GIFs, plus lossless APNG",
                        systemImage: "sparkles.rectangle.stack",
                        allowsMultiple: false,
                        onSelectBrowse: {
                            if let url = FilePanelHelper.pickFiles(allowedContentTypes: [.movie, .audiovisualContent], title: "Select Video").first {
                                Task { await viewModel.loadFile(url, ffprobeURL: appState.ffprobeURL) }
                            }
                        },
                        onDropURLs: { urls in
                            if let url = urls.first {
                                Task { await viewModel.loadFile(url, ffprobeURL: appState.ffprobeURL) }
                            }
                        }
                    )

                    if let info = viewModel.source {
                        MediaBadgeBar(media: info)
                    }
                    if let err = viewModel.probeError {
                        Text(err).font(.caption).foregroundStyle(.red)
                    }
                }

                Section("Preset") {
                    PresetBar(
                        presets: appState.presetStore.presets(for: .animatedLoop),
                        selectedPresetID: viewModel.selectedPresetID,
                        onSelectPreset: { viewModel.applyPreset($0) },
                        onSavePreset: { name in
                            appState.presetStore.addUserPreset(
                                name: name,
                                subtitle: "\(viewModel.format.displayName) • \(Int(viewModel.fps)) fps",
                                payload: .animatedLoop(AnimatedLoopPresetSettings(
                                    format: viewModel.format,
                                    fps: viewModel.fps,
                                    width: Int(viewModel.widthText),
                                    gifMaxColors: viewModel.gifMaxColors,
                                    gifDither: viewModel.gifDither,
                                    gifStatsMode: viewModel.gifStatsMode
                                ))
                            )
                        }
                    )
                }

                Section("Format & Sizing") {
                    Picker("Output Format", selection: $viewModel.format) {
                        ForEach(AnimatedLoopFormat.allCases) { fmt in
                            if fmt == .webp && !isWebPAvailable {
                                Text("\(fmt.displayName) (Not in installed FFmpeg)").tag(fmt)
                            } else {
                                Text(fmt.displayName).tag(fmt)
                            }
                        }
                    }

                    if viewModel.format == .webp && !isWebPAvailable {
                        Label("Your installed FFmpeg build lacks libwebp_anim. Choose GIF or APNG, or install FFmpeg with WebP support.", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }

                    HStack {
                        Text("Width (px)")
                        Spacer()
                        TextField("Original", text: $viewModel.widthText).frame(width: 75)
                        Button("480") { viewModel.widthText = "480" }
                        Button("640") { viewModel.widthText = "640" }
                        Button("720") { viewModel.widthText = "720" }
                        Button("Original") { viewModel.widthText = "" }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    HStack {
                        Text("Frame Rate (fps)")
                        Spacer()
                        TextField("15", value: $viewModel.fps, format: .number.precision(.fractionLength(0...1))).frame(width: 60)
                        Button("10") { viewModel.fps = 10 }
                        Button("15") { viewModel.fps = 15 }
                        Button("24") { viewModel.fps = 24 }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Stepper(viewModel.loopCount == 0 ? "Loop: Infinite" : "Loop Count: \(viewModel.loopCount)", value: $viewModel.loopCount, in: 0...100)

                    HStack {
                        TextField("Start Time (optional, e.g. 2.5)", text: $viewModel.startText)
                        TextField("End Time (optional)", text: $viewModel.endText)
                    }
                }

                if viewModel.format == .gif {
                    Section("2-Pass GIF Palette Options") {
                        Picker("Max Palette Colors", selection: $viewModel.gifMaxColors) {
                            Text("256 Colors (Highest)").tag(256)
                            Text("128 Colors (Smaller)").tag(128)
                            Text("64 Colors (Tiny)").tag(64)
                        }

                        Picker("Dithering", selection: $viewModel.gifDither) {
                            ForEach(GifDither.allCases) { d in
                                Text(d.displayName).tag(d)
                            }
                        }

                        Picker("Palette Mode", selection: $viewModel.gifStatsMode) {
                            ForEach(GifStatsMode.allCases) { mode in
                                Text(mode.displayName).tag(mode)
                            }
                        }
                    }
                } else if viewModel.format == .webp {
                    Section("Animated WebP Options") {
                        Toggle("Lossless WebP", isOn: $viewModel.webpLossless)
                        if !viewModel.webpLossless {
                            Stepper("Quality: \(viewModel.webpQuality)", value: $viewModel.webpQuality, in: 10...100, step: 5)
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
                canChooseOutput: viewModel.source != nil,
                actionTitle: "Queue & Export",
                isActionDisabled: viewModel.source == nil || !appState.environmentState.isReady || (viewModel.format == .webp && !isWebPAvailable),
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
        .navigationTitle("GIF & Animated Loops")
        .alert("Could Not Queue Export", isPresented: Binding(
            get: { errorAlert != nil },
            set: { if !$0 { errorAlert = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorAlert ?? "")
        }
    }

    private func chooseOutput() {
        guard let suggested = viewModel.resolvedOutputURL(preferredDirectory: appState.settings.preferredOutputDirectory) else { return }
        let extType = UTType(filenameExtension: suggested.pathExtension) ?? .gif
        if let chosen = FilePanelHelper.saveFile(
            defaultName: suggested.lastPathComponent,
            directoryURL: suggested.deletingLastPathComponent(),
            allowedContentTypes: [extType]
        ) {
            viewModel.customOutputURL = chosen
        }
    }
}

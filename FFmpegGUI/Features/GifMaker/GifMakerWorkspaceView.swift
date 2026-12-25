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
            StudioWorkspaceCanvas {
                sourceSection
                quickGoalsCard
                essentialCard
                advancedDisclosure
            }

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
        .alert("Could Not Queue Export", isPresented: Binding(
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
            title: viewModel.source?.fileName ?? "Drop a Video for GIF or Loop Export",
            subtitle: viewModel.source == nil
                ? "Creates crisp 2-pass palette GIFs and lossless animated PNGs."
                : "Adjust size and frame rate, or pick a quick preset below.",
            systemImage: Workspace.gifMaker.systemImage,
            allowsMultiple: false,
            isCompact: viewModel.source != nil,
            accentColor: Workspace.gifMaker.accentColor,
            supportedFormatsHint: "MP4 · MOV · MKV · Screen Recordings",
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
                .padding(.horizontal, 4)
        }
        if let err = viewModel.probeError {
            Text(err)
                .font(.caption)
                .foregroundStyle(.red)
                .padding(.horizontal, 4)
        }
    }

    private var quickGoalsCard: some View {
        StudioCard(
            title: "Quick Loop Goals",
            subtitle: "One click sets frame rate and size.",
            systemImage: "sparkles",
            accentColor: Workspace.gifMaker.accentColor
        ) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: StudioTheme.Spacing.sm + 2)], spacing: StudioTheme.Spacing.sm + 2) {
                StudioQuickGoalButton(
                    title: "Smooth GIF",
                    subtitle: "15 fps · 640px wide",
                    systemImage: "sparkles.rectangle.stack",
                    accentColor: Workspace.gifMaker.accentColor,
                    isSelected: viewModel.format == .gif && viewModel.fps == 15 && viewModel.widthText == "640"
                ) {
                    viewModel.selectedPresetID = nil
                    viewModel.format = .gif
                    viewModel.fps = 15
                    viewModel.widthText = "640"
                    viewModel.gifMaxColors = 256
                }

                StudioQuickGoalButton(
                    title: "Reaction GIF",
                    subtitle: "Compact · 10 fps · 480px",
                    systemImage: "face.smiling",
                    accentColor: Workspace.gifMaker.accentColor,
                    isSelected: viewModel.format == .gif && viewModel.fps == 10 && viewModel.widthText == "480"
                ) {
                    viewModel.selectedPresetID = nil
                    viewModel.format = .gif
                    viewModel.fps = 10
                    viewModel.widthText = "480"
                    viewModel.gifMaxColors = 128
                }

                StudioQuickGoalButton(
                    title: "Lossless APNG",
                    subtitle: "Crisp 24 fps full color",
                    systemImage: "diamond.fill",
                    accentColor: Workspace.gifMaker.accentColor,
                    isSelected: viewModel.format == .apng
                ) {
                    viewModel.selectedPresetID = nil
                    viewModel.format = .apng
                    viewModel.fps = 24
                    viewModel.widthText = ""
                }
            }
        }
    }

    private var essentialCard: some View {
        StudioCard(
            title: "Format, Size & Frame Rate",
            systemImage: "dial.medium",
            accentColor: Workspace.gifMaker.accentColor
        ) {
            StudioControlRow("Output Format") {
                Picker("Output Format", selection: $viewModel.format) {
                    ForEach(AnimatedLoopFormat.allCases) { fmt in
                        if fmt == .webp && !isWebPAvailable {
                            Text("\(fmt.displayName) (Not in installed FFmpeg)").tag(fmt)
                        } else {
                            Text(fmt.displayName).tag(fmt)
                        }
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 250)
            }

            if viewModel.format == .webp && !isWebPAvailable {
                Label("Your installed FFmpeg build lacks libwebp_anim. Choose GIF or APNG, or install FFmpeg with WebP support.", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            Divider()

            StudioControlRow("Width (px)") {
                HStack(spacing: 6) {
                    TextField("Original", text: $viewModel.widthText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 72)
                    Button("480") { viewModel.widthText = "480" }
                    Button("640") { viewModel.widthText = "640" }
                    Button("720") { viewModel.widthText = "720" }
                    Button("Original") { viewModel.widthText = "" }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            StudioControlRow("Frame Rate (fps)") {
                HStack(spacing: 6) {
                    TextField("15", value: $viewModel.fps, format: .number.precision(.fractionLength(0...1)))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 60)
                    Button("10") { viewModel.fps = 10 }
                    Button("15") { viewModel.fps = 15 }
                    Button("24") { viewModel.fps = 24 }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            StudioControlRow("Loop Count", caption: "0 loops infinitely") {
                Stepper(viewModel.loopCount == 0 ? "Infinite" : "\(viewModel.loopCount)×", value: $viewModel.loopCount, in: 0...100)
            }
        }
    }

    private var advancedDisclosure: some View {
        StudioDisclosureCard(
            title: "Trim Range, Presets & Palette Tuning",
            summary: viewModel.format == .gif
                ? "\(viewModel.gifMaxColors) colors · \(viewModel.gifDither.displayName)"
                : viewModel.format.displayName,
            systemImage: "paintpalette",
            accentColor: Workspace.gifMaker.accentColor
        ) {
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

            Divider()

            StudioControlRow("Time Range", caption: "Optional, e.g. 2.5 seconds") {
                HStack(spacing: 8) {
                    TextField("Start", text: $viewModel.startText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 90)
                    Text("→").foregroundStyle(.secondary)
                    TextField("End", text: $viewModel.endText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 90)
                }
            }

            if viewModel.format == .gif {
                Divider()

                StudioControlRow("Max Palette Colors") {
                    Picker("Max Palette Colors", selection: $viewModel.gifMaxColors) {
                        Text("256 Colors (Highest)").tag(256)
                        Text("128 Colors (Smaller)").tag(128)
                        Text("64 Colors (Tiny)").tag(64)
                    }
                    .labelsHidden()
                    .frame(maxWidth: 200)
                }

                StudioControlRow("Dithering") {
                    Picker("Dithering", selection: $viewModel.gifDither) {
                        ForEach(GifDither.allCases) { d in
                            Text(d.displayName).tag(d)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 200)
                }

                StudioControlRow("Palette Mode") {
                    Picker("Palette Mode", selection: $viewModel.gifStatsMode) {
                        ForEach(GifStatsMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 200)
                }
            } else if viewModel.format == .webp {
                Divider()

                StudioControlRow("Lossless WebP") {
                    Toggle("", isOn: $viewModel.webpLossless)
                        .labelsHidden()
                }
                if !viewModel.webpLossless {
                    StudioControlRow("Quality") {
                        Stepper("\(viewModel.webpQuality)", value: $viewModel.webpQuality, in: 10...100, step: 5)
                    }
                }
            }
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

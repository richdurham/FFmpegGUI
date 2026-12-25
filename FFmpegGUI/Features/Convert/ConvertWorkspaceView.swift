import SwiftUI
import UniformTypeIdentifiers
import FFmpegCore

struct ConvertWorkspaceView: View {
    @Bindable var appState: AppState
    @Bindable var viewModel: ConvertViewModel

    @State private var errorAlert: String?

    var body: some View {
        VStack(spacing: 0) {
            StudioWorkspaceCanvas {
                sourceSection

                if !viewModel.warnings.isEmpty {
                    VStack(spacing: StudioTheme.Spacing.sm) {
                        ForEach(viewModel.warnings) { warning in
                            FixBannerView(warning: warning) { action in
                                viewModel.applyFix(action)
                            }
                        }
                    }
                }

                quickGoalsCard
                essentialSettingsCard
                advancedDisclosures
            }

            CommandPreviewBar(
                planResult: viewModel.previewPlan(
                    capabilities: appState.capabilities,
                    preferredDirectory: appState.settings.preferredOutputDirectory,
                    collisionPolicy: appState.settings.collisionPolicy
                ),
                outputLabel: viewModel.isBatchMode ? "Folder:" : "Output:",
                outputPath: viewModel.resolvedOutputPathDisplay(preferredDirectory: appState.settings.preferredOutputDirectory),
                canChooseOutput: !viewModel.sources.isEmpty,
                actionTitle: viewModel.isBatchMode ? "Queue \(viewModel.sources.count) Jobs" : "Queue & Run",
                isActionDisabled: viewModel.sources.isEmpty || !appState.environmentState.isReady,
                showCommand: $appState.showCommandPreview,
                onChooseOutput: chooseOutput,
                onRun: runJobs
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
                ? "Convert one file or drop a whole batch to process together."
                : "Drop more files anytime to add them to this batch.",
            systemImage: Workspace.convert.systemImage,
            allowsMultiple: true,
            isCompact: !viewModel.sources.isEmpty,
            accentColor: Workspace.convert.accentColor,
            supportedFormatsHint: "MP4 · MOV · MKV · WebM · ProRes · MP3 · FLAC · Batch",
            onClear: viewModel.sources.count > 1 ? { viewModel.clearSources() } : nil,
            onSelectBrowse: browseInputs,
            onDropURLs: handleDrop
        )

        if viewModel.isProbing {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Analyzing media streams…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 4)
        }

        if let probeError = viewModel.probeError {
            Text(probeError)
                .font(.caption)
                .foregroundStyle(.red)
                .padding(.horizontal, 4)
        }

        if !viewModel.sources.isEmpty {
            StudioCard {
                VStack(spacing: StudioTheme.Spacing.sm) {
                    ForEach(Array(viewModel.sources.enumerated()), id: \.element.id) { index, source in
                        if index > 0 { Divider() }
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                Image(systemName: source.hasVideo ? "film" : "music.note")
                                    .symbolRenderingMode(.hierarchical)
                                    .foregroundStyle(Workspace.convert.accentColor)
                                Text(source.fileName)
                                    .font(.subheadline.weight(.medium))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                Button {
                                    viewModel.removeSource(source)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .symbolRenderingMode(.hierarchical)
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .help("Remove \(source.fileName)")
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
            title: "What would you like to do?",
            subtitle: "Pick a quick goal, or fine-tune options below.",
            systemImage: "sparkles",
            accentColor: Workspace.convert.accentColor
        ) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 155), spacing: StudioTheme.Spacing.sm + 2)], spacing: StudioTheme.Spacing.sm + 2) {
                StudioQuickGoalButton(
                    title: "Smaller MP4",
                    subtitle: "Everyday sharing",
                    systemImage: "arrow.down.right.and.arrow.up.left",
                    accentColor: Workspace.convert.accentColor,
                    isSelected: !viewModel.container.isAudioOnly
                        && viewModel.container == .mp4
                        && viewModel.videoCodec == .h264
                        && viewModel.qualityInputMode == .crf
                        && viewModel.qualityCRF == 23
                ) {
                    viewModel.selectedPresetID = nil
                    viewModel.container = .mp4
                    viewModel.videoCodec = .h264
                    viewModel.useHardwareAcceleration = true
                    viewModel.qualityInputMode = .crf
                    viewModel.qualityCRF = 23
                }

                StudioQuickGoalButton(
                    title: "Fit Under 8 MB",
                    subtitle: "Discord & quick share",
                    systemImage: "paperplane.fill",
                    accentColor: Workspace.convert.accentColor,
                    isSelected: !viewModel.container.isAudioOnly
                        && viewModel.qualityInputMode == .targetSize
                        && viewModel.targetSizePreset == .discord8MB
                ) {
                    viewModel.selectedPresetID = nil
                    viewModel.container = .mp4
                    viewModel.videoCodec = .h264
                    viewModel.useHardwareAcceleration = true
                    viewModel.qualityInputMode = .targetSize
                    viewModel.targetSizePreset = .discord8MB
                }

                StudioQuickGoalButton(
                    title: "Best Quality",
                    subtitle: "Compact HEVC archive",
                    systemImage: "star.fill",
                    accentColor: Workspace.convert.accentColor,
                    isSelected: !viewModel.container.isAudioOnly
                        && viewModel.container == .mp4
                        && viewModel.videoCodec == .hevc
                        && viewModel.qualityInputMode == .crf
                        && viewModel.qualityCRF == 19
                ) {
                    viewModel.selectedPresetID = nil
                    viewModel.container = .mp4
                    viewModel.videoCodec = .hevc
                    viewModel.useHardwareAcceleration = true
                    viewModel.qualityInputMode = .crf
                    viewModel.qualityCRF = 19
                }

                StudioQuickGoalButton(
                    title: "Audio Only",
                    subtitle: "Save as MP3",
                    systemImage: "waveform",
                    accentColor: Workspace.convert.accentColor,
                    isSelected: viewModel.container == .mp3
                ) {
                    viewModel.selectedPresetID = nil
                    viewModel.container = .mp3
                    viewModel.audioCodec = .mp3
                }
            }

            Divider()

            PresetBar(
                presets: appState.presetStore.presets(for: .convert),
                selectedPresetID: viewModel.selectedPresetID,
                onSelectPreset: { preset in
                    viewModel.applyPreset(preset)
                },
                onSavePreset: { name in
                    let subtitle = "\(viewModel.container.displayName) • \(viewModel.videoCodec.displayName)"
                    appState.presetStore.addUserPreset(
                        name: name,
                        subtitle: subtitle,
                        payload: .convert(viewModel.makePresetSettings())
                    )
                }
            )
        }
    }

    private var essentialSettingsCard: some View {
        StudioCard(
            title: "Output Format & Quality",
            systemImage: "dial.medium",
            accentColor: Workspace.convert.accentColor
        ) {
            StudioControlRow("Output Format") {
                Picker("Output Format", selection: $viewModel.container) {
                    Section("Video") {
                        ForEach(ContainerFormat.videoContainers) { fmt in
                            Text(fmt.displayName).tag(fmt)
                        }
                    }
                    Section("Audio Only") {
                        ForEach(ContainerFormat.audioContainers) { fmt in
                            Text(fmt.displayName).tag(fmt)
                        }
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 240)
                .onChange(of: viewModel.container) { _, newValue in
                    viewModel.selectedPresetID = nil
                    if newValue.isAudioOnly {
                        viewModel.audioCodec = newValue.defaultAudioCodec
                    } else if viewModel.videoCodec == .copy {
                        viewModel.videoCodec = newValue.defaultVideoCodec
                    }
                }
            }

            if !viewModel.container.isAudioOnly && viewModel.videoCodec != .copy {
                Divider()
                rateControlView
            }
        }
    }

    @ViewBuilder
    private var rateControlView: some View {
        switch viewModel.qualityInputMode {
        case .crf:
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Quality")
                        .font(.subheadline)
                    Spacer()
                    Text(qualityLabel)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { Double(48 - viewModel.qualityCRF) },
                        set: { viewModel.qualityCRF = 48 - Int($0.rounded()) }
                    ),
                    in: 14...34,
                    step: 1
                )
                HStack {
                    Text("Smaller File")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("Higher Quality (Archival)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        case .bitrate:
            StudioControlRow("Video Bitrate", caption: "Example: 4M or 1500k") {
                TextField("4M", text: $viewModel.targetVideoBitrate)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 140)
            }
        case .targetSize:
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Target File Size")
                        .font(.subheadline)
                    Spacer()
                    HStack(spacing: 6) {
                        ForEach(TargetSizePreset.allCases) { preset in
                            Button(preset.displayName) {
                                viewModel.targetSizePreset = preset
                            }
                            .buttonStyle(.bordered)
                            .tint(viewModel.targetSizePreset == preset ? Color.accentColor : .secondary)
                            .controlSize(.small)
                        }
                    }
                }
                if viewModel.targetSizePreset == .custom {
                    StudioControlRow("Custom Size (MB)") {
                        TextField("15", value: $viewModel.customTargetSizeMB, format: .number.precision(.fractionLength(0...1)))
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 100)
                    }
                }
                if let calc = viewModel.targetSizeCalculation {
                    Text("Auto-calculated: \(calc.summaryLabel)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Drop a video file to auto-calculate bitrate from its duration.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private var advancedDisclosures: some View {
        VStack(spacing: StudioTheme.Spacing.md) {
            StudioDisclosureCard(
                title: "Video & Audio Details",
                summary: videoAudioSummary,
                systemImage: "cpu",
                accentColor: Workspace.convert.accentColor
            ) {
                if !viewModel.container.isAudioOnly {
                    StudioControlRow("Video Codec") {
                        Picker("Video Codec", selection: $viewModel.videoCodec) {
                            ForEach(VideoCodecOption.allCases) { codec in
                                let available = codec.isAvailable(in: appState.capabilities)
                                Text(available ? codec.displayName : "\(codec.displayName) (Unavailable)")
                                    .tag(codec)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 240)
                    }

                    if viewModel.videoCodec.supportsHardwareAcceleration {
                        StudioControlRow("Apple Silicon Acceleration", caption: "Uses VideoToolbox for fast, cool encodes") {
                            Toggle("", isOn: $viewModel.useHardwareAcceleration)
                                .labelsHidden()
                        }
                    }

                    if viewModel.videoCodec != .copy {
                        StudioControlRow("Rate Control") {
                            Picker("Rate Control", selection: $viewModel.qualityInputMode) {
                                ForEach(ConvertQualityInputMode.allCases) { mode in
                                    Text(mode.rawValue).tag(mode)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .frame(maxWidth: 260)
                        }

                        if !viewModel.useHardwareAcceleration && (viewModel.videoCodec == .h264 || viewModel.videoCodec == .hevc) {
                            StudioControlRow("Encoder Speed Preset") {
                                Picker("Encoder Speed Preset", selection: $viewModel.softwarePreset) {
                                    ForEach(SoftwareEncodingPreset.allCases) { preset in
                                        Text(preset.displayName).tag(preset)
                                    }
                                }
                                .labelsHidden()
                                .frame(maxWidth: 220)
                            }
                        }
                    }

                    Divider()
                }

                StudioControlRow("Audio Codec") {
                    Picker("Audio Codec", selection: $viewModel.audioCodec) {
                        ForEach(AudioCodecOption.allCases) { codec in
                            Text(codec.displayName).tag(codec)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 240)
                }

                if viewModel.audioCodec.supportsBitrate {
                    StudioControlRow("Audio Bitrate", caption: "Example: 192k or 320k") {
                        TextField("192k", text: $viewModel.audioBitrate)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 120)
                    }
                }
            }

            if !viewModel.container.isAudioOnly && viewModel.videoCodec != .copy {
                StudioDisclosureCard(
                    title: "Resize, Crop & Rotate",
                    summary: resizeSummary,
                    systemImage: "crop.rotate",
                    accentColor: Workspace.convert.accentColor
                ) {
                    StudioControlRow("Resize Output") {
                        Toggle("", isOn: $viewModel.resizeEnabled)
                            .labelsHidden()
                    }

                    if viewModel.resizeEnabled {
                        StudioControlRow("Dimensions (px)") {
                            HStack(spacing: 8) {
                                TextField("Width", text: Binding(
                                    get: { viewModel.targetWidthText },
                                    set: { viewModel.updateWidth($0) }
                                ))
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 80)
                                Text("×").foregroundStyle(.secondary)
                                TextField("Height", text: Binding(
                                    get: { viewModel.targetHeightText },
                                    set: { viewModel.updateHeight($0) }
                                ))
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 80)
                                Toggle("Lock", isOn: $viewModel.lockAspectRatio)
                                    .toggleStyle(.checkbox)
                            }
                        }

                        HStack(spacing: 8) {
                            Spacer()
                            Button("4K") { viewModel.applyPresetSize(width: 3840, height: 2160) }
                            Button("1080p") { viewModel.applyPresetSize(width: 1920, height: 1080) }
                            Button("720p") { viewModel.applyPresetSize(width: 1280, height: 720) }
                            Button("480p") { viewModel.applyPresetSize(width: 854, height: 480) }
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

                        StudioControlRow("Scaling Filter") {
                            Picker("Scaling Filter", selection: $viewModel.scaleAlgorithm) {
                                ForEach(ScaleAlgorithm.allCases) { alg in
                                    Text(alg.displayName).tag(alg)
                                }
                            }
                            .labelsHidden()
                            .frame(maxWidth: 220)
                        }
                    } else {
                        StudioControlRow("Odd Dimension Handling") {
                            Picker("Odd Dimension Handling", selection: $viewModel.oddDimensionFix) {
                                ForEach(OddDimensionFix.allCases) { fix in
                                    Text(fix.displayName).tag(fix)
                                }
                            }
                            .labelsHidden()
                            .frame(maxWidth: 240)
                        }
                    }

                    Divider()

                    StudioControlRow("Rotate / Flip") {
                        Picker("Rotate / Flip", selection: $viewModel.transform) {
                            ForEach(VideoTransform.allCases) { tf in
                                Text(tf.displayName).tag(tf)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 220)
                    }

                    StudioControlRow("Frame Rate Override", caption: "Optional, e.g. 30 or 60") {
                        TextField("Original", text: $viewModel.frameRateText)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 110)
                    }
                }
            }

            StudioDisclosureCard(
                title: "Output Naming & Advanced Flags",
                summary: viewModel.filenameTemplate,
                systemImage: "textformat",
                accentColor: Workspace.convert.accentColor
            ) {
                FilenameTemplateField(
                    template: $viewModel.filenameTemplate,
                    previewFilename: viewModel.batchFilenamePreview
                )

                if viewModel.container.supportsFastStart {
                    Divider()
                    StudioControlRow("Web FastStart (+faststart)", caption: "Lets videos begin playing immediately in browsers") {
                        Toggle("", isOn: $viewModel.fastStart)
                            .labelsHidden()
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    Text("Custom Extra FFmpeg Flags")
                        .font(.subheadline)
                    TextField("e.g. -tune film -metadata title=\"Demo\"", text: $viewModel.customExtraArgs)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.body, design: .monospaced))
                }
            }
        }
    }

    private var videoAudioSummary: String {
        if viewModel.container.isAudioOnly {
            return "Audio: \(viewModel.audioCodec.displayName)"
        }
        let accel = viewModel.videoCodec.supportsHardwareAcceleration
            ? (viewModel.useHardwareAcceleration ? "Hardware" : "Software")
            : "Standard"
        return "\(viewModel.videoCodec.displayName) · \(accel) · \(viewModel.audioCodec.displayName)"
    }

    private var resizeSummary: String {
        var parts: [String] = []
        if viewModel.resizeEnabled && !viewModel.targetWidthText.isEmpty && !viewModel.targetHeightText.isEmpty {
            parts.append("\(viewModel.targetWidthText)×\(viewModel.targetHeightText) · \(viewModel.fitMode.displayName)")
        } else {
            parts.append("Original size")
        }
        if viewModel.transform != .none {
            parts.append(viewModel.transform.displayName)
        }
        if !viewModel.frameRateText.isEmpty {
            parts.append("\(viewModel.frameRateText) fps")
        }
        return parts.joined(separator: " · ")
    }

    private var qualityLabel: String {
        switch viewModel.qualityCRF {
        case ...17: return "Archival (CRF \(viewModel.qualityCRF))"
        case 18...21: return "High (CRF \(viewModel.qualityCRF))"
        case 22...25: return "Balanced (CRF \(viewModel.qualityCRF))"
        default: return "Compact (CRF \(viewModel.qualityCRF))"
        }
    }

    private func browseInputs() {
        let urls = FilePanelHelper.pickFiles(
            allowsMultipleSelection: true,
            allowedContentTypes: [.audiovisualContent, .movie, .audio],
            title: "Select Media Files"
        )
        handleDrop(urls)
    }

    private func handleDrop(_ urls: [URL]) {
        Task {
            await viewModel.loadURLs(urls, ffprobeURL: appState.ffprobeURL)
        }
    }

    private func chooseOutput() {
        if viewModel.isBatchMode {
            if let folder = FilePanelHelper.pickFolder(title: "Choose Batch Output Folder") {
                viewModel.batchOutputFolderURL = folder
            }
        } else if let suggested = viewModel.resolvedSingleOutputURL(preferredDirectory: appState.settings.preferredOutputDirectory) {
            let extType = UTType(filenameExtension: viewModel.container.rawValue) ?? .movie
            if let chosen = FilePanelHelper.saveFile(
                defaultName: suggested.lastPathComponent,
                directoryURL: suggested.deletingLastPathComponent(),
                allowedContentTypes: [extType]
            ) {
                viewModel.customOutputURL = chosen
            }
        }
    }

    private func runJobs() {
        do {
            try viewModel.enqueueJobs(appState: appState)
        } catch {
            errorAlert = error.localizedDescription
        }
    }
}

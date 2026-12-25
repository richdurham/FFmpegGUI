import SwiftUI
import UniformTypeIdentifiers
import FFmpegCore

struct ConvertWorkspaceView: View {
    @Bindable var appState: AppState
    @Bindable var viewModel: ConvertViewModel

    @State private var errorAlert: String?

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    DropZoneView(
                        title: viewModel.sources.isEmpty ? "Drop Video or Audio Files" : "\(viewModel.sources.count) File(s) Ready",
                        subtitle: "Supports single conversion or multi-file batch queue",
                        systemImage: "arrow.triangle.2.circlepath",
                        allowsMultiple: true,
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
                    }

                    if let probeError = viewModel.probeError {
                        Text(probeError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    ForEach(viewModel.sources) { source in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Image(systemName: source.hasVideo ? "film" : "music.note")
                                    .foregroundStyle(.secondary)
                                Text(source.fileName)
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                                Button {
                                    viewModel.removeSource(source)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            MediaBadgeBar(media: source)
                        }
                        .padding(.vertical, 2)
                    }

                    if viewModel.sources.count > 1 {
                        Button("Clear All Files", role: .destructive) {
                            viewModel.clearSources()
                        }
                        .font(.caption)
                    }
                } header: {
                    Text("Source")
                }

                if !viewModel.warnings.isEmpty {
                    Section {
                        ForEach(viewModel.warnings) { warning in
                            FixBannerView(warning: warning) { action in
                                viewModel.applyFix(action)
                            }
                        }
                    }
                }

                Section {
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
                } header: {
                    Text("Preset")
                }

                Section("Format & Video") {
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
                    .onChange(of: viewModel.container) { _, newValue in
                        viewModel.selectedPresetID = nil
                        if newValue.isAudioOnly {
                            viewModel.audioCodec = newValue.defaultAudioCodec
                        } else if viewModel.videoCodec == .copy {
                            viewModel.videoCodec = newValue.defaultVideoCodec
                        }
                    }

                    if !viewModel.container.isAudioOnly {
                        Picker("Video Codec", selection: $viewModel.videoCodec) {
                            ForEach(VideoCodecOption.allCases) { codec in
                                let available = codec.isAvailable(in: appState.capabilities)
                                Text(available ? codec.displayName : "\(codec.displayName) (Unavailable)")
                                    .tag(codec)
                            }
                        }

                        if viewModel.videoCodec.supportsHardwareAcceleration {
                            Toggle("Use Apple Silicon VideoToolbox Acceleration", isOn: $viewModel.useHardwareAcceleration)
                        }

                        if viewModel.videoCodec != .copy {
                            Picker("Rate Control", selection: $viewModel.qualityInputMode) {
                                ForEach(ConvertQualityInputMode.allCases) { mode in
                                    Text(mode.rawValue).tag(mode)
                                }
                            }
                            .pickerStyle(.segmented)

                            switch viewModel.qualityInputMode {
                            case .crf:
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text("Quality")
                                        Spacer()
                                        Text(qualityLabel)
                                            .font(.caption)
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
                                TextField("Video Bitrate (e.g. 4M, 1500k)", text: $viewModel.targetVideoBitrate)
                            case .targetSize:
                                VStack(alignment: .leading, spacing: 8) {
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
                                    if viewModel.targetSizePreset == .custom {
                                        HStack {
                                            Text("Target Size (MB)")
                                            TextField("15", value: $viewModel.customTargetSizeMB, format: .number.precision(.fractionLength(0...1)))
                                                .frame(width: 80)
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

                            if !viewModel.useHardwareAcceleration && (viewModel.videoCodec == .h264 || viewModel.videoCodec == .hevc) {
                                Picker("Encoder Speed Preset", selection: $viewModel.softwarePreset) {
                                    ForEach(SoftwareEncodingPreset.allCases) { preset in
                                        Text(preset.displayName).tag(preset)
                                    }
                                }
                            }
                        }
                    }
                }

                Section("Audio") {
                    Picker("Audio Codec", selection: $viewModel.audioCodec) {
                        ForEach(AudioCodecOption.allCases) { codec in
                            Text(codec.displayName).tag(codec)
                        }
                    }

                    if viewModel.audioCodec.supportsBitrate {
                        TextField("Audio Bitrate (e.g. 192k, 320k)", text: $viewModel.audioBitrate)
                    }
                }

                if !viewModel.container.isAudioOnly && viewModel.videoCodec != .copy {
                    Section("Resize, Transform & Framing") {
                        Toggle("Resize Output", isOn: $viewModel.resizeEnabled)

                        if viewModel.resizeEnabled {
                            HStack {
                                TextField("Width", text: Binding(
                                    get: { viewModel.targetWidthText },
                                    set: { viewModel.updateWidth($0) }
                                ))
                                .frame(width: 90)
                                Text("×")
                                TextField("Height", text: Binding(
                                    get: { viewModel.targetHeightText },
                                    set: { viewModel.updateHeight($0) }
                                ))
                                .frame(width: 90)
                                Toggle("Lock Aspect", isOn: $viewModel.lockAspectRatio)
                            }

                            HStack(spacing: 8) {
                                Button("4K") { viewModel.applyPresetSize(width: 3840, height: 2160) }
                                Button("1080p") { viewModel.applyPresetSize(width: 1920, height: 1080) }
                                Button("720p") { viewModel.applyPresetSize(width: 1280, height: 720) }
                                Button("480p") { viewModel.applyPresetSize(width: 854, height: 480) }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Picker("Fit Mode", selection: $viewModel.fitMode) {
                                ForEach(ResizeFitMode.allCases) { mode in
                                    Text(mode.displayName).tag(mode)
                                }
                            }

                            Picker("Scaling Filter", selection: $viewModel.scaleAlgorithm) {
                                ForEach(ScaleAlgorithm.allCases) { alg in
                                    Text(alg.displayName).tag(alg)
                                }
                            }
                        } else {
                            Picker("Odd Dimension Handling", selection: $viewModel.oddDimensionFix) {
                                ForEach(OddDimensionFix.allCases) { fix in
                                    Text(fix.displayName).tag(fix)
                                }
                            }
                        }

                        Picker("Rotate / Flip", selection: $viewModel.transform) {
                            ForEach(VideoTransform.allCases) { tf in
                                Text(tf.displayName).tag(tf)
                            }
                        }

                        TextField("Override Frame Rate (optional, e.g. 30)", text: $viewModel.frameRateText)
                    }
                }

                Section("Output Naming") {
                    FilenameTemplateField(
                        template: $viewModel.filenameTemplate,
                        previewFilename: viewModel.batchFilenamePreview
                    )
                }

                DisclosureGroup("Advanced & Custom FFmpeg Flags") {
                    if viewModel.container.supportsFastStart {
                        Toggle("Web FastStart (+faststart)", isOn: $viewModel.fastStart)
                    }
                    TextField("Extra arguments (e.g. -tune film -metadata title=\"Demo\")", text: $viewModel.customExtraArgs)
                        .font(.system(.body, design: .monospaced))
                }
            }
            .formStyle(.grouped)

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
                onChooseOutput: chooseOutput,
                onRun: runJobs
            )
        }
        .navigationTitle("Convert & Compress")
        .alert("Could Not Queue Job", isPresented: Binding(
            get: { errorAlert != nil },
            set: { if !$0 { errorAlert = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorAlert ?? "")
        }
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

import SwiftUI
import UniformTypeIdentifiers
import FFmpegCore

struct ImageSequenceWorkspaceView: View {
    @Bindable var appState: AppState
    @Bindable var viewModel: ImageSequenceViewModel
    @State private var errorAlert: String?

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    Picker("Direction", selection: $viewModel.direction) {
                        ForEach(ImageSequenceDirection.allCases) { dir in
                            Text(dir.rawValue).tag(dir)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                if viewModel.direction == .imagesToVideo {
                    imagesToVideoSections
                } else {
                    videoToImagesSections
                }
            }
            .formStyle(.grouped)

            CommandPreviewBar(
                planResult: viewModel.previewPlan(
                    capabilities: appState.capabilities,
                    preferredDirectory: appState.settings.preferredOutputDirectory,
                    collisionPolicy: appState.settings.collisionPolicy
                ),
                outputLabel: viewModel.direction == .imagesToVideo ? "Output:" : "Folder:",
                outputPath: currentOutputPath,
                canChooseOutput: canRun,
                actionTitle: viewModel.direction == .imagesToVideo ? "Queue & Create Video" : "Queue & Extract Frames",
                isActionDisabled: !canRun || !appState.environmentState.isReady,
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
        .navigationTitle("Image Sequence ↔ Video")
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
    private var imagesToVideoSections: some View {
        Section("Image Source") {
            DropZoneView(
                title: viewModel.imageAnalysis == nil ? "Drop an Image Folder or Multiple Images" : "\(viewModel.imageAnalysis?.totalImages ?? 0) Images Ready (\(viewModel.sourceLabel))",
                subtitle: "Natural numeric ordering (frame_2 before frame_10) with real ImageIO inspection",
                systemImage: "photo.stack",
                allowsMultiple: true,
                acceptsFolders: true,
                onSelectBrowse: browseImagesOrFolder,
                onDropURLs: { urls in
                    Task { await viewModel.loadImageInputs(urls) }
                }
            )

            if viewModel.isProbingImages {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Inspecting image headers…").font(.caption).foregroundStyle(.secondary)
                }
            }

            if let err = viewModel.imageProbeError {
                Text(err).font(.caption).foregroundStyle(.red)
            }

            if let analysis = viewModel.imageAnalysis {
                MediaBadgeBar(chips: [
                    "\(viewModel.includedEntries.count)/\(analysis.totalImages) included",
                    "Primary: \(analysis.mostCommonDimension.resolutionLabel)",
                    analysis.hasAlpha ? "Alpha Channel" : "Opaque"
                ])

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Frame Preview Strip")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        if !viewModel.excludedImageIDs.isEmpty {
                            Button("Include All") {
                                viewModel.includeAllFrames()
                            }
                            .buttonStyle(.borderless)
                            .font(.caption)
                        }
                        if analysis.hasAnyOddDimensions {
                            Button("Exclude Odd-Sized") {
                                viewModel.excludeOddSizedFrames()
                            }
                            .buttonStyle(.borderless)
                            .font(.caption)
                        }
                    }

                    ScrollView(.horizontal, showsIndicators: true) {
                        LazyHStack(spacing: 8) {
                            ForEach(Array(analysis.entries.enumerated()), id: \.element.id) { idx, entry in
                                let isExcluded = viewModel.excludedImageIDs.contains(entry.id)
                                Button {
                                    viewModel.toggleFrameExclusion(entry)
                                } label: {
                                    VStack(spacing: 3) {
                                        ZStack(alignment: .topTrailing) {
                                            Group {
                                                if let img = viewModel.thumbnails[entry.id] {
                                                    Image(nsImage: img)
                                                        .resizable()
                                                        .aspectRatio(contentMode: .fill)
                                                } else {
                                                    Color.secondary.opacity(0.14)
                                                }
                                            }
                                            .frame(width: 84, height: 56)
                                            .clipShape(RoundedRectangle(cornerRadius: 6))
                                            .opacity(isExcluded ? 0.28 : 1.0)

                                            Image(systemName: isExcluded ? "circle" : "checkmark.circle.fill")
                                                .font(.caption)
                                                .foregroundStyle(isExcluded ? Color.secondary : Color.accentColor)
                                                .background(Circle().fill(Color.black.opacity(0.55)))
                                                .padding(3)
                                        }

                                        Text("#\(idx + 1) • \(entry.resolutionLabel)")
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(isExcluded ? .tertiary : .secondary)
                                            .lineLimit(1)
                                    }
                                    .frame(width: 88)
                                }
                                .buttonStyle(.plain)
                                .help(isExcluded ? "Click to include \(entry.url.lastPathComponent)" : "Click to exclude \(entry.url.lastPathComponent)")
                                .task(id: entry.id) {
                                    await viewModel.loadThumbnailIfNeeded(for: entry)
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }

        if !viewModel.imageSequenceWarnings.isEmpty {
            Section("Dimension Warnings") {
                ForEach(viewModel.imageSequenceWarnings) { warning in
                    FixBannerView(warning: warning) { action in
                        viewModel.applyFix(action)
                    }
                }
            }
        }

        Section("Preset") {
            PresetBar(
                presets: appState.presetStore.presets(for: .imageToVideo),
                selectedPresetID: viewModel.selectedPresetID,
                onSelectPreset: { viewModel.applyPreset($0) },
                onSavePreset: { name in
                    appState.presetStore.addUserPreset(
                        name: name,
                        subtitle: viewModel.videoCodec.displayName,
                        payload: .imageToVideo(ImageToVideoPresetSettings(
                            timingMode: viewModel.timingMode,
                            frameRate: viewModel.frameRate,
                            secondsPerImage: viewModel.secondsPerImage,
                            videoCodec: viewModel.videoCodec,
                            useHardwareAcceleration: viewModel.useHardwareAcceleration,
                            qualityCRF: viewModel.qualityCRF
                        ))
                    )
                }
            )
        }

        Section("Timing & Sequence Options") {
            Picker("Timing Mode", selection: $viewModel.timingMode) {
                ForEach(ImageTimingMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }

            if viewModel.timingMode == .fixedFPS {
                HStack {
                    Text("Frame Rate (fps)")
                    Spacer()
                    TextField("24", value: $viewModel.frameRate, format: .number.precision(.fractionLength(0...2)))
                        .frame(width: 70)
                    Button("12") { viewModel.frameRate = 12 }
                    Button("24") { viewModel.frameRate = 24 }
                    Button("30") { viewModel.frameRate = 30 }
                    Button("60") { viewModel.frameRate = 60 }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            } else {
                TextField("Seconds per Image", value: $viewModel.secondsPerImage, format: .number.precision(.fractionLength(1...2)))
            }

            Toggle("Reverse Sequence", isOn: $viewModel.reverseOrder)
            Toggle("Ping-Pong Loop (Forward then Back)", isOn: $viewModel.pingPong)

            if !viewModel.includedEntries.isEmpty {
                LabeledContent("Estimated Output") {
                    Text(viewModel.estimatedOutputDurationText)
                        .font(.caption.monospacedDigit().weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
        }

        Section("Codec, Framing & Audio") {
            Picker("Video Codec", selection: $viewModel.videoCodec) {
                ForEach(VideoCodecOption.allCases.filter { $0 != .copy }) { codec in
                    Text(codec.displayName).tag(codec)
                }
            }

            if viewModel.videoCodec.supportsHardwareAcceleration {
                Toggle("Use Apple Silicon VideoToolbox", isOn: $viewModel.useHardwareAcceleration)
            }

            Toggle("Standardize / Resize Frame Dimensions", isOn: $viewModel.normalizeSize)
            if viewModel.normalizeSize {
                HStack {
                    TextField("Width", text: $viewModel.targetWidthText).frame(width: 80)
                    Text("×")
                    TextField("Height", text: $viewModel.targetHeightText).frame(width: 80)
                    Spacer()
                }
                Picker("Fit Mode", selection: $viewModel.fitMode) {
                    ForEach(ResizeFitMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
            } else {
                Picker("Odd Dimension Fix", selection: $viewModel.oddDimensionFix) {
                    ForEach(OddDimensionFix.allCases) { fix in
                        Text(fix.displayName).tag(fix)
                    }
                }
            }

            HStack {
                Text("Background Audio:")
                Spacer()
                Text(viewModel.backgroundAudioURL?.lastPathComponent ?? "None")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if viewModel.backgroundAudioURL != nil {
                    Button("Clear") { viewModel.backgroundAudioURL = nil }
                        .controlSize(.small)
                }
                Button("Choose Audio…") {
                    if let url = FilePanelHelper.pickFiles(allowedContentTypes: [.audio], title: "Select Background Audio").first {
                        viewModel.backgroundAudioURL = url
                    }
                }
                .controlSize(.small)
            }
            if viewModel.backgroundAudioURL != nil {
                Toggle("Stop at shorter of video or audio (-shortest)", isOn: $viewModel.matchShortestToAudio)
            }
        }
    }

    @ViewBuilder
    private var videoToImagesSections: some View {
        Section("Source Video") {
            DropZoneView(
                title: viewModel.sourceVideo?.fileName ?? "Drop Video to Extract Frames",
                subtitle: "Export every frame, fixed FPS, every Nth frame, or an exact still count",
                systemImage: "film",
                allowsMultiple: false,
                onSelectBrowse: {
                    if let url = FilePanelHelper.pickFiles(allowedContentTypes: [.movie, .audiovisualContent], title: "Select Video").first {
                        Task { await viewModel.loadSourceVideo(url, ffprobeURL: appState.ffprobeURL) }
                    }
                },
                onDropURLs: { urls in
                    if let url = urls.first {
                        Task { await viewModel.loadSourceVideo(url, ffprobeURL: appState.ffprobeURL) }
                    }
                }
            )

            if let info = viewModel.sourceVideo {
                MediaBadgeBar(media: info)
            }
            if let err = viewModel.videoProbeError {
                Text(err).font(.caption).foregroundStyle(.red)
            }
        }

        if !viewModel.videoToFramesWarnings.isEmpty {
            Section("Output Estimate Notice") {
                ForEach(viewModel.videoToFramesWarnings) { warning in
                    FixBannerView(warning: warning) { action in
                        viewModel.applyFix(action)
                    }
                }
            }
        }

        Section("Frame Sampling & Output") {
            Picker("Sampling Mode", selection: $viewModel.extractMode) {
                ForEach(FrameExtractMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }

            switch viewModel.extractMode {
            case .everyFrame:
                EmptyView()
            case .fixedFPS:
                TextField("Frames per Second", value: $viewModel.extractFPS, format: .number.precision(.fractionLength(0...2)))
            case .everyNthFrame:
                Stepper("Every \(viewModel.everyNthFrame) frames", value: $viewModel.everyNthFrame, in: 2...500)
            case .exactCount:
                Stepper("Total frames: \(viewModel.exactFrameCount)", value: $viewModel.exactFrameCount, in: 1...500)
            }

            if let count = viewModel.estimatedExtractedFrames {
                HStack {
                    Text("Estimated Output")
                    Spacer()
                    Text("~\(count) image files")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Picker("Image Format", selection: $viewModel.imageFormat) {
                ForEach(ImageOutputFormat.allCases) { fmt in
                    Text(fmt.displayName).tag(fmt)
                }
            }

            if viewModel.imageFormat == .jpg {
                Stepper("JPEG Quality (1 = Best, 31 = Smallest): \(viewModel.jpegQuality)", value: $viewModel.jpegQuality, in: 1...31)
            }

            TextField("Filename Prefix", text: $viewModel.filenamePrefix)
            TextField("Resize Width (optional, px)", text: $viewModel.resizeWidthText)

            HStack {
                TextField("Start Time (optional, e.g. 00:00:05)", text: $viewModel.customStartText)
                TextField("End Time (optional)", text: $viewModel.customEndText)
            }
        }
    }

    private var currentOutputPath: String {
        switch viewModel.direction {
        case .imagesToVideo:
            return viewModel.resolvedVideoOutputURL(preferredDirectory: appState.settings.preferredOutputDirectory)?.path ?? ""
        case .videoToImages:
            return viewModel.resolvedFramesFolderURL(preferredDirectory: appState.settings.preferredOutputDirectory)?.path ?? ""
        }
    }

    private var canRun: Bool {
        switch viewModel.direction {
        case .imagesToVideo:
            return !viewModel.includedEntries.isEmpty
        case .videoToImages:
            return viewModel.sourceVideo != nil
        }
    }

    private func browseImagesOrFolder() {
        let urls = FilePanelHelper.pickFiles(
            allowsMultipleSelection: true,
            canChooseDirectories: true,
            canChooseFiles: true,
            allowedContentTypes: [.image, .folder],
            title: "Select Image Folder or Image Files"
        )
        Task { await viewModel.loadImageInputs(urls) }
    }

    private func chooseOutput() {
        switch viewModel.direction {
        case .imagesToVideo:
            guard let suggested = viewModel.resolvedVideoOutputURL(preferredDirectory: appState.settings.preferredOutputDirectory) else { return }
            let extType = UTType(filenameExtension: suggested.pathExtension) ?? .movie
            if let chosen = FilePanelHelper.saveFile(
                defaultName: suggested.lastPathComponent,
                directoryURL: suggested.deletingLastPathComponent(),
                allowedContentTypes: [extType]
            ) {
                viewModel.customVideoOutputURL = chosen
            }
        case .videoToImages:
            if let folder = FilePanelHelper.pickFolder(title: "Choose Destination Folder for Frames") {
                viewModel.customFramesOutputFolderURL = folder
            }
        }
    }
}

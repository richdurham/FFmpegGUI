import SwiftUI
import UniformTypeIdentifiers
import FFmpegCore

struct ImageSequenceWorkspaceView: View {
    @Bindable var appState: AppState
    @Bindable var viewModel: ImageSequenceViewModel
    @State private var errorAlert: String?

    var body: some View {
        VStack(spacing: 0) {
            StudioWorkspaceCanvas {
                directionSwitcher

                if viewModel.direction == .imagesToVideo {
                    imagesToVideoSections
                } else {
                    videoToImagesSections
                }
            }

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
        .alert("Could Not Queue Job", isPresented: Binding(
            get: { errorAlert != nil },
            set: { if !$0 { errorAlert = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorAlert ?? "")
        }
    }

    private var directionSwitcher: some View {
        Picker("Direction", selection: $viewModel.direction) {
            ForEach(ImageSequenceDirection.allCases) { dir in
                Text(dir.rawValue).tag(dir)
            }
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .frame(maxWidth: 420)
        .frame(maxWidth: .infinity, alignment: .center)
    }

    @ViewBuilder
    private var imagesToVideoSections: some View {
        DropZoneView(
            title: viewModel.imageAnalysis == nil ? "Drop an Image Folder or Multiple Images" : "\(viewModel.imageAnalysis?.totalImages ?? 0) Images Ready (\(viewModel.sourceLabel))",
            subtitle: viewModel.imageAnalysis == nil
                ? "Automatically sorts frame_2 before frame_10 and checks sizes with ImageIO."
                : "Click any thumbnail below to exclude or re-include a frame.",
            systemImage: Workspace.imageSequence.systemImage,
            allowsMultiple: true,
            acceptsFolders: true,
            isCompact: viewModel.imageAnalysis != nil,
            accentColor: Workspace.imageSequence.accentColor,
            supportedFormatsHint: "PNG · JPG · TIFF · WebP · Folders",
            onSelectBrowse: browseImagesOrFolder,
            onDropURLs: { urls in
                Task { await viewModel.loadImageInputs(urls) }
            }
        )

        if viewModel.isProbingImages {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Inspecting image headers…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 4)
        }

        if let err = viewModel.imageProbeError {
            Text(err)
                .font(.caption)
                .foregroundStyle(.red)
                .padding(.horizontal, 4)
        }

        if let analysis = viewModel.imageAnalysis {
            frameStripCard(analysis: analysis)
        }

        if !viewModel.imageSequenceWarnings.isEmpty {
            VStack(spacing: StudioTheme.Spacing.sm) {
                ForEach(viewModel.imageSequenceWarnings) { warning in
                    FixBannerView(warning: warning) { action in
                        viewModel.applyFix(action)
                    }
                }
            }
        }

        timingCard
        codecFramingDisclosure
    }

    private func frameStripCard(analysis: ImageSequenceAnalysis) -> some View {
        StudioCard(
            title: "Frame Preview Strip",
            subtitle: "\(viewModel.includedEntries.count) of \(analysis.totalImages) included · Primary: \(analysis.mostCommonDimension.resolutionLabel)\(analysis.hasAlpha ? " · Alpha" : "")",
            systemImage: "photo.on.rectangle.angled",
            accentColor: Workspace.imageSequence.accentColor,
            trailing: {
                HStack(spacing: 8) {
                    if !viewModel.excludedImageIDs.isEmpty {
                        Button("Include All") {
                            viewModel.includeAllFrames()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                    if analysis.hasAnyOddDimensions {
                        Button("Exclude Odd-Sized") {
                            viewModel.excludeOddSizedFrames()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }
            }
        ) {
            ScrollView(.horizontal, showsIndicators: true) {
                LazyHStack(spacing: 8) {
                    ForEach(Array(analysis.entries.enumerated()), id: \.element.id) { idx, entry in
                        let isExcluded = viewModel.excludedImageIDs.contains(entry.id)
                        Button {
                            viewModel.toggleFrameExclusion(entry)
                        } label: {
                            VStack(spacing: 4) {
                                ZStack(alignment: .topTrailing) {
                                    Group {
                                        if let img = viewModel.thumbnails[entry.id] {
                                            Image(nsImage: img)
                                                .resizable()
                                                .aspectRatio(contentMode: .fill)
                                        } else {
                                            StudioTheme.subtleSurface
                                        }
                                    }
                                    .frame(width: 88, height: 58)
                                    .clipShape(RoundedRectangle(cornerRadius: StudioTheme.Radius.chip, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: StudioTheme.Radius.chip, style: .continuous)
                                            .strokeBorder(StudioTheme.hairlineBorder, lineWidth: 1)
                                    )
                                    .opacity(isExcluded ? 0.28 : 1.0)

                                    Image(systemName: isExcluded ? "circle" : "checkmark.circle.fill")
                                        .font(.caption)
                                        .foregroundStyle(isExcluded ? Color.secondary : Workspace.imageSequence.accentColor)
                                        .background(Circle().fill(Color.black.opacity(0.55)))
                                        .padding(4)
                                }

                                Text("#\(idx + 1) · \(entry.resolutionLabel)")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(isExcluded ? .tertiary : .secondary)
                                    .lineLimit(1)
                            }
                            .frame(width: 92)
                        }
                        .buttonStyle(.plain)
                        .help(isExcluded ? "Click to include \(entry.url.lastPathComponent)" : "Click to exclude \(entry.url.lastPathComponent)")
                        .accessibilityLabel("Frame \(idx + 1), \(entry.resolutionLabel), \(isExcluded ? "excluded" : "included")")
                        .task(id: entry.id) {
                            await viewModel.loadThumbnailIfNeeded(for: entry)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var timingCard: some View {
        StudioCard(
            title: "Timing & Playback",
            systemImage: "speedometer",
            accentColor: Workspace.imageSequence.accentColor,
            trailing: {
                if !viewModel.includedEntries.isEmpty {
                    Text(viewModel.estimatedOutputDurationText)
                        .font(.caption.monospacedDigit().weight(.medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(StudioTheme.subtleSurface, in: Capsule())
                        .foregroundStyle(.secondary)
                }
            }
        ) {
            StudioControlRow("Timing Mode") {
                Picker("Timing Mode", selection: $viewModel.timingMode) {
                    ForEach(ImageTimingMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 240)
            }

            if viewModel.timingMode == .fixedFPS {
                StudioControlRow("Frame Rate (fps)") {
                    HStack(spacing: 6) {
                        TextField("24", value: $viewModel.frameRate, format: .number.precision(.fractionLength(0...2)))
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 64)
                        Button("12") { viewModel.frameRate = 12 }
                        Button("24") { viewModel.frameRate = 24 }
                        Button("30") { viewModel.frameRate = 30 }
                        Button("60") { viewModel.frameRate = 60 }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            } else {
                StudioControlRow("Seconds per Image") {
                    TextField("1.0", value: $viewModel.secondsPerImage, format: .number.precision(.fractionLength(1...2)))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 80)
                }
            }

            Divider()

            StudioControlRow("Reverse Sequence") {
                Toggle("", isOn: $viewModel.reverseOrder)
                    .labelsHidden()
            }

            StudioControlRow("Ping-Pong Loop", caption: "Plays forward, then smoothly reverses back") {
                Toggle("", isOn: $viewModel.pingPong)
                    .labelsHidden()
            }
        }
    }

    private var codecFramingDisclosure: some View {
        StudioDisclosureCard(
            title: "Codec, Framing, Presets & Audio",
            summary: "\(viewModel.videoCodec.displayName)\(viewModel.normalizeSize ? " · \(viewModel.targetWidthText)×\(viewModel.targetHeightText)" : "")\(viewModel.backgroundAudioURL != nil ? " · + Audio" : "")",
            systemImage: "slider.horizontal.3",
            accentColor: Workspace.imageSequence.accentColor
        ) {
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

            Divider()

            StudioControlRow("Video Codec") {
                Picker("Video Codec", selection: $viewModel.videoCodec) {
                    ForEach(VideoCodecOption.allCases.filter { $0 != .copy }) { codec in
                        Text(codec.displayName).tag(codec)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 220)
            }

            if viewModel.videoCodec.supportsHardwareAcceleration {
                StudioControlRow("Apple Silicon VideoToolbox") {
                    Toggle("", isOn: $viewModel.useHardwareAcceleration)
                        .labelsHidden()
                }
            }

            Divider()

            StudioControlRow("Standardize Frame Dimensions") {
                Toggle("", isOn: $viewModel.normalizeSize)
                    .labelsHidden()
            }

            if viewModel.normalizeSize {
                StudioControlRow("Dimensions (px)") {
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
                StudioControlRow("Fit Mode") {
                    Picker("Fit Mode", selection: $viewModel.fitMode) {
                        ForEach(ResizeFitMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 220)
                }
            } else {
                StudioControlRow("Odd Dimension Fix") {
                    Picker("Odd Dimension Fix", selection: $viewModel.oddDimensionFix) {
                        ForEach(OddDimensionFix.allCases) { fix in
                            Text(fix.displayName).tag(fix)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 220)
                }
            }

            Divider()

            StudioControlRow("Background Audio", caption: viewModel.backgroundAudioURL?.lastPathComponent ?? "Optional soundtrack") {
                HStack(spacing: 6) {
                    if viewModel.backgroundAudioURL != nil {
                        Button("Clear") { viewModel.backgroundAudioURL = nil }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                    Button("Choose Audio…") {
                        if let url = FilePanelHelper.pickFiles(allowedContentTypes: [.audio], title: "Select Background Audio").first {
                            viewModel.backgroundAudioURL = url
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            if viewModel.backgroundAudioURL != nil {
                StudioControlRow("Stop at shorter track (-shortest)") {
                    Toggle("", isOn: $viewModel.matchShortestToAudio)
                        .labelsHidden()
                }
            }
        }
    }

    @ViewBuilder
    private var videoToImagesSections: some View {
        DropZoneView(
            title: viewModel.sourceVideo?.fileName ?? "Drop a Video to Extract Frames",
            subtitle: viewModel.sourceVideo == nil
                ? "Export every frame, fixed FPS, every Nth frame, or an exact still count."
                : "Choose your sampling rate and image format below.",
            systemImage: "film",
            allowsMultiple: false,
            isCompact: viewModel.sourceVideo != nil,
            accentColor: Workspace.imageSequence.accentColor,
            supportedFormatsHint: "MP4 · MOV · MKV · WebM",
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
                .padding(.horizontal, 4)
        }
        if let err = viewModel.videoProbeError {
            Text(err)
                .font(.caption)
                .foregroundStyle(.red)
                .padding(.horizontal, 4)
        }

        if !viewModel.videoToFramesWarnings.isEmpty {
            VStack(spacing: StudioTheme.Spacing.sm) {
                ForEach(viewModel.videoToFramesWarnings) { warning in
                    FixBannerView(warning: warning) { action in
                        viewModel.applyFix(action)
                    }
                }
            }
        }

        StudioCard(
            title: "Frame Sampling & Format",
            systemImage: "camera.aperture",
            accentColor: Workspace.imageSequence.accentColor,
            trailing: {
                if let count = viewModel.estimatedExtractedFrames {
                    Text("~\(count) images")
                        .font(.caption.monospacedDigit().weight(.medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(StudioTheme.subtleSurface, in: Capsule())
                        .foregroundStyle(.secondary)
                }
            }
        ) {
            StudioControlRow("Sampling Mode") {
                Picker("Sampling Mode", selection: $viewModel.extractMode) {
                    ForEach(FrameExtractMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 220)
            }

            switch viewModel.extractMode {
            case .everyFrame:
                EmptyView()
            case .fixedFPS:
                StudioControlRow("Frames per Second") {
                    TextField("1", value: $viewModel.extractFPS, format: .number.precision(.fractionLength(0...2)))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 80)
                }
            case .everyNthFrame:
                StudioControlRow("Interval") {
                    Stepper("Every \(viewModel.everyNthFrame) frames", value: $viewModel.everyNthFrame, in: 2...500)
                }
            case .exactCount:
                StudioControlRow("Still Count") {
                    Stepper("Total frames: \(viewModel.exactFrameCount)", value: $viewModel.exactFrameCount, in: 1...500)
                }
            }

            Divider()

            StudioControlRow("Image Format") {
                Picker("Image Format", selection: $viewModel.imageFormat) {
                    ForEach(ImageOutputFormat.allCases) { fmt in
                        Text(fmt.displayName).tag(fmt)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 180)
            }

            if viewModel.imageFormat == .jpg {
                StudioControlRow("JPEG Quality", caption: "1 = Best quality, 31 = Smallest file") {
                    Stepper("\(viewModel.jpegQuality)", value: $viewModel.jpegQuality, in: 1...31)
                }
            }
        }

        StudioDisclosureCard(
            title: "Naming, Resize & Time Range",
            summary: "Prefix: \(viewModel.filenamePrefix)\(viewModel.resizeWidthText.isEmpty ? "" : " · \(viewModel.resizeWidthText)px wide")",
            systemImage: "textformat",
            accentColor: Workspace.imageSequence.accentColor
        ) {
            StudioControlRow("Filename Prefix") {
                TextField("frame", text: $viewModel.filenamePrefix)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 180)
            }

            StudioControlRow("Resize Width (px)", caption: "Optional — keeps aspect ratio") {
                TextField("Original", text: $viewModel.resizeWidthText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 120)
            }

            StudioControlRow("Time Range", caption: "Optional, e.g. 00:00:05") {
                HStack(spacing: 8) {
                    TextField("Start", text: $viewModel.customStartText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 100)
                    Text("→").foregroundStyle(.secondary)
                    TextField("End", text: $viewModel.customEndText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 100)
                }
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

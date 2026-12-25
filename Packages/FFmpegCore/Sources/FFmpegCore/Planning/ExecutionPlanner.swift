import Foundation

public enum PlanningError: Error, LocalizedError, Sendable, Equatable {
    case invalidInput(String)
    case invalidBitrate(String)
    case invalidSegment(String)
    case encoderUnavailable(String)
    case tokenizationFailed(TokenizationError)

    public var errorDescription: String? {
        switch self {
        case .invalidInput(let msg):
            return msg
        case .invalidBitrate(let value):
            return "Invalid bitrate '\(value)'. Use formats like 2M, 500k, or 192k."
        case .invalidSegment(let msg):
            return msg
        case .encoderUnavailable(let encoder):
            return "The encoder '\(encoder)' is not supported by the installed FFmpeg build."
        case .tokenizationFailed(let err):
            return err.localizedDescription
        }
    }
}

/// Pure compiler translating operation specs into deterministic `ExecutionPlan`s.
public enum ExecutionPlanner {
    // MARK: - Convert & Compress

    public static func plan(
        convert spec: ConvertSpec,
        capabilities: EncoderCapabilities? = nil,
        collisionPolicy: FileCollisionPolicy = .overwrite
    ) throws -> ExecutionPlan {
        let resolvedOutput = OutputPathResolver.resolve(proposedURL: spec.outputURL, policy: collisionPolicy)

        if case .bitrate(let rawBitrate) = spec.quality, !rawBitrate.isEmpty {
            guard ArgumentTokenizer.isValidBitrate(rawBitrate) else {
                throw PlanningError.invalidBitrate(rawBitrate)
            }
        }
        if let audioBitrate = spec.audioBitrate, !audioBitrate.isEmpty {
            guard ArgumentTokenizer.isValidBitrate(audioBitrate) else {
                throw PlanningError.invalidBitrate(audioBitrate)
            }
        }

        let extraArgs: [String]
        do {
            extraArgs = try ArgumentTokenizer.tokenize(spec.customExtraArgs)
        } catch let error as TokenizationError {
            throw PlanningError.tokenizationFailed(error)
        }

        var args: [String] = ["-i", spec.inputURL.path]

        if spec.container.isAudioOnly {
            args.append("-vn")
            appendAudioArgs(
                to: &args,
                audioCodec: spec.audioCodec,
                audioBitrate: spec.audioBitrate,
                hasAudioStream: spec.hasAudioStream
            )
        } else {
            let resolvedVideoEncoder = spec.videoCodec.resolvedEncoder(
                useHardwareAcceleration: spec.useHardwareAcceleration,
                capabilities: capabilities
            )
            args.append(contentsOf: ["-c:v", resolvedVideoEncoder])

            if spec.videoCodec != .copy {
                appendVideoQualityArgs(
                    to: &args,
                    videoCodec: spec.videoCodec,
                    resolvedEncoder: resolvedVideoEncoder,
                    quality: spec.quality,
                    softwarePreset: spec.softwarePreset
                )

                var videoFilters: [String] = []
                if let transformFilter = spec.transform.ffmpegFilter {
                    videoFilters.append(transformFilter)
                }

                if spec.resizeEnabled {
                    videoFilters.append(
                        contentsOf: FilterGraphBuilder.resizeFilter(
                            width: spec.targetWidth,
                            height: spec.targetHeight,
                            fitMode: spec.fitMode,
                            padColor: spec.padColor,
                            algorithm: spec.scaleAlgorithm
                        )
                    )
                } else if let oddFilter = FilterGraphBuilder.oddDimensionFilter(fix: spec.oddDimensionFix) {
                    videoFilters.append(oddFilter)
                }

                if let fps = spec.frameRateOverride, fps > 0 {
                    videoFilters.append(String(format: "fps=%.3f", fps))
                }

                if !videoFilters.isEmpty {
                    args.append(contentsOf: ["-vf", videoFilters.joined(separator: ",")])
                }

                if spec.videoCodec == .prores4444 {
                    args.append(contentsOf: ["-pix_fmt", "yuva444p10le"])
                } else if spec.videoCodec == .prores422 {
                    args.append(contentsOf: ["-pix_fmt", "yuv422p10le"])
                } else if spec.videoCodec != .vp9 {
                    args.append(contentsOf: ["-pix_fmt", "yuv420p"])
                }
            }

            appendAudioArgs(
                to: &args,
                audioCodec: spec.audioCodec,
                audioBitrate: spec.audioBitrate,
                hasAudioStream: spec.hasAudioStream
            )

            if spec.fastStart && spec.container.supportsFastStart {
                args.append(contentsOf: ["-movflags", "+faststart"])
            }
        }

        if !extraArgs.isEmpty {
            args.append(contentsOf: extraArgs)
        }

        args.append(contentsOf: ["-y", resolvedOutput.path])

        let step = FFmpegStep(
            label: "Convert \(spec.inputURL.lastPathComponent)",
            arguments: args,
            expectedDuration: spec.expectedDuration,
            weight: 1.0
        )

        return ExecutionPlan(
            title: "Convert \(spec.inputURL.lastPathComponent)",
            steps: [step],
            outputURLs: [resolvedOutput]
        )
    }

    // MARK: - Interactive Cut & Trim

    public static func plan(
        cutTrim spec: CutTrimSpec,
        capabilities: EncoderCapabilities? = nil,
        collisionPolicy: FileCollisionPolicy = .overwrite,
        tempDirectory: URL = FileManager.default.temporaryDirectory
    ) throws -> ExecutionPlan {
        let videoEncoder = VideoCodecOption.h264.resolvedEncoder(
            useHardwareAcceleration: spec.useHardwareAcceleration,
            capabilities: capabilities
        )

        switch spec.mode {
        case .singleTrim:
            guard spec.trimRange.isValid else {
                throw PlanningError.invalidSegment("End time must be greater than start time.")
            }
            let outputURL = OutputPathResolver.resolve(proposedURL: spec.outputURL, policy: collisionPolicy)
            var args: [String] = []
            let startStr = String(format: "%.3f", spec.trimRange.startSeconds)
            let durationStr = String(format: "%.3f", spec.trimRange.duration)

            if spec.accuracy == .fastCopy {
                args.append(contentsOf: [
                    "-ss", startStr,
                    "-i", spec.inputURL.path,
                    "-t", durationStr,
                    "-c", "copy",
                    "-avoid_negative_ts", "make_zero",
                    "-y", outputURL.path
                ])
            } else {
                args.append(contentsOf: [
                    "-ss", startStr,
                    "-i", spec.inputURL.path,
                    "-t", durationStr,
                    "-c:v", videoEncoder
                ])
                appendVideoQualityArgs(
                    to: &args,
                    videoCodec: .h264,
                    resolvedEncoder: videoEncoder,
                    quality: .crf(spec.qualityCRF),
                    softwarePreset: .medium
                )
                args.append(contentsOf: ["-pix_fmt", "yuv420p"])
                if spec.hasAudio {
                    args.append(contentsOf: ["-c:a", "aac", "-b:a", "192k"])
                } else {
                    args.append("-an")
                }
                args.append(contentsOf: ["-movflags", "+faststart", "-y", outputURL.path])
            }

            let step = FFmpegStep(
                label: "Trim \(spec.inputURL.lastPathComponent)",
                arguments: args,
                expectedDuration: spec.trimRange.duration,
                weight: 1.0
            )
            return ExecutionPlan(title: "Trim \(spec.inputURL.lastPathComponent)", steps: [step], outputURLs: [outputURL])

        case .keepSegments, .removeSegments:
            let targetSegments: [TimeSegment]
            if spec.mode == .keepSegments {
                targetSegments = spec.segments.filter(\.isValid).sorted { $0.startSeconds < $1.startSeconds }
            } else {
                targetSegments = complementSegments(
                    removing: spec.segments.filter(\.isValid),
                    totalDuration: spec.totalDuration
                )
            }

            guard !targetSegments.isEmpty else {
                throw PlanningError.invalidSegment("No valid output segments remain after cut/remove selection.")
            }

            if spec.exportSeparately {
                return buildSeparateSegmentPlan(
                    spec: spec,
                    segments: targetSegments,
                    videoEncoder: videoEncoder,
                    collisionPolicy: collisionPolicy
                )
            }

            // Merged multi-segment cut: use concat demuxer on fastCopy or filter_complex on frameAccurate.
            if spec.accuracy == .fastCopy {
                return buildFastConcatSegmentsPlan(
                    spec: spec,
                    segments: targetSegments,
                    collisionPolicy: collisionPolicy,
                    tempDirectory: tempDirectory
                )
            } else {
                return buildFilterComplexSegmentsPlan(
                    spec: spec,
                    segments: targetSegments,
                    videoEncoder: videoEncoder,
                    collisionPolicy: collisionPolicy
                )
            }
        }
    }

    public static func complementSegments(removing: [TimeSegment], totalDuration: Double) -> [TimeSegment] {
        guard totalDuration > 0 else { return [] }
        let sorted = removing
            .map { TimeSegment(startSeconds: max(0, $0.startSeconds), endSeconds: min(totalDuration, $0.endSeconds)) }
            .filter(\.isValid)
            .sorted { $0.startSeconds < $1.startSeconds }

        var merged: [TimeSegment] = []
        for seg in sorted {
            if let last = merged.last, seg.startSeconds <= last.endSeconds {
                merged[merged.count - 1].endSeconds = max(last.endSeconds, seg.endSeconds)
            } else {
                merged.append(seg)
            }
        }

        var keep: [TimeSegment] = []
        var cursor = 0.0
        for rem in merged {
            if rem.startSeconds - cursor > 0.01 {
                keep.append(TimeSegment(startSeconds: cursor, endSeconds: rem.startSeconds))
            }
            cursor = max(cursor, rem.endSeconds)
        }
        if totalDuration - cursor > 0.01 {
            keep.append(TimeSegment(startSeconds: cursor, endSeconds: totalDuration))
        }
        return keep
    }

    // MARK: - Merge Clips

    public static func plan(
        merge spec: MergeSpec,
        capabilities: EncoderCapabilities? = nil,
        collisionPolicy: FileCollisionPolicy = .overwrite,
        tempDirectory: URL = FileManager.default.temporaryDirectory
    ) throws -> ExecutionPlan {
        guard spec.clipInfos.count >= 2 else {
            throw PlanningError.invalidInput("Select at least 2 video clips to merge.")
        }

        let resolvedOutput = OutputPathResolver.resolve(proposedURL: spec.outputURL, policy: collisionPolicy)
        let totalDuration = spec.clipInfos.compactMap(\.duration).reduce(0, +)
        let expectedDuration = totalDuration > 0 ? totalDuration : nil

        if !spec.normalize {
            let listURL = tempDirectory.appendingPathComponent("ffmpeggui_merge_\(UUID().uuidString).txt")
            let manifest = FilterGraphBuilder.buildConcatFileList(urls: spec.clipInfos.map(\.url))
            let step = FFmpegStep(
                label: "Merge \(spec.clipInfos.count) clips (Lossless)",
                arguments: [
                    "-f", "concat",
                    "-safe", "0",
                    "-i", listURL.path,
                    "-c", "copy",
                    "-movflags", "+faststart",
                    "-y", resolvedOutput.path
                ],
                expectedDuration: expectedDuration,
                weight: 1.0,
                preparedFiles: [PreparedTempFile(url: listURL, contents: manifest)]
            )
            return ExecutionPlan(
                title: "Merge \(spec.clipInfos.count) Clips",
                steps: [step],
                outputURLs: [resolvedOutput],
                tempArtifacts: [listURL]
            )
        }

        // Normalized merge with filter_complex (handles mixed resolution, fps, codecs, and silent clips).
        let targetW = spec.targetWidth % 2 == 0 ? spec.targetWidth : max(2, spec.targetWidth - 1)
        let targetH = spec.targetHeight % 2 == 0 ? spec.targetHeight : max(2, spec.targetHeight - 1)
        let anyHasAudio = spec.clipInfos.contains(where: \.hasAudio) && spec.audioCodec != .none

        var args: [String] = []
        for clip in spec.clipInfos {
            args.append(contentsOf: ["-i", clip.url.path])
        }

        var filterParts: [String] = []
        var concatInputs: [String] = []

        for (idx, clip) in spec.clipInfos.enumerated() {
            var vFilters = FilterGraphBuilder.resizeFilter(
                width: targetW,
                height: targetH,
                fitMode: spec.fitMode,
                padColor: spec.padColor,
                algorithm: spec.scaleAlgorithm
            )
            vFilters.append(String(format: "fps=%.3f", max(1, spec.targetFrameRate)))
            vFilters.append("format=yuv420p")
            filterParts.append("[\(idx):v]" + vFilters.joined(separator: ",") + "[v\(idx)]")
            concatInputs.append("[v\(idx)]")

            if anyHasAudio {
                if clip.hasAudio {
                    filterParts.append("[\(idx):a]aformat=sample_rates=48000:channel_layouts=stereo,aresample=async=1[a\(idx)]")
                } else {
                    let clipDuration = String(format: "%.3f", max(0.1, clip.duration ?? 1.0))
                    filterParts.append("anullsrc=channel_layout=stereo:sample_rate=48000,atrim=duration=\(clipDuration)[a\(idx)]")
                }
                concatInputs.append("[a\(idx)]")
            }
        }

        let n = spec.clipInfos.count
        if anyHasAudio {
            filterParts.append("\(concatInputs.joined())concat=n=\(n):v=1:a=1[v_out][a_out]")
        } else {
            filterParts.append("\(concatInputs.joined())concat=n=\(n):v=1:a=0[v_out]")
        }

        let effectiveVideoCodec: VideoCodecOption = spec.videoCodec == .copy ? .h264 : spec.videoCodec
        let encoder = effectiveVideoCodec.resolvedEncoder(
            useHardwareAcceleration: spec.useHardwareAcceleration,
            capabilities: capabilities
        )

        args.append(contentsOf: [
            "-filter_complex", filterParts.joined(separator: ";"),
            "-map", "[v_out]"
        ])
        if anyHasAudio {
            args.append(contentsOf: ["-map", "[a_out]"])
        }

        args.append(contentsOf: ["-c:v", encoder])
        appendVideoQualityArgs(
            to: &args,
            videoCodec: effectiveVideoCodec,
            resolvedEncoder: encoder,
            quality: .crf(spec.qualityCRF),
            softwarePreset: .medium
        )

        if anyHasAudio {
            let effectiveAudio = spec.audioCodec == .copy || spec.audioCodec == .none ? .aac : spec.audioCodec
            appendAudioArgs(to: &args, audioCodec: effectiveAudio, audioBitrate: "192k", hasAudioStream: true)
        } else {
            args.append("-an")
        }

        args.append(contentsOf: ["-movflags", "+faststart", "-y", resolvedOutput.path])

        let step = FFmpegStep(
            label: "Merge & Normalize \(n) clips",
            arguments: args,
            expectedDuration: expectedDuration,
            weight: 1.0
        )
        return ExecutionPlan(title: "Merge \(n) Clips", steps: [step], outputURLs: [resolvedOutput])
    }

    // MARK: - Extract / Strip Audio

    public static func plan(
        audio spec: AudioOperationSpec,
        collisionPolicy: FileCollisionPolicy = .overwrite
    ) throws -> ExecutionPlan {
        if let bitrate = spec.audioBitrate, !bitrate.isEmpty, !ArgumentTokenizer.isValidBitrate(bitrate) {
            throw PlanningError.invalidBitrate(bitrate)
        }
        let resolvedOutput = OutputPathResolver.resolve(proposedURL: spec.outputURL, policy: collisionPolicy)
        var args: [String] = ["-i", spec.inputURL.path]

        switch spec.mode {
        case .strip:
            args.append(contentsOf: ["-c:v", "copy", "-an", "-y", resolvedOutput.path])
        case .extract:
            args.append(contentsOf: ["-map", "0:a:\(max(0, spec.audioTrackIndex))", "-vn"])
            appendAudioArgs(
                to: &args,
                audioCodec: spec.audioCodec,
                audioBitrate: spec.audioBitrate,
                hasAudioStream: true
            )
            args.append(contentsOf: ["-y", resolvedOutput.path])
        }

        let label = spec.mode == .strip
            ? "Mute \(spec.inputURL.lastPathComponent)"
            : "Extract Audio from \(spec.inputURL.lastPathComponent)"

        let step = FFmpegStep(
            label: label,
            arguments: args,
            expectedDuration: spec.expectedDuration,
            weight: 1.0
        )
        return ExecutionPlan(title: label, steps: [step], outputURLs: [resolvedOutput])
    }

    // MARK: - Image Sequence <-> Video

    public static func plan(
        imageToVideo spec: ImageToVideoSpec,
        capabilities: EncoderCapabilities? = nil,
        collisionPolicy: FileCollisionPolicy = .overwrite,
        tempDirectory: URL = FileManager.default.temporaryDirectory
    ) throws -> ExecutionPlan {
        guard !spec.entries.isEmpty else {
            throw PlanningError.invalidInput("Select an image folder or image files first.")
        }

        let resolvedOutput = OutputPathResolver.resolve(proposedURL: spec.outputURL, policy: collisionPolicy)
        let manifestURL = tempDirectory.appendingPathComponent("ffmpeggui_imgseq_\(UUID().uuidString).ffconcat")

        let durationPerFrame: Double
        let outputFPS: Double
        switch spec.timingMode {
        case .fixedFPS:
            let fps = max(1.0, spec.frameRate)
            durationPerFrame = 1.0 / fps
            outputFPS = fps
        case .secondsPerImage:
            durationPerFrame = max(0.05, spec.secondsPerImage)
            outputFPS = 30.0
        }

        let manifestContents = FilterGraphBuilder.buildImageSequenceManifest(
            entries: spec.entries,
            durationPerFrame: durationPerFrame,
            reverseOrder: spec.reverseOrder,
            pingPong: spec.pingPong
        )

        var effectiveCount = spec.entries.count
        if spec.pingPong && spec.entries.count > 2 {
            effectiveCount += spec.entries.count - 2
        }
        let expectedDuration = Double(effectiveCount) * durationPerFrame

        var args: [String] = [
            "-f", "concat",
            "-safe", "0",
            "-i", manifestURL.path
        ]

        if let audioURL = spec.backgroundAudioURL {
            args.append(contentsOf: ["-i", audioURL.path])
        }

        let encoder = spec.videoCodec.resolvedEncoder(
            useHardwareAcceleration: spec.useHardwareAcceleration && spec.videoCodec != .prores4444,
            capabilities: capabilities
        )
        args.append(contentsOf: ["-c:v", encoder])
        appendVideoQualityArgs(
            to: &args,
            videoCodec: spec.videoCodec,
            resolvedEncoder: encoder,
            quality: .crf(spec.qualityCRF),
            softwarePreset: .medium
        )

        var filters: [String] = []
        if spec.normalizeSize {
            filters.append(
                contentsOf: FilterGraphBuilder.resizeFilter(
                    width: spec.targetWidth,
                    height: spec.targetHeight,
                    fitMode: spec.fitMode,
                    padColor: spec.padColor,
                    algorithm: spec.scaleAlgorithm
                )
            )
        } else if let oddFilter = FilterGraphBuilder.oddDimensionFilter(fix: spec.oddDimensionFix) {
            filters.append(oddFilter)
        }
        filters.append(String(format: "fps=%.3f", outputFPS))
        args.append(contentsOf: ["-vf", filters.joined(separator: ",")])

        if spec.videoCodec == .prores4444 {
            args.append(contentsOf: ["-profile:v", "4", "-pix_fmt", "yuva444p10le"])
        } else if spec.videoCodec == .prores422 {
            args.append(contentsOf: ["-profile:v", "2", "-pix_fmt", "yuv422p10le"])
        } else if spec.videoCodec != .vp9 {
            args.append(contentsOf: ["-pix_fmt", "yuv420p"])
        }

        if spec.backgroundAudioURL != nil {
            args.append(contentsOf: ["-c:a", "aac", "-b:a", "192k"])
            if spec.matchShortestToAudio {
                args.append("-shortest")
            }
        }

        args.append(contentsOf: ["-movflags", "+faststart", "-y", resolvedOutput.path])

        let step = FFmpegStep(
            label: "Create Video from \(spec.entries.count) images",
            arguments: args,
            expectedDuration: expectedDuration,
            weight: 1.0,
            preparedFiles: [PreparedTempFile(url: manifestURL, contents: manifestContents)]
        )
        return ExecutionPlan(
            title: "Image Sequence → Video",
            steps: [step],
            outputURLs: [resolvedOutput],
            tempArtifacts: [manifestURL]
        )
    }

    public static func plan(videoToFrames spec: VideoToFramesSpec) throws -> ExecutionPlan {
        let rawPrefix = spec.filenamePrefix
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: CharacterSet(charactersIn: "/:\\\0\r\n")).joined(separator: "_")
            .replacingOccurrences(of: "..", with: "_")
            .replacingOccurrences(of: "%", with: "%%")
        let prefix = rawPrefix.isEmpty ? "frame" : rawPrefix
        let pattern = "\(prefix)_%04d.\(spec.imageFormat.fileExtension)"
        let outputPatternURL = spec.outputFolderURL.appendingPathComponent(pattern)

        var args: [String] = []
        let start = spec.startSeconds ?? 0
        if start > 0 {
            args.append(contentsOf: ["-ss", String(format: "%.3f", start)])
        }
        args.append(contentsOf: ["-i", spec.inputURL.path])
        if let end = spec.endSeconds {
            guard end > start else {
                throw PlanningError.invalidSegment("End time must be greater than start time.")
            }
            args.append(contentsOf: ["-t", String(format: "%.3f", end - start)])
        }

        var filters: [String] = []
        switch spec.mode {
        case .everyFrame:
            break
        case .fixedFPS:
            filters.append(String(format: "fps=%.4f", max(0.01, spec.fps)))
        case .everyNthFrame:
            let stepN = max(1, spec.everyNthFrame)
            filters.append("select='not(mod(n\\,\(stepN)))'")
        case .exactCount:
            let count = max(1, spec.exactFrameCount)
            if let dur = spec.effectiveDuration, dur > 0 {
                let computedFPS = Double(count) / dur
                filters.append(String(format: "fps=%.6f", computedFPS))
            }
        }

        if let width = spec.resizeWidth, width > 0 {
            filters.append("scale=\(width):-2:flags=lanczos")
        }

        if !filters.isEmpty {
            args.append(contentsOf: ["-vf", filters.joined(separator: ",")])
        }

        if spec.mode == .everyNthFrame {
            args.append(contentsOf: ["-fps_mode", "vfr"])
        }
        if spec.mode == .exactCount {
            args.append(contentsOf: ["-frames:v", "\(max(1, spec.exactFrameCount))"])
        }
        if spec.imageFormat == .jpg {
            args.append(contentsOf: ["-q:v", "\(min(max(spec.jpegQuality, 1), 31))"])
        }

        args.append(contentsOf: ["-y", outputPatternURL.path])

        let step = FFmpegStep(
            label: "Extract Frames from \(spec.inputURL.lastPathComponent)",
            arguments: args,
            expectedDuration: spec.effectiveDuration,
            expectedFrames: spec.estimatedFrameCount,
            weight: 1.0
        )
        return ExecutionPlan(
            title: "Video → Image Sequence",
            steps: [step],
            outputURLs: [spec.outputFolderURL]
        )
    }

    // MARK: - GIF & Animated Loops

    public static func plan(
        animatedLoop spec: AnimatedLoopSpec,
        capabilities: EncoderCapabilities? = nil,
        collisionPolicy: FileCollisionPolicy = .overwrite,
        tempDirectory: URL = FileManager.default.temporaryDirectory
    ) throws -> ExecutionPlan {
        let resolvedOutput = OutputPathResolver.resolve(proposedURL: spec.outputURL, policy: collisionPolicy)
        let trimArgs = try buildTrimInputArgs(startSeconds: spec.startSeconds, endSeconds: spec.endSeconds)
        let fpsValue = String(format: "%.2f", max(1.0, spec.fps))
        let scalePart = spec.width.map { $0 > 0 ? ",scale=\($0):-1:flags=lanczos" : "" } ?? ""
        let expectedDur = spec.effectiveDuration

        switch spec.format {
        case .gif:
            let paletteURL = tempDirectory.appendingPathComponent("ffmpeggui_palette_\(UUID().uuidString).png")
            let paletteFilter = "fps=\(fpsValue)\(scalePart),palettegen=max_colors=\(spec.gifMaxColors):stats_mode=\(spec.gifStatsMode.rawValue)"

            var pass1Args = trimArgs
            pass1Args.append(contentsOf: [
                "-i", spec.inputURL.path,
                "-vf", paletteFilter,
                "-y", paletteURL.path
            ])

            let ditherOption = "dither=\(spec.gifDither.rawValue)"
            let useFilter = "[0:v]fps=\(fpsValue)\(scalePart)[x];[x][1:v]paletteuse=\(ditherOption)"
            var pass2Args = trimArgs
            pass2Args.append(contentsOf: [
                "-i", spec.inputURL.path,
                "-i", paletteURL.path,
                "-lavfi", useFilter,
                "-loop", "\(max(0, spec.loopCount))",
                "-y", resolvedOutput.path
            ])

            let step1 = FFmpegStep(
                label: "Pass 1: Generate Palette",
                arguments: pass1Args,
                expectedDuration: expectedDur,
                weight: 0.35
            )
            let step2 = FFmpegStep(
                label: "Pass 2: Render GIF",
                arguments: pass2Args,
                expectedDuration: expectedDur,
                weight: 0.65
            )
            return ExecutionPlan(
                title: "Export 2-Pass GIF",
                steps: [step1, step2],
                outputURLs: [resolvedOutput],
                tempArtifacts: [paletteURL]
            )

        case .apng:
            var args = trimArgs
            args.append(contentsOf: [
                "-i", spec.inputURL.path,
                "-vf", "fps=\(fpsValue)\(scalePart)",
                "-plays", "\(max(0, spec.loopCount))",
                "-f", "apng",
                "-y", resolvedOutput.path
            ])
            let step = FFmpegStep(
                label: "Render APNG",
                arguments: args,
                expectedDuration: expectedDur,
                weight: 1.0
            )
            return ExecutionPlan(title: "Export APNG", steps: [step], outputURLs: [resolvedOutput])

        case .webp:
            if let capabilities, !capabilities.hasLibWebPAnim {
                throw PlanningError.encoderUnavailable("libwebp_anim")
            }
            var args = trimArgs
            args.append(contentsOf: [
                "-i", spec.inputURL.path,
                "-vf", "fps=\(fpsValue)\(scalePart)",
                "-c:v", "libwebp_anim",
                "-lossless", spec.webpLossless ? "1" : "0",
                "-quality", "\(min(max(spec.webpQuality, 0), 100))",
                "-loop", "\(max(0, spec.loopCount))",
                "-an",
                "-y", resolvedOutput.path
            ])
            let step = FFmpegStep(
                label: "Render Animated WebP",
                arguments: args,
                expectedDuration: expectedDur,
                weight: 1.0
            )
            return ExecutionPlan(title: "Export Animated WebP", steps: [step], outputURLs: [resolvedOutput])
        }
    }

    // MARK: - Proxy Video for Non-Native Cut/Trim Playback

    public static func planProxyVideo(inputURL: URL, outputURL: URL, duration: Double?) -> ExecutionPlan {
        let step = FFmpegStep(
            label: "Generate Playback Proxy",
            arguments: [
                "-i", inputURL.path,
                "-vf", "scale='min(1280,iw)':-2",
                "-c:v", "libx264",
                "-preset", "ultrafast",
                "-crf", "26",
                "-pix_fmt", "yuv420p",
                "-c:a", "aac",
                "-b:a", "128k",
                "-movflags", "+faststart",
                "-y", outputURL.path
            ],
            expectedDuration: duration,
            weight: 1.0
        )
        return ExecutionPlan(
            title: "Proxy Preview",
            steps: [step],
            outputURLs: [outputURL],
            tempArtifacts: [outputURL]
        )
    }

    // MARK: - Private Helpers

    private static func buildTrimInputArgs(startSeconds: Double?, endSeconds: Double?) throws -> [String] {
        var args: [String] = []
        let start = startSeconds ?? 0
        if start > 0 {
            args.append(contentsOf: ["-ss", String(format: "%.3f", start)])
        }
        if let end = endSeconds {
            guard end > start else {
                throw PlanningError.invalidSegment("End time must be greater than start time.")
            }
            args.append(contentsOf: ["-t", String(format: "%.3f", end - start)])
        }
        return args
    }

    private static func appendVideoQualityArgs(
        to args: inout [String],
        videoCodec: VideoCodecOption,
        resolvedEncoder: String,
        quality: QualityMode,
        softwarePreset: SoftwareEncodingPreset
    ) {
        switch quality {
        case .bitrate(let raw) where !raw.isEmpty:
            args.append(contentsOf: ["-b:v", raw])
            if !resolvedEncoder.contains("videotoolbox") && (videoCodec == .h264 || videoCodec == .hevc) {
                args.append(contentsOf: ["-preset", softwarePreset.rawValue])
            }
        case .crf(let crf):
            if resolvedEncoder.contains("videotoolbox") {
                if videoCodec != .prores422 && videoCodec != .prores4444 {
                    args.append(contentsOf: ["-q:v", "\(QualityMode.videoToolboxQuality(fromCRF: crf))"])
                }
            } else {
                switch videoCodec {
                case .h264, .hevc, .svtAv1:
                    args.append(contentsOf: ["-crf", "\(crf)"])
                    if videoCodec == .h264 || videoCodec == .hevc {
                        args.append(contentsOf: ["-preset", softwarePreset.rawValue])
                    }
                case .vp9:
                    args.append(contentsOf: ["-crf", "\(crf)", "-b:v", "0"])
                case .prores422, .prores4444, .copy:
                    break
                }
            }
        default:
            break
        }
    }

    private static func appendAudioArgs(
        to args: inout [String],
        audioCodec: AudioCodecOption,
        audioBitrate: String?,
        hasAudioStream: Bool
    ) {
        if !hasAudioStream || audioCodec == .none {
            args.append("-an")
            return
        }
        args.append(contentsOf: ["-c:a", audioCodec.ffmpegEncoder])
        if audioCodec.supportsBitrate, let audioBitrate, !audioBitrate.isEmpty {
            args.append(contentsOf: ["-b:a", audioBitrate])
        }
    }

    private static func buildSeparateSegmentPlan(
        spec: CutTrimSpec,
        segments: [TimeSegment],
        videoEncoder: String,
        collisionPolicy: FileCollisionPolicy
    ) -> ExecutionPlan {
        let baseURL = spec.outputURL
        let stem = baseURL.deletingPathExtension().lastPathComponent
        let ext = baseURL.pathExtension
        let folder = baseURL.deletingLastPathComponent()

        var steps: [FFmpegStep] = []
        var outputs: [URL] = []
        let weight = 1.0 / Double(segments.count)

        for (index, segment) in segments.enumerated() {
            let fileName = ext.isEmpty ? "\(stem)_part\(index + 1)" : "\(stem)_part\(index + 1).\(ext)"
            let proposed = folder.appendingPathComponent(fileName)
            let resolved = OutputPathResolver.resolve(proposedURL: proposed, policy: collisionPolicy)
            outputs.append(resolved)

            let startStr = String(format: "%.3f", segment.startSeconds)
            let durStr = String(format: "%.3f", segment.duration)

            var args: [String] = ["-ss", startStr, "-i", spec.inputURL.path, "-t", durStr]
            if spec.accuracy == .fastCopy {
                args.append(contentsOf: ["-c", "copy", "-avoid_negative_ts", "make_zero"])
            } else {
                args.append(contentsOf: ["-c:v", videoEncoder])
                appendVideoQualityArgs(
                    to: &args,
                    videoCodec: .h264,
                    resolvedEncoder: videoEncoder,
                    quality: .crf(spec.qualityCRF),
                    softwarePreset: .medium
                )
                args.append(contentsOf: ["-pix_fmt", "yuv420p"])
                if spec.hasAudio {
                    args.append(contentsOf: ["-c:a", "aac", "-b:a", "192k"])
                } else {
                    args.append("-an")
                }
            }
            args.append(contentsOf: ["-y", resolved.path])

            steps.append(
                FFmpegStep(
                    label: "Export Segment \(index + 1) of \(segments.count)",
                    arguments: args,
                    expectedDuration: segment.duration,
                    weight: weight
                )
            )
        }

        return ExecutionPlan(title: "Export \(segments.count) Segments", steps: steps, outputURLs: outputs)
    }

    private static func buildFastConcatSegmentsPlan(
        spec: CutTrimSpec,
        segments: [TimeSegment],
        collisionPolicy: FileCollisionPolicy,
        tempDirectory: URL
    ) -> ExecutionPlan {
        let finalOutput = OutputPathResolver.resolve(proposedURL: spec.outputURL, policy: collisionPolicy)
        let ext = spec.inputURL.pathExtension.isEmpty ? "mp4" : spec.inputURL.pathExtension
        var steps: [FFmpegStep] = []
        var tempURLs: [URL] = []
        let extractWeight = 0.8 / Double(segments.count)

        for (index, segment) in segments.enumerated() {
            let tempPart = tempDirectory.appendingPathComponent("ffmpeggui_part_\(index)_\(UUID().uuidString).\(ext)")
            tempURLs.append(tempPart)
            steps.append(
                FFmpegStep(
                    label: "Cut Segment \(index + 1) of \(segments.count)",
                    arguments: [
                        "-ss", String(format: "%.3f", segment.startSeconds),
                        "-i", spec.inputURL.path,
                        "-t", String(format: "%.3f", segment.duration),
                        "-c", "copy",
                        "-avoid_negative_ts", "make_zero",
                        "-y", tempPart.path
                    ],
                    expectedDuration: segment.duration,
                    weight: extractWeight
                )
            )
        }

        let listURL = tempDirectory.appendingPathComponent("ffmpeggui_cutlist_\(UUID().uuidString).txt")
        let manifest = FilterGraphBuilder.buildConcatFileList(urls: tempURLs)
        let totalDur = segments.map(\.duration).reduce(0, +)

        steps.append(
            FFmpegStep(
                label: "Join Segments",
                arguments: [
                    "-f", "concat",
                    "-safe", "0",
                    "-i", listURL.path,
                    "-c", "copy",
                    "-movflags", "+faststart",
                    "-y", finalOutput.path
                ],
                expectedDuration: totalDur,
                weight: 0.2,
                preparedFiles: [PreparedTempFile(url: listURL, contents: manifest)]
            )
        )

        return ExecutionPlan(
            title: "Cut & Join \(segments.count) Segments",
            steps: steps,
            outputURLs: [finalOutput],
            tempArtifacts: tempURLs + [listURL]
        )
    }

    private static func buildFilterComplexSegmentsPlan(
        spec: CutTrimSpec,
        segments: [TimeSegment],
        videoEncoder: String,
        collisionPolicy: FileCollisionPolicy
    ) -> ExecutionPlan {
        let finalOutput = OutputPathResolver.resolve(proposedURL: spec.outputURL, policy: collisionPolicy)
        var filterParts: [String] = []
        var concatInputs: [String] = []

        for (index, segment) in segments.enumerated() {
            let s = String(format: "%.3f", segment.startSeconds)
            let e = String(format: "%.3f", segment.endSeconds)
            filterParts.append("[0:v]trim=start=\(s):end=\(e),setpts=PTS-STARTPTS[v\(index)]")
            concatInputs.append("[v\(index)]")
            if spec.hasAudio {
                filterParts.append("[0:a]atrim=start=\(s):end=\(e),asetpts=PTS-STARTPTS[a\(index)]")
                concatInputs.append("[a\(index)]")
            }
        }

        let n = segments.count
        if spec.hasAudio {
            filterParts.append("\(concatInputs.joined())concat=n=\(n):v=1:a=1[v_out][a_out]")
        } else {
            filterParts.append("\(concatInputs.joined())concat=n=\(n):v=1:a=0[v_out]")
        }

        var args: [String] = [
            "-i", spec.inputURL.path,
            "-filter_complex", filterParts.joined(separator: ";"),
            "-map", "[v_out]"
        ]
        if spec.hasAudio {
            args.append(contentsOf: ["-map", "[a_out]"])
        }

        args.append(contentsOf: ["-c:v", videoEncoder])
        appendVideoQualityArgs(
            to: &args,
            videoCodec: .h264,
            resolvedEncoder: videoEncoder,
            quality: .crf(spec.qualityCRF),
            softwarePreset: .medium
        )
        args.append(contentsOf: ["-pix_fmt", "yuv420p"])
        if spec.hasAudio {
            args.append(contentsOf: ["-c:a", "aac", "-b:a", "192k"])
        } else {
            args.append("-an")
        }
        args.append(contentsOf: ["-movflags", "+faststart", "-y", finalOutput.path])

        let totalDur = segments.map(\.duration).reduce(0, +)
        let step = FFmpegStep(
            label: "Frame-Accurate Cut (\(n) segments)",
            arguments: args,
            expectedDuration: totalDur,
            weight: 1.0
        )
        return ExecutionPlan(title: "Cut & Join \(n) Segments", steps: [step], outputURLs: [finalOutput])
    }
}

import Foundation

/// Concurrent clip analyzer for Merge Clips.
public enum MergeAnalyzer {
    public static func analyze(urls: [URL], ffprobeURL: URL) async throws -> MergeAnalysis {
        guard !urls.isEmpty else {
            return MergeAnalysis(
                clips: [],
                mostCommonWidth: 1920,
                mostCommonHeight: 1080,
                highestWidth: 1920,
                highestHeight: 1080,
                lowestWidth: 1920,
                lowestHeight: 1080,
                targetFrameRate: 30,
                hasMixedResolutions: false,
                hasMixedCodecs: false,
                hasMixedFrameRates: false,
                hasMixedAudioPresence: false,
                anyClipHasAudio: false,
                canStreamCopy: true,
                warnings: []
            )
        }

        var indexedResults: [(Int, MediaInfo)] = []
        try await withThrowingTaskGroup(of: (Int, MediaInfo).self) { group in
            for (index, url) in urls.enumerated() {
                group.addTask {
                    let info = try await MediaProber.probe(url: url, ffprobeURL: ffprobeURL)
                    return (index, info)
                }
            }
            for try await pair in group {
                indexedResults.append(pair)
            }
        }

        let orderedClips = indexedResults.sorted { $0.0 < $1.0 }.map(\.1)
        return summarize(clips: orderedClips)
    }

    public static func summarize(clips: [MediaInfo]) -> MergeAnalysis {
        let videos = clips.compactMap(\.primaryVideo)

        var resCounts: [String: (w: Int, h: Int, count: Int)] = [:]
        var codecs: Set<String> = []
        var roundedFPS: Set<Int> = []
        var fpsValues: [Double] = []
        var audioPresence: Set<Bool> = []

        for clip in clips {
            audioPresence.insert(clip.hasAudio)
            if let v = clip.primaryVideo {
                let key = "\(v.width)x\(v.height)"
                if var bucket = resCounts[key] {
                    bucket.count += 1
                    resCounts[key] = bucket
                } else {
                    resCounts[key] = (v.width, v.height, 1)
                }
                codecs.insert(v.codecName.lowercased())
                if let fps = v.frameRate, fps > 0 {
                    fpsValues.append(fps)
                    roundedFPS.insert(Int((fps * 100).rounded()))
                }
            }
        }

        let mostCommon = resCounts.values.max { lhs, rhs in
            if lhs.count != rhs.count { return lhs.count < rhs.count }
            return (lhs.w * lhs.h) < (rhs.w * rhs.h)
        } ?? (1920, 1080, 0)

        let highest = videos.max { ($0.width * $0.height) < ($1.width * $1.height) }
        let lowest = videos.min { ($0.width * $0.height) < ($1.width * $1.height) }

        let targetFPS = fpsValues.first ?? 30.0
        let hasMixedRes = resCounts.count > 1
        let hasMixedCodecs = codecs.count > 1
        let hasMixedFPS = roundedFPS.count > 1
        let hasMixedAudio = audioPresence.count > 1
        let anyHasAudio = clips.contains(where: \.hasAudio)
        let canStreamCopy = !(hasMixedRes || hasMixedCodecs || hasMixedFPS || hasMixedAudio)

        let commonEvenW = mostCommon.w % 2 == 0 ? mostCommon.w : max(2, mostCommon.w - 1)
        let commonEvenH = mostCommon.h % 2 == 0 ? mostCommon.h : max(2, mostCommon.h - 1)

        var warnings: [MediaWarning] = []
        if !canStreamCopy {
            var mismatchReasons: [String] = []
            if hasMixedRes { mismatchReasons.append("resolutions") }
            if hasMixedCodecs { mismatchReasons.append("codecs") }
            if hasMixedFPS { mismatchReasons.append("frame rates") }
            if hasMixedAudio { mismatchReasons.append("audio tracks") }

            warnings.append(
                MediaWarning(
                    id: "merge-mismatch",
                    severity: .warning,
                    title: "Clips Have Mixed \(mismatchReasons.joined(separator: ", ").capitalized)",
                    message: "Direct lossless merge requires identical clip specs. Normalize all clips to \(commonEvenW)×\(commonEvenH) with matching FPS and audio:",
                    actions: [
                        FixAction(
                            id: "merge-norm-fit",
                            title: "Normalize: Fit + Pad (\(commonEvenW)×\(commonEvenH))",
                            kind: .enableMergeNormalization(width: commonEvenW, height: commonEvenH, fitMode: .fitPad)
                        ),
                        FixAction(
                            id: "merge-norm-crop",
                            title: "Normalize: Crop to Fill",
                            kind: .enableMergeNormalization(width: commonEvenW, height: commonEvenH, fitMode: .cropFill)
                        ),
                        FixAction(
                            id: "merge-norm-stretch",
                            title: "Normalize: Stretch",
                            kind: .enableMergeNormalization(width: commonEvenW, height: commonEvenH, fitMode: .scale)
                        )
                    ]
                )
            )
        }

        return MergeAnalysis(
            clips: clips,
            mostCommonWidth: commonEvenW,
            mostCommonHeight: commonEvenH,
            highestWidth: highest?.width ?? commonEvenW,
            highestHeight: highest?.height ?? commonEvenH,
            lowestWidth: lowest?.width ?? commonEvenW,
            lowestHeight: lowest?.height ?? commonEvenH,
            targetFrameRate: targetFPS,
            hasMixedResolutions: hasMixedRes,
            hasMixedCodecs: hasMixedCodecs,
            hasMixedFrameRates: hasMixedFPS,
            hasMixedAudioPresence: hasMixedAudio,
            anyClipHasAudio: anyHasAudio,
            canStreamCopy: canStreamCopy,
            warnings: warnings
        )
    }
}

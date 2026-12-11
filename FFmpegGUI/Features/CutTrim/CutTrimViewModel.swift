import AVFoundation
import Foundation
import Observation
import FFmpegCore

@MainActor
@Observable
final class CutTrimViewModel {
    var mediaInfo: MediaInfo?
    var isProbing = false
    var probeError: String?

    var player: AVPlayer?
    var isPlaying = false
    var currentTime: Double = 0
    var duration: Double = 0

    var isGeneratingProxy = false
    var proxyProgress: Double = 0
    var proxyError: String?
    private var proxyURL: URL?
    private var proxyCancellation: ProcessCancellationToken?
    private var timeObserverToken: Any?

    var mode: CutMode = .singleTrim
    var accuracy: CutAccuracy = .fastCopy
    var trimStartSeconds: Double = 0
    var trimEndSeconds: Double = 0
    var segments: [TimeSegment] = []
    var exportSeparately = false
    var useHardwareAcceleration = true
    var qualityCRF: Int = 20
    var customOutputURL: URL?

    @ObservationIgnored
    private let registry = ActiveProcessRegistry()

    func resolvedOutputURL(preferredDirectory: URL?) -> URL? {
        if let customOutputURL { return customOutputURL }
        guard let mediaInfo else { return nil }
        let ext = mediaInfo.url.pathExtension.isEmpty ? "mp4" : mediaInfo.url.pathExtension
        return OutputPathResolver.suggestedOutputURL(
            for: mediaInfo.url,
            suffix: "trimmed",
            extension: ext,
            preferredFolder: preferredDirectory
        )
    }

    func loadFile(_ url: URL, ffprobeURL: URL?, ffmpegURL: URL?) async {
        cleanupPlayerAndProxy()
        isProbing = true
        probeError = nil
        customOutputURL = nil

        guard let ffprobeURL else {
            probeError = "FFprobe is not configured."
            isProbing = false
            return
        }

        do {
            let info = try await MediaProber.probe(url: url, ffprobeURL: ffprobeURL)
            mediaInfo = info
            let totalDur = info.duration ?? 0
            duration = totalDur
            trimStartSeconds = 0
            trimEndSeconds = totalDur
            segments = totalDur > 0 ? [TimeSegment(startSeconds: 0, endSeconds: totalDur)] : []
            isProbing = false

            if info.isAVFoundationNativeCompatible {
                setupPlayer(url: url)
            } else if let ffmpegURL {
                await generateAndLoadProxy(for: url, duration: info.duration, ffmpegURL: ffmpegURL)
            }
        } catch {
            probeError = error.localizedDescription
            isProbing = false
        }
    }

    private func generateAndLoadProxy(for inputURL: URL, duration: Double?, ffmpegURL: URL) async {
        let targetProxyURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("ffmpeggui_proxy_\(UUID().uuidString).mp4")
        proxyURL = targetProxyURL
        isGeneratingProxy = true
        proxyProgress = 0
        proxyError = nil

        let token = ProcessCancellationToken()
        proxyCancellation = token
        let plan = ExecutionPlanner.planProxyVideo(inputURL: inputURL, outputURL: targetProxyURL, duration: duration)

        do {
            try await FFmpegProcessRunner.run(
                step: plan.steps[0],
                ffmpegURL: ffmpegURL,
                registry: registry,
                cancellation: token,
                onProgress: { [weak self] snap in
                    Task { @MainActor in
                        self?.proxyProgress = snap.fraction
                    }
                },
                onLogLine: { _ in }
            )
            isGeneratingProxy = false
            setupPlayer(url: targetProxyURL)
        } catch FFmpegExecutionError.cancelled {
            isGeneratingProxy = false
        } catch {
            isGeneratingProxy = false
            proxyError = "Preview proxy failed: \(error.localizedDescription)"
        }
    }

    func cancelProxyGeneration() {
        proxyCancellation?.cancel()
        isGeneratingProxy = false
    }

    func setupPlayer(url: URL) {
        cleanupPlayerOnly()
        let item = AVPlayerItem(url: url)
        let newPlayer = AVPlayer(playerItem: item)
        player = newPlayer

        let interval = CMTime(seconds: 0.05, preferredTimescale: 600)
        timeObserverToken = newPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self else { return }
                let secs = time.seconds
                if secs.isFinite {
                    self.currentTime = secs
                }
                self.isPlaying = (newPlayer.rate != 0)
            }
        }
    }

    func cleanupPlayerAndProxy() {
        proxyCancellation?.cancel()
        proxyCancellation = nil
        cleanupPlayerOnly()
        if let proxyURL {
            try? FileManager.default.removeItem(at: proxyURL)
            self.proxyURL = nil
        }
    }

    private func cleanupPlayerOnly() {
        if let token = timeObserverToken, let player {
            player.removeTimeObserver(token)
        }
        timeObserverToken = nil
        player?.pause()
        player = nil
        isPlaying = false
        currentTime = 0
    }

    func togglePlayPause() {
        guard let player else { return }
        if player.rate != 0 {
            player.pause()
            isPlaying = false
        } else {
            player.play()
            isPlaying = true
        }
    }

    func seek(to seconds: Double) {
        let clamped = min(max(0, seconds), max(0, duration))
        currentTime = clamped
        player?.seek(
            to: CMTime(seconds: clamped, preferredTimescale: 600),
            toleranceBefore: .zero,
            toleranceAfter: .zero
        )
    }

    func stepFrames(_ delta: Int) {
        let fps = mediaInfo?.primaryVideo?.frameRate ?? 30.0
        let frameDuration = 1.0 / max(1.0, fps)
        seek(to: currentTime + Double(delta) * frameDuration)
    }

    func stepSeconds(_ delta: Double) {
        seek(to: currentTime + delta)
    }

    func markIn() {
        let clamped = min(max(0, currentTime), max(0, trimEndSeconds - 0.05))
        trimStartSeconds = clamped
    }

    func markOut() {
        let clamped = max(min(duration, currentTime), trimStartSeconds + 0.05)
        trimEndSeconds = clamped
    }

    func addSegmentAtPlayhead() {
        let start = currentTime
        let end = min(duration, start + min(5.0, max(0.5, duration - start)))
        segments.append(TimeSegment(startSeconds: start, endSeconds: end))
    }

    func setSegmentStart(_ id: UUID, to time: Double) {
        guard let idx = segments.firstIndex(where: { $0.id == id }) else { return }
        segments[idx].startSeconds = max(0, min(time, segments[idx].endSeconds - 0.05))
    }

    func setSegmentEnd(_ id: UUID, to time: Double) {
        guard let idx = segments.firstIndex(where: { $0.id == id }) else { return }
        segments[idx].endSeconds = min(duration, max(time, segments[idx].startSeconds + 0.05))
    }

    func removeSegment(_ id: UUID) {
        segments.removeAll { $0.id == id }
    }

    func previewPlan(
        capabilities: EncoderCapabilities?,
        preferredDirectory: URL?,
        collisionPolicy: FileCollisionPolicy
    ) -> Result<ExecutionPlan, Error>? {
        guard let mediaInfo, let outputURL = resolvedOutputURL(preferredDirectory: preferredDirectory) else {
            return nil
        }
        do {
            let spec = makeSpec(mediaInfo: mediaInfo, outputURL: outputURL)
            let plan = try ExecutionPlanner.plan(
                cutTrim: spec,
                capabilities: capabilities,
                collisionPolicy: collisionPolicy
            )
            return .success(plan)
        } catch {
            return .failure(error)
        }
    }

    func enqueueJob(appState: AppState) throws {
        guard let mediaInfo,
              let outputURL = resolvedOutputURL(preferredDirectory: appState.settings.preferredOutputDirectory) else {
            return
        }
        let spec = makeSpec(mediaInfo: mediaInfo, outputURL: outputURL)
        let plan = try ExecutionPlanner.plan(
            cutTrim: spec,
            capabilities: appState.capabilities,
            collisionPolicy: appState.settings.collisionPolicy
        )
        appState.enqueue(plan: plan, workspace: .cutTrim)
    }

    private func makeSpec(mediaInfo: MediaInfo, outputURL: URL) -> CutTrimSpec {
        CutTrimSpec(
            inputURL: mediaInfo.url,
            outputURL: outputURL,
            mode: mode,
            accuracy: accuracy,
            trimRange: TimeSegment(startSeconds: trimStartSeconds, endSeconds: trimEndSeconds),
            segments: segments,
            exportSeparately: exportSeparately,
            totalDuration: duration,
            hasAudio: mediaInfo.hasAudio,
            useHardwareAcceleration: useHardwareAcceleration,
            qualityCRF: qualityCRF
        )
    }
}

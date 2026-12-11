import Foundation
import Observation

public enum JobStatus: String, Sendable, Equatable {
    case queued
    case running
    case completed
    case failed
    case cancelled

    public var isFinished: Bool {
        switch self {
        case .completed, .failed, .cancelled:
            return true
        case .queued, .running:
            return false
        }
    }
}

/// Observable job model representing one queued, running, or completed `ExecutionPlan`.
@MainActor
@Observable
public final class FFmpegJob: Identifiable {
    public let id: UUID
    public let title: String
    public let workspaceTag: String
    public let plan: ExecutionPlan
    public let createdAt: Date

    public var status: JobStatus = .queued
    public var progress: Double = 0.0
    public var currentStepIndex: Int = 0
    public var currentStepLabel: String = "Waiting in queue..."
    public var speed: Double?
    public var fps: Double?
    public var estimatedRemainingSeconds: Double?
    public var errorMessage: String?
    public var startedAt: Date?
    public var finishedAt: Date?
    public var logLines: [String] = []

    @ObservationIgnored
    var cancellationToken = ProcessCancellationToken()

    @ObservationIgnored
    private let maxLogLines = 800

    public init(
        id: UUID = UUID(),
        workspaceTag: String,
        plan: ExecutionPlan,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = plan.title
        self.workspaceTag = workspaceTag
        self.plan = plan
        self.createdAt = createdAt
        self.logLines = plan.displayCommands().map { "$ \($0)" }
    }

    public var primaryOutputURL: URL? { plan.outputURLs.first }

    public var formattedETA: String? {
        guard let eta = estimatedRemainingSeconds, eta.isFinite, eta > 0.5 else { return nil }
        let secs = Int(eta.rounded())
        let m = secs / 60
        let s = secs % 60
        return m > 0 ? String(format: "%dm %02ds", m, s) : "\(s)s"
    }

    public var formattedSpeed: String? {
        guard let speed, speed > 0 else { return nil }
        return String(format: "%.1fx", speed)
    }

    public var fullLogText: String {
        logLines.joined(separator: "\n")
    }

    func appendLog(_ line: String) {
        logLines.append(line)
        if logLines.count > maxLogLines {
            logLines.removeFirst(logLines.count - maxLogLines)
        }
    }

    func resetForRetry() {
        status = .queued
        progress = 0.0
        currentStepIndex = 0
        currentStepLabel = "Waiting in queue..."
        speed = nil
        fps = nil
        estimatedRemainingSeconds = nil
        errorMessage = nil
        startedAt = nil
        finishedAt = nil
        cancellationToken = ProcessCancellationToken()
        logLines = plan.displayCommands().map { "$ \($0)" }
    }
}

/// Concurrency-limited background FFmpeg job queue.
@MainActor
@Observable
public final class JobQueue {
    public var jobs: [FFmpegJob] = []
    public var maxConcurrentJobs: Int = 2 {
        didSet {
            let clamped = min(max(maxConcurrentJobs, 1), 4)
            if maxConcurrentJobs != clamped {
                maxConcurrentJobs = clamped
            }
            scheduleNextIfNeeded()
        }
    }

    public var ffmpegURL: URL?
    public var onJobCompleted: ((FFmpegJob) -> Void)?

    @ObservationIgnored
    public let registry = ActiveProcessRegistry()

    public init(ffmpegURL: URL? = nil, maxConcurrentJobs: Int = 2) {
        self.ffmpegURL = ffmpegURL
        self.maxConcurrentJobs = min(max(maxConcurrentJobs, 1), 4)
    }

    public var activeJobs: [FFmpegJob] {
        jobs.filter { $0.status == .running }
    }

    public var queuedJobs: [FFmpegJob] {
        jobs.filter { $0.status == .queued }
    }

    public var finishedJobs: [FFmpegJob] {
        jobs.filter { $0.status.isFinished }
    }

    public var hasRunningJobs: Bool {
        jobs.contains { $0.status == .running || $0.status == .queued }
    }

    public var aggregateProgress: Double {
        let active = activeJobs
        guard !active.isEmpty else { return 0 }
        return active.map(\.progress).reduce(0, +) / Double(active.count)
    }

    @discardableResult
    public func enqueue(plan: ExecutionPlan, workspaceTag: String) -> FFmpegJob {
        let job = FFmpegJob(workspaceTag: workspaceTag, plan: plan)
        jobs.insert(job, at: 0)
        scheduleNextIfNeeded()
        return job
    }

    public func cancel(jobID: UUID) {
        guard let job = jobs.first(where: { $0.id == jobID }) else { return }
        switch job.status {
        case .queued:
            job.status = .cancelled
            job.currentStepLabel = "Cancelled"
            job.finishedAt = Date()
        case .running:
            job.currentStepLabel = "Cancelling..."
            job.cancellationToken.cancel()
        case .completed, .failed, .cancelled:
            break
        }
    }

    public func retry(jobID: UUID) {
        guard let job = jobs.first(where: { $0.id == jobID }),
              job.status == .failed || job.status == .cancelled else { return }
        job.resetForRetry()
        scheduleNextIfNeeded()
    }

    public func clearFinished() {
        jobs.removeAll { $0.status.isFinished }
    }

    public func cancelAll() {
        for job in jobs where !job.status.isFinished {
            cancel(jobID: job.id)
        }
    }

    public func terminateAllActiveProcesses() {
        for job in jobs where job.status == .running || job.status == .queued {
            job.cancellationToken.cancel()
        }
        registry.terminateAll()
    }

    private func scheduleNextIfNeeded() {
        while activeJobs.count < maxConcurrentJobs,
              let nextJob = jobs.last(where: { $0.status == .queued }) {
            start(job: nextJob)
        }
    }

    private func start(job: FFmpegJob) {
        guard let ffmpegURL else {
            job.status = .failed
            job.errorMessage = "FFmpeg binary is not configured."
            job.currentStepLabel = "FFmpeg missing"
            job.finishedAt = Date()
            return
        }

        job.status = .running
        job.startedAt = Date()
        job.currentStepLabel = job.plan.steps.first?.label ?? "Starting..."

        Task { [weak self] in
            await self?.execute(job: job, ffmpegURL: ffmpegURL)
        }
    }

    private func execute(job: FFmpegJob, ffmpegURL: URL) async {
        defer {
            cleanupTempArtifacts(job.plan.tempArtifacts)
            scheduleNextIfNeeded()
        }

        let steps = job.plan.steps
        let totalWeight = max(0.001, steps.map(\.weight).reduce(0, +))
        var completedWeight = 0.0

        do {
            for (index, step) in steps.enumerated() {
                if job.cancellationToken.isCancelled {
                    throw FFmpegExecutionError.cancelled
                }

                job.currentStepIndex = index
                job.currentStepLabel = step.label
                job.appendLog("--- Step \(index + 1)/\(steps.count): \(step.label) ---")

                try materializePreparedFiles(step.preparedFiles)

                let stepWeightShare = step.weight / totalWeight
                let baseProgress = completedWeight / totalWeight

                try await FFmpegProcessRunner.run(
                    step: step,
                    ffmpegURL: ffmpegURL,
                    registry: registry,
                    cancellation: job.cancellationToken,
                    onProgress: { snapshot in
                        Task { @MainActor in
                            job.progress = min(0.999, baseProgress + snapshot.fraction * stepWeightShare)
                            job.speed = snapshot.speed
                            job.fps = snapshot.fps
                            job.estimatedRemainingSeconds = snapshot.estimatedRemainingSeconds
                        }
                    },
                    onLogLine: { line in
                        Task { @MainActor in
                            job.appendLog(line)
                        }
                    }
                )

                completedWeight += step.weight
                job.progress = min(1.0, completedWeight / totalWeight)
            }

            job.status = .completed
            job.progress = 1.0
            job.speed = nil
            job.estimatedRemainingSeconds = nil
            job.currentStepLabel = "Completed"
            job.finishedAt = Date()
            onJobCompleted?(job)
        } catch FFmpegExecutionError.cancelled {
            job.status = .cancelled
            job.currentStepLabel = "Cancelled"
            job.finishedAt = Date()
        } catch {
            job.status = .failed
            job.errorMessage = error.localizedDescription
            job.currentStepLabel = "Failed"
            job.finishedAt = Date()
            onJobCompleted?(job)
        }
    }

    private func materializePreparedFiles(_ files: [PreparedTempFile]) throws {
        for file in files {
            try file.contents.write(to: file.url, atomically: true, encoding: .utf8)
        }
    }

    private func cleanupTempArtifacts(_ urls: [URL]) {
        let fm = FileManager.default
        for url in urls {
            try? fm.removeItem(at: url)
        }
    }
}

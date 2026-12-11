import AppKit
import SwiftUI
import FFmpegCore

struct JobQueueInspectorView: View {
    @Bindable var jobQueue: JobQueue
    @State private var inspectedLogJob: FFmpegJob?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Job Queue")
                    .font(.headline)
                Spacer()
                if jobQueue.hasRunningJobs {
                    Button("Cancel All") {
                        jobQueue.cancelAll()
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                }
                if !jobQueue.finishedJobs.isEmpty {
                    Button("Clear Done") {
                        jobQueue.clearFinished()
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider()

            if jobQueue.jobs.isEmpty {
                ContentUnavailableView(
                    "Queue Empty",
                    systemImage: "tray",
                    description: Text("Configure any tool and click Queue & Run to start processing in the background.")
                )
            } else {
                List {
                    if !jobQueue.activeJobs.isEmpty {
                        Section("Running") {
                            ForEach(jobQueue.activeJobs) { job in
                                JobRowView(job: job, jobQueue: jobQueue, onViewLog: { inspectedLogJob = job })
                            }
                        }
                    }
                    if !jobQueue.queuedJobs.isEmpty {
                        Section("Queued") {
                            ForEach(jobQueue.queuedJobs) { job in
                                JobRowView(job: job, jobQueue: jobQueue, onViewLog: { inspectedLogJob = job })
                            }
                        }
                    }
                    if !jobQueue.finishedJobs.isEmpty {
                        Section("History") {
                            ForEach(jobQueue.finishedJobs) { job in
                                JobRowView(job: job, jobQueue: jobQueue, onViewLog: { inspectedLogJob = job })
                            }
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
        .sheet(item: $inspectedLogJob) { job in
            JobLogSheet(job: job)
        }
    }
}

private struct JobRowView: View {
    let job: FFmpegJob
    @Bindable var jobQueue: JobQueue
    let onViewLog: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                statusIcon
                Text(job.title)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                Spacer()
                Text(job.workspaceTag)
                    .font(.caption2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.secondary.opacity(0.14), in: Capsule())
            }

            if job.status == .running {
                ProgressView(value: job.progress)
                    .progressViewStyle(.linear)

                HStack(spacing: 8) {
                    Text("\(Int((job.progress * 100).rounded()))%")
                        .font(.caption2.monospacedDigit())
                    if let speed = job.formattedSpeed {
                        Text(speed)
                            .font(.caption2.monospacedDigit())
                    }
                    if let eta = job.formattedETA {
                        Text("ETA \(eta)")
                            .font(.caption2.monospacedDigit())
                    }
                    Spacer()
                    Text(job.currentStepLabel)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .foregroundStyle(.secondary)
            } else if let error = job.errorMessage {
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .lineLimit(2)
            } else {
                Text(job.currentStepLabel)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                if !job.status.isFinished {
                    Button("Cancel") {
                        jobQueue.cancel(jobID: job.id)
                    }
                    .controlSize(.mini)
                }

                if job.status == .completed, let outputURL = job.primaryOutputURL {
                    Button("Reveal in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([outputURL])
                    }
                    .controlSize(.mini)
                }

                if job.status == .failed || job.status == .cancelled {
                    Button("Retry") {
                        jobQueue.retry(jobID: job.id)
                    }
                    .controlSize(.mini)
                }

                Spacer()

                Button("Log") {
                    onViewLog()
                }
                .controlSize(.mini)
                .buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch job.status {
        case .queued:
            Image(systemName: "clock").foregroundStyle(.secondary)
        case .running:
            Image(systemName: "bolt.circle.fill").foregroundStyle(Color.accentColor)
        case .completed:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed:
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.red)
        case .cancelled:
            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
        }
    }
}

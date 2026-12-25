import AppKit
import QuickLook
import SwiftUI
import FFmpegCore

struct JobQueueInspectorView: View {
    @Bindable var appState: AppState
    @Bindable var jobQueue: JobQueue
    @State private var inspectedLogJob: FFmpegJob?
    @State private var quickLookURL: URL?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Job Queue")
                    .font(.headline)
                Spacer()
                if jobQueue.hasPendingOrRunningJobs {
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
                                JobRowView(
                                    job: job,
                                    appState: appState,
                                    jobQueue: jobQueue,
                                    onViewLog: { inspectedLogJob = job },
                                    onQuickLook: { url in quickLookURL = url }
                                )
                            }
                        }
                    }
                    if !jobQueue.queuedJobs.isEmpty {
                        Section("Queued") {
                            ForEach(jobQueue.queuedJobs) { job in
                                JobRowView(
                                    job: job,
                                    appState: appState,
                                    jobQueue: jobQueue,
                                    onViewLog: { inspectedLogJob = job },
                                    onQuickLook: { url in quickLookURL = url }
                                )
                            }
                        }
                    }
                    if !jobQueue.finishedJobs.isEmpty {
                        Section("History") {
                            ForEach(jobQueue.finishedJobs) { job in
                                JobRowView(
                                    job: job,
                                    appState: appState,
                                    jobQueue: jobQueue,
                                    onViewLog: { inspectedLogJob = job },
                                    onQuickLook: { url in quickLookURL = url }
                                )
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
        .quickLookPreview($quickLookURL)
    }
}

private struct JobRowView: View {
    let job: FFmpegJob
    @Bindable var appState: AppState
    @Bindable var jobQueue: JobQueue
    let onViewLog: () -> Void
    let onQuickLook: (URL) -> Void

    private var completedOutputURL: URL? {
        guard job.status == .completed,
              let url = job.primaryOutputURL,
              FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }
        return url
    }

    var body: some View {
        rowContent
            .padding(.vertical, 4)
            .modifier(DraggableOutputModifier(outputURL: completedOutputURL))
    }

    private var rowContent: some View {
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
                HStack(spacing: 6) {
                    Text(job.currentStepLabel)
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    if let sizeText = job.sizeComparisonText {
                        let isSavings = (job.savedPercentage ?? 0) > 0
                        Text(sizeText)
                            .font(.caption2.monospacedDigit().weight(.medium))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(
                                (isSavings ? Color.green : Color.secondary).opacity(0.16),
                                in: Capsule()
                            )
                            .foregroundStyle(isSavings ? Color.green : Color.secondary)
                            .lineLimit(1)
                    }
                }
            }

            HStack(spacing: 6) {
                if !job.status.isFinished {
                    Button("Cancel") {
                        jobQueue.cancel(jobID: job.id)
                    }
                    .controlSize(.mini)
                }

                if let outputURL = completedOutputURL {
                    Button {
                        onQuickLook(outputURL)
                    } label: {
                        Image(systemName: "eye")
                    }
                    .controlSize(.mini)
                    .help("Quick Look Preview")

                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([outputURL])
                    } label: {
                        Image(systemName: "folder")
                    }
                    .controlSize(.mini)
                    .help("Reveal in Finder")

                    Menu {
                        Button("Convert & Compress") {
                            appState.sendFiles([outputURL], to: .convert)
                        }
                        Button("Cut & Trim") {
                            appState.sendFiles([outputURL], to: .cutTrim)
                        }
                        Button("Merge Clips") {
                            appState.sendFiles([outputURL], to: .merge)
                        }
                        Button("Extract / Strip Audio") {
                            appState.sendFiles([outputURL], to: .audio)
                        }
                        Button("Video → Images") {
                            appState.sendFiles([outputURL], to: .imageSequence, forceVideoToImages: true)
                        }
                        Button("GIF & Animated Loops") {
                            appState.sendFiles([outputURL], to: .gifMaker)
                        }
                    } label: {
                        Text("Send to…")
                    }
                    .controlSize(.mini)
                    .fixedSize()
                }

                if job.canRetry {
                    Button("Retry") {
                        jobQueue.retry(jobID: job.id)
                    }
                    .controlSize(.mini)
                }

                if job.originSpec != nil && job.status.isFinished {
                    Button {
                        appState.loadSettingsFromJob(job)
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                    }
                    .controlSize(.mini)
                    .help("Load Settings Back into Tool")
                }

                Spacer()

                Button("Log") {
                    onViewLog()
                }
                .controlSize(.mini)
                .buttonStyle(.borderless)
            }
        }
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

private struct DraggableOutputModifier: ViewModifier {
    let outputURL: URL?

    func body(content: Content) -> some View {
        if let outputURL {
            content.draggable(outputURL)
        } else {
            content
        }
    }
}

import AppKit
import SwiftUI
import FFmpegCore

struct JobLogSheet: View {
    let job: FFmpegJob
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: StudioTheme.Spacing.md) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(job.title)
                        .font(.headline)
                    Text(job.currentStepLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(job.fullLogText, forType: .string)
                    copied = true
                    Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        copied = false
                    }
                } label: {
                    Label(copied ? "Copied" : "Copy Log", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.bordered)
                Button("Close") {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }

            ScrollView {
                Text(job.fullLogText.isEmpty ? "No log output yet." : job.fullLogText)
                    .font(.system(.caption2, design: .monospaced))
                    .textSelection(.enabled)
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .background(StudioTheme.codeSurface, in: RoundedRectangle(cornerRadius: StudioTheme.Radius.control, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: StudioTheme.Radius.control, style: .continuous)
                    .strokeBorder(StudioTheme.hairlineBorder, lineWidth: 1)
            )
        }
        .padding(StudioTheme.Spacing.lg)
        .frame(minWidth: 640, minHeight: 420)
    }
}

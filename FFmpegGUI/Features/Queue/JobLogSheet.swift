import AppKit
import SwiftUI
import FFmpegCore

struct JobLogSheet: View {
    let job: FFmpegJob
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(job.title)
                        .font(.headline)
                    Text(job.currentStepLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(copied ? "Copied" : "Copy Log") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(job.fullLogText, forType: .string)
                    copied = true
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
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
            .background(Color.black.opacity(0.2), in: RoundedRectangle(cornerRadius: 8))
        }
        .padding()
        .frame(minWidth: 640, minHeight: 420)
    }
}

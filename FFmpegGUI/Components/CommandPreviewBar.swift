import AppKit
import SwiftUI
import FFmpegCore

/// Sticky bottom bar showing the live compiled FFmpeg command, output path, and primary Queue button.
struct CommandPreviewBar: View {
    let planResult: Result<ExecutionPlan, Error>?
    let outputLabel: String
    let outputPath: String
    let canChooseOutput: Bool
    let actionTitle: String
    let isActionDisabled: Bool
    let onChooseOutput: () -> Void
    let onRun: () -> Void

    @State private var showCommand = false
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if showCommand {
                commandDrawer
            }

            HStack(spacing: 12) {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        showCommand.toggle()
                    }
                } label: {
                    Label(
                        showCommand ? "Hide Command" : "Command",
                        systemImage: "terminal"
                    )
                    .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                HStack(spacing: 6) {
                    Text(outputLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(outputPath.isEmpty ? "Choose destination…" : outputPath)
                        .font(.caption)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(outputPath.isEmpty ? .tertiary : .primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Color.secondary.opacity(0.2), lineWidth: 1)
                )

                if canChooseOutput {
                    Button("Save As…", action: onChooseOutput)
                        .buttonStyle(.bordered)
                }

                Button(action: onRun) {
                    Label(actionTitle, systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(isActionDisabled)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.bar)
        .overlay(alignment: .top) {
            Divider()
        }
    }

    @ViewBuilder
    private var commandDrawer: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Live FFmpeg Command")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if case .success(let plan) = planResult {
                    Button(copied ? "Copied" : "Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(plan.combinedDisplayCommand, forType: .string)
                        copied = true
                        Task {
                            try? await Task.sleep(for: .seconds(1.5))
                            copied = false
                        }
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                }
            }

            switch planResult {
            case .success(let plan):
                ScrollView(.horizontal, showsIndicators: true) {
                    Text(plan.combinedDisplayCommand)
                        .font(.system(.caption2, design: .monospaced))
                        .textSelection(.enabled)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 6))
            case .failure(let error):
                Text(error.localizedDescription)
                    .font(.caption)
                    .foregroundStyle(.orange)
            case nil:
                Text("Select source media to preview the generated command.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
    }
}

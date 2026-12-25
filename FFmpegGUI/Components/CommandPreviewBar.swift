import AppKit
import SwiftUI
import FFmpegCore

/// Sticky bottom execution bar with clickable destination well, live command drawer (`⌘K`), and primary Run button (`⌘↩`).
struct CommandPreviewBar: View {
    let planResult: Result<ExecutionPlan, Error>?
    let outputLabel: String
    let outputPath: String
    let canChooseOutput: Bool
    let actionTitle: String
    let isActionDisabled: Bool
    @Binding var showCommand: Bool
    let onChooseOutput: () -> Void
    let onRun: () -> Void

    @State private var copied = false
    @State private var pathHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: StudioTheme.Spacing.sm + 2) {
            if showCommand {
                commandDrawer
                    .transition(reduceMotion ? .identity : .opacity.combined(with: .move(edge: .bottom)))
            }

            HStack(spacing: StudioTheme.Spacing.md) {
                Button {
                    withAnimation(StudioTheme.smoothAnimation(reduceMotion: reduceMotion)) {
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
                .help("Toggle live FFmpeg command preview (⌘K)")

                Button(action: onChooseOutput) {
                    HStack(spacing: 6) {
                        Image(systemName: "folder")
                            .font(.caption)
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(.secondary)
                        Text(outputLabel)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        Text(outputPath.isEmpty ? "Choose destination…" : outputPath)
                            .font(.caption)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(outputPath.isEmpty ? .tertiary : .primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if canChooseOutput {
                            Text("Change…")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        pathHovered && canChooseOutput ? StudioTheme.hoverSurface : StudioTheme.subtleSurface,
                        in: RoundedRectangle(cornerRadius: StudioTheme.Radius.control, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: StudioTheme.Radius.control, style: .continuous)
                            .strokeBorder(StudioTheme.hairlineBorder, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .disabled(!canChooseOutput)
                .onHover { pathHovered = $0 }
                .help(canChooseOutput ? "Click to choose output destination" : "Add source media first")
                .accessibilityLabel("\(outputLabel) \(outputPath.isEmpty ? "No destination selected" : outputPath)")
                .accessibilityHint(canChooseOutput ? "Opens save location dialog" : "")

                Button(action: onRun) {
                    Label(actionTitle, systemImage: "play.fill")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 4)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(isActionDisabled)
                .help("\(actionTitle) (⌘↩)")
            }
        }
        .padding(.horizontal, StudioTheme.Spacing.lg)
        .padding(.vertical, StudioTheme.Spacing.md)
        .background(.bar)
        .overlay(alignment: .top) {
            Divider()
        }
    }

    @ViewBuilder
    private var commandDrawer: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Live FFmpeg Command", systemImage: "terminal")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if case .success(let plan) = planResult {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(plan.combinedDisplayCommand, forType: .string)
                        copied = true
                        Task {
                            try? await Task.sleep(for: .seconds(1.5))
                            copied = false
                        }
                    } label: {
                        Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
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
                        .foregroundStyle(.primary)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .background(StudioTheme.codeSurface, in: RoundedRectangle(cornerRadius: StudioTheme.Radius.chip, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: StudioTheme.Radius.chip, style: .continuous)
                        .strokeBorder(StudioTheme.hairlineBorder, lineWidth: 1)
                )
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
        .padding(StudioTheme.Spacing.md)
        .background(StudioTheme.cardBackground, in: RoundedRectangle(cornerRadius: StudioTheme.Radius.control + 2, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: StudioTheme.Radius.control + 2, style: .continuous)
                .strokeBorder(StudioTheme.hairlineBorder, lineWidth: 1)
        )
    }
}

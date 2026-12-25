import SwiftUI

/// Unified single-window horizontal tab bar for switching between FFmpegGUI tools.
struct StudioTabBar: View {
    @Binding var selectedWorkspace: Workspace
    let fileCounts: [Workspace: Int]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(Workspace.allCases) { workspace in
                    StudioTabItem(
                        workspace: workspace,
                        isSelected: selectedWorkspace == workspace,
                        fileCount: fileCounts[workspace] ?? 0
                    ) {
                        withAnimation(StudioTheme.smoothAnimation(reduceMotion: reduceMotion)) {
                            selectedWorkspace = workspace
                        }
                    }
                }
            }
            .padding(.horizontal, StudioTheme.Spacing.lg)
            .padding(.vertical, 7)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .center)
        }
        .background(.bar)
        .overlay(alignment: .bottom) {
            Divider()
        }
    }
}

private struct StudioTabItem: View {
    let workspace: Workspace
    let isSelected: Bool
    let fileCount: Int
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: workspace.systemImage)
                    .font(.subheadline.weight(isSelected ? .semibold : .regular))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(isSelected ? workspace.accentColor : .secondary)

                Text(workspace.tabTitle)
                    .font(.subheadline.weight(isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)

                if fileCount > 0 {
                    Text("\(fileCount)")
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(
                            (isSelected ? workspace.accentColor : Color.secondary).opacity(isSelected ? 0.16 : 0.14),
                            in: Capsule()
                        )
                        .foregroundStyle(isSelected ? workspace.accentColor : .secondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(backgroundView)
            .overlay(
                RoundedRectangle(cornerRadius: StudioTheme.Radius.control, style: .continuous)
                    .strokeBorder(
                        isSelected ? StudioTheme.hairlineBorder : .clear,
                        lineWidth: 1
                    )
            )
            .shadow(
                color: (isSelected && colorScheme == .light) ? Color.black.opacity(0.05) : .clear,
                radius: 2,
                x: 0,
                y: 1
            )
            .contentShape(RoundedRectangle(cornerRadius: StudioTheme.Radius.control, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(StudioTheme.quickAnimation(reduceMotion: reduceMotion)) {
                isHovered = hovering
            }
        }
        .help("\(workspace.title) — \(workspace.shortHint) (\(workspace.shortcutDisplay))")
        .accessibilityLabel(fileCount > 0 ? "\(workspace.title), \(fileCount) loaded" : workspace.title)
        .accessibilityHint("\(workspace.shortHint). Shortcut \(workspace.shortcutDisplay)")
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
    }

    private var backgroundView: some View {
        RoundedRectangle(cornerRadius: StudioTheme.Radius.control, style: .continuous)
            .fill(
                isSelected
                    ? StudioTheme.cardBackground
                    : (isHovered ? StudioTheme.hoverSurface : Color.clear)
            )
    }
}

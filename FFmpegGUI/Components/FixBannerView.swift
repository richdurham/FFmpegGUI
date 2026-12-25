import SwiftUI
import FFmpegCore

/// Actionable warning/info banner offering 1-click fixes (Crop / Pad / Scale / Fit).
struct FixBannerView: View {
    let warning: MediaWarning
    let onSelectFix: (FixAction) -> Void

    private var tintColor: Color {
        warning.severity == .warning ? .orange : .accentColor
    }

    private var surfaceColor: Color {
        warning.severity == .warning ? StudioTheme.warningSurface : StudioTheme.infoSurface
    }

    private var iconName: String {
        warning.severity == .warning ? "exclamationmark.triangle.fill" : "info.circle.fill"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: StudioTheme.Spacing.sm) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: iconName)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(tintColor)
                    .font(.title3)

                VStack(alignment: .leading, spacing: 3) {
                    Text(warning.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(warning.message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            if !warning.actions.isEmpty {
                HStack(spacing: StudioTheme.Spacing.sm) {
                    ForEach(warning.actions) { action in
                        Button(action.title) {
                            onSelectFix(action)
                        }
                        .buttonStyle(.bordered)
                        .tint(tintColor)
                        .controlSize(.small)
                    }
                }
                .padding(.leading, 30)
            }
        }
        .padding(StudioTheme.Spacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(surfaceColor, in: RoundedRectangle(cornerRadius: StudioTheme.Radius.control + 2, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: StudioTheme.Radius.control + 2, style: .continuous)
                .strokeBorder(tintColor.opacity(0.32), lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
    }
}

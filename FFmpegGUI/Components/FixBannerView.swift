import SwiftUI
import FFmpegCore

/// Actionable warning/info banner offering 1-click fixes (Crop / Pad / Scale / Fit).
struct FixBannerView: View {
    let warning: MediaWarning
    let onSelectFix: (FixAction) -> Void

    private var tintColor: Color {
        warning.severity == .warning ? .orange : .accentColor
    }

    private var iconName: String {
        warning.severity == .warning ? "exclamationmark.triangle.fill" : "info.circle.fill"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: iconName)
                    .foregroundStyle(tintColor)
                    .font(.title3)

                VStack(alignment: .leading, spacing: 3) {
                    Text(warning.title)
                        .font(.subheadline.weight(.semibold))
                    Text(warning.message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            if !warning.actions.isEmpty {
                HStack(spacing: 8) {
                    ForEach(warning.actions) { action in
                        Button(action.title) {
                            onSelectFix(action)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                .padding(.leading, 28)
            }
        }
        .padding(12)
        .background(tintColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(tintColor.opacity(0.35), lineWidth: 1)
        )
    }
}

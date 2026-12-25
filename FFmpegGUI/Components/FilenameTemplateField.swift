import SwiftUI
import FFmpegCore

/// Reusable batch filename template input with clickable token chips and live preview.
struct FilenameTemplateField: View {
    @Binding var template: String
    let previewFilename: String?

    var body: some View {
        VStack(alignment: .leading, spacing: StudioTheme.Spacing.sm) {
            TextField("Filename Template", text: $template)
                .textFieldStyle(.roundedBorder)
                .font(.system(.body, design: .monospaced))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(FilenameTemplateEngine.availableTokens, id: \.self) { token in
                        Button(token) {
                            if template.isEmpty || template.hasSuffix("_") || template.hasSuffix("-") {
                                template += token
                            } else {
                                template += "_\(token)"
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .help("Insert \(token) token")
                    }
                }
            }

            if let previewFilename {
                HStack(spacing: 6) {
                    Text("Preview:")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text(previewFilename)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(StudioTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                }
            }
        }
    }
}

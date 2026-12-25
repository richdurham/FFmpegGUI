import SwiftUI
import FFmpegCore

/// Reusable batch filename template input with clickable token chips and live preview.
struct FilenameTemplateField: View {
    @Binding var template: String
    let previewFilename: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Filename Template", text: $template)
                .font(.system(.body, design: .monospaced))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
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
                    }
                }
            }

            if let previewFilename {
                HStack(spacing: 4) {
                    Text("Preview:")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(previewFilename)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
    }
}

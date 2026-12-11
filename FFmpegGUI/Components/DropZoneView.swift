import SwiftUI
import UniformTypeIdentifiers

/// Reusable drag-and-drop source well with Browse button.
struct DropZoneView: View {
    let title: String
    let subtitle: String
    let systemImage: String
    let allowsMultiple: Bool
    let acceptsFolders: Bool
    let onSelectBrowse: () -> Void
    let onDropURLs: ([URL]) -> Void

    @State private var isTargeted = false

    init(
        title: String,
        subtitle: String,
        systemImage: String = "arrow.down.doc",
        allowsMultiple: Bool = false,
        acceptsFolders: Bool = false,
        onSelectBrowse: @escaping () -> Void,
        onDropURLs: @escaping ([URL]) -> Void
    ) {
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
        self.allowsMultiple = allowsMultiple
        self.acceptsFolders = acceptsFolders
        self.onSelectBrowse = onSelectBrowse
        self.onDropURLs = onDropURLs
    }

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(isTargeted ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.1))
                    .frame(width: 44, height: 44)
                Image(systemName: systemImage)
                    .font(.title2)
                    .foregroundStyle(isTargeted ? Color.accentColor : Color.secondary)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("Browse…", action: onSelectBrowse)
                .buttonStyle(.bordered)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(isTargeted ? Color.accentColor.opacity(0.08) : Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(
                    isTargeted ? Color.accentColor : Color.secondary.opacity(0.25),
                    style: StrokeStyle(lineWidth: isTargeted ? 2 : 1, dash: [6, 4])
                )
        )
        .dropDestination(for: URL.self) { items, _ in
            guard !items.isEmpty else { return false }
            let filtered = items.filter { url in
                var isDir: ObjCBool = false
                let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
                guard exists else { return false }
                return acceptsFolders ? true : !isDir.boolValue
            }
            let payload = allowsMultiple ? filtered : Array(filtered.prefix(1))
            guard !payload.isEmpty else { return false }
            onDropURLs(payload)
            return true
        } isTargeted: { targeted in
            withAnimation(.easeInOut(duration: 0.15)) {
                isTargeted = targeted
            }
        }
    }
}

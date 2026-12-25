import SwiftUI
import UniformTypeIdentifiers

/// Friendly hero or compact drag-and-drop source well with clear visual signifiers.
struct DropZoneView: View {
    let title: String
    let subtitle: String
    let systemImage: String
    let allowsMultiple: Bool
    let acceptsFolders: Bool
    let isCompact: Bool
    let accentColor: Color
    let supportedFormatsHint: String?
    let browseTitle: String
    let onClear: (() -> Void)?
    let onSelectBrowse: () -> Void
    let onDropURLs: ([URL]) -> Void

    @State private var isTargeted = false
    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        title: String,
        subtitle: String,
        systemImage: String = "arrow.down.doc",
        allowsMultiple: Bool = false,
        acceptsFolders: Bool = false,
        isCompact: Bool = false,
        accentColor: Color = .accentColor,
        supportedFormatsHint: String? = nil,
        browseTitle: String? = nil,
        onClear: (() -> Void)? = nil,
        onSelectBrowse: @escaping () -> Void,
        onDropURLs: @escaping ([URL]) -> Void
    ) {
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
        self.allowsMultiple = allowsMultiple
        self.acceptsFolders = acceptsFolders
        self.isCompact = isCompact
        self.accentColor = accentColor
        self.supportedFormatsHint = supportedFormatsHint
        self.browseTitle = browseTitle ?? (isCompact ? (allowsMultiple ? "Add More…" : "Replace…") : (acceptsFolders ? "Choose Folder or Files…" : (allowsMultiple ? "Choose Files…" : "Choose File…")))
        self.onClear = onClear
        self.onSelectBrowse = onSelectBrowse
        self.onDropURLs = onDropURLs
    }

    var body: some View {
        Group {
            if isCompact {
                compactLayout
            } else {
                heroLayout
            }
        }
        .background(backgroundShape)
        .overlay(borderOverlay)
        .scaleEffect((isTargeted && !reduceMotion) ? 1.008 : 1.0)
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
            withAnimation(StudioTheme.quickAnimation(reduceMotion: reduceMotion)) {
                isTargeted = targeted
            }
        }
        .onHover { hovering in
            withAnimation(StudioTheme.quickAnimation(reduceMotion: reduceMotion)) {
                isHovered = hovering
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(title). \(subtitle)")
    }

    private var heroLayout: some View {
        VStack(spacing: StudioTheme.Spacing.md) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(accentColor.opacity(isTargeted ? 0.22 : 0.13))
                    .frame(width: 56, height: 56)
                Image(systemName: isTargeted ? "arrow.down.circle.fill" : systemImage)
                    .font(.system(size: 25, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(accentColor)
            }

            VStack(spacing: 4) {
                Text(title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 460)
            }

            Button(action: onSelectBrowse) {
                Label(browseTitle, systemImage: acceptsFolders ? "folder.badge.plus" : "plus.circle.fill")
                    .padding(.horizontal, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(accentColor)
            .controlSize(.large)

            if let supportedFormatsHint {
                Text(supportedFormatsHint)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.tertiary)
                    .padding(.top, 2)
            }
        }
        .padding(.horizontal, StudioTheme.Spacing.xxl)
        .padding(.vertical, 28)
        .frame(maxWidth: .infinity, minHeight: 196)
    }

    private var compactLayout: some View {
        HStack(spacing: StudioTheme.Spacing.md) {
            ZStack {
                RoundedRectangle(cornerRadius: StudioTheme.Radius.control + 2, style: .continuous)
                    .fill(accentColor.opacity(isTargeted ? 0.22 : 0.12))
                    .frame(width: 38, height: 38)
                Image(systemName: systemImage)
                    .font(.body.weight(.semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(accentColor)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            if let onClear {
                Button("Clear", role: .destructive, action: onClear)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }

            Button(browseTitle, action: onSelectBrowse)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(StudioTheme.Spacing.md)
        .frame(maxWidth: .infinity)
    }

    private var radius: CGFloat {
        isCompact ? StudioTheme.Radius.card : StudioTheme.Radius.hero
    }

    private var backgroundShape: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(
                isTargeted
                    ? accentColor.opacity(0.08)
                    : (isHovered ? StudioTheme.hoverSurface : StudioTheme.cardBackground)
            )
    }

    private var borderOverlay: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .strokeBorder(
                isTargeted ? accentColor : (isHovered ? accentColor.opacity(0.45) : StudioTheme.hairlineBorder),
                style: StrokeStyle(
                    lineWidth: isTargeted ? 2 : 1.25,
                    dash: isTargeted ? [] : (isCompact ? [] : [7, 5])
                )
            )
    }
}

import SwiftUI

/// Centered, scrollable studio canvas giving every workspace calm margins and comfortable line length.
struct StudioWorkspaceCanvas<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: StudioTheme.Spacing.lg) {
                content()
            }
            .frame(maxWidth: 820, alignment: .leading)
            .padding(.horizontal, StudioTheme.Spacing.xxl)
            .padding(.vertical, StudioTheme.Spacing.xl)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

/// Elevated tactile card container with consistent padding, radius, hairline border, and gentle Light Mode lift.
struct StudioCard<Content: View, Trailing: View>: View {
    let title: String?
    let subtitle: String?
    let systemImage: String?
    let accentColor: Color
    let trailing: () -> Trailing
    @ViewBuilder let content: () -> Content

    @Environment(\.colorScheme) private var colorScheme

    init(
        title: String? = nil,
        subtitle: String? = nil,
        systemImage: String? = nil,
        accentColor: Color = .accentColor,
        @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() },
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
        self.accentColor = accentColor
        self.trailing = trailing
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: StudioTheme.Spacing.md) {
            if let title {
                HStack(alignment: .firstTextBaseline, spacing: StudioTheme.Spacing.sm) {
                    if let systemImage {
                        Image(systemName: systemImage)
                            .font(.subheadline.weight(.semibold))
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(accentColor)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.headline)
                            .foregroundStyle(.primary)
                        if let subtitle {
                            Text(subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    trailing()
                }
            }

            content()
        }
        .padding(StudioTheme.Spacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(StudioTheme.cardBackground, in: RoundedRectangle(cornerRadius: StudioTheme.Radius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: StudioTheme.Radius.card, style: .continuous)
                .strokeBorder(StudioTheme.hairlineBorder, lineWidth: 1)
        )
        .shadow(
            color: colorScheme == .light ? Color.black.opacity(0.04) : .clear,
            radius: 4,
            x: 0,
            y: 1
        )
    }
}

/// Progressive-disclosure card with a live plain-English summary visible even while collapsed.
struct StudioDisclosureCard<Content: View>: View {
    let title: String
    let summary: String
    let systemImage: String
    let accentColor: Color
    @ViewBuilder let content: () -> Content

    @State private var isExpanded: Bool
    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    init(
        title: String,
        summary: String,
        systemImage: String = "slider.horizontal.3",
        accentColor: Color = .secondary,
        initiallyExpanded: Bool = false,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.summary = summary
        self.systemImage = systemImage
        self.accentColor = accentColor
        self._isExpanded = State(initialValue: initiallyExpanded)
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(StudioTheme.smoothAnimation(reduceMotion: reduceMotion)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: StudioTheme.Spacing.md) {
                    ZStack {
                        RoundedRectangle(cornerRadius: StudioTheme.Radius.control, style: .continuous)
                            .fill(StudioTheme.subtleSurface)
                            .frame(width: 28, height: 28)
                        Image(systemName: systemImage)
                            .font(.caption.weight(.semibold))
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(isExpanded ? accentColor : .secondary)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        if !summary.isEmpty {
                            Text(summary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .padding(.horizontal, StudioTheme.Spacing.lg)
                .padding(.vertical, StudioTheme.Spacing.md)
                .contentShape(Rectangle())
                .background(
                    isHovered
                        ? StudioTheme.hoverSurface
                        : Color.clear
                )
            }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
            .accessibilityLabel("\(title), \(summary)")
            .accessibilityHint(isExpanded ? "Collapses options" : "Expands options")
            .accessibilityAddTraits(.isButton)

            if isExpanded {
                Divider()
                    .padding(.horizontal, StudioTheme.Spacing.lg)

                VStack(alignment: .leading, spacing: StudioTheme.Spacing.md) {
                    content()
                }
                .padding(StudioTheme.Spacing.lg)
                .transition(reduceMotion ? .identity : .opacity.combined(with: .move(edge: .top)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(StudioTheme.cardBackground, in: RoundedRectangle(cornerRadius: StudioTheme.Radius.card, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: StudioTheme.Radius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: StudioTheme.Radius.card, style: .continuous)
                .strokeBorder(StudioTheme.hairlineBorder, lineWidth: 1)
        )
        .shadow(
            color: colorScheme == .light ? Color.black.opacity(0.03) : .clear,
            radius: 3,
            x: 0,
            y: 1
        )
    }
}

/// Friendly 1-click goal button (Donald Norman signifier) for common beginner workflows.
struct StudioQuickGoalButton: View {
    let title: String
    let subtitle: String
    let systemImage: String
    let accentColor: Color
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        title: String,
        subtitle: String,
        systemImage: String,
        accentColor: Color = .accentColor,
        isSelected: Bool,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
        self.accentColor = accentColor
        self.isSelected = isSelected
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: systemImage)
                        .font(.subheadline.weight(.semibold))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(isSelected ? accentColor : .secondary)
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(accentColor)
                    }
                }
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(StudioTheme.Spacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: StudioTheme.Radius.control + 2, style: .continuous)
                    .fill(
                        isSelected
                            ? accentColor.opacity(0.11)
                            : (isHovered ? StudioTheme.hoverSurface : StudioTheme.subtleSurface)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: StudioTheme.Radius.control + 2, style: .continuous)
                    .strokeBorder(
                        isSelected ? accentColor.opacity(0.65) : StudioTheme.hairlineBorder,
                        lineWidth: isSelected ? 1.5 : 1
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(StudioTheme.quickAnimation(reduceMotion: reduceMotion)) {
                isHovered = hovering
            }
        }
        .accessibilityLabel("\(title). \(subtitle)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Aligned two-column control row for clean settings layout inside `StudioCard` and `StudioDisclosureCard`.
struct StudioControlRow<Control: View>: View {
    let label: String
    let caption: String?
    @ViewBuilder let control: () -> Control

    init(_ label: String, caption: String? = nil, @ViewBuilder control: @escaping () -> Control) {
        self.label = label
        self.caption = caption
        self.control = control
    }

    var body: some View {
        HStack(alignment: .center, spacing: StudioTheme.Spacing.lg) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                if let caption {
                    Text(caption)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 16)
            control()
        }
    }
}

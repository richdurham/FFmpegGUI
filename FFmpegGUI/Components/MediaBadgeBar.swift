import SwiftUI
import FFmpegCore

/// High-contrast compact inline metadata chips for a media file.
struct MediaBadgeBar: View {
    let chips: [String]

    init(media: MediaInfo) {
        self.chips = media.summaryChips
    }

    init(chips: [String]) {
        self.chips = chips
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(chips.enumerated()), id: \.offset) { _, chip in
                    Text(chip)
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(StudioTheme.subtleSurface, in: Capsule())
                        .overlay(
                            Capsule()
                                .strokeBorder(StudioTheme.hairlineBorder, lineWidth: 0.75)
                        )
                        .foregroundStyle(.primary.opacity(0.78))
                }
            }
        }
    }
}

import AppKit
import SwiftUI
import FFmpegCore

/// Visual timeline scrubber with filmstrip thumbnails, draggable trim handles, segment highlights, and playhead.
struct InteractiveTimelineView: View {
    let duration: Double
    @Binding var currentTime: Double
    @Binding var trimStart: Double
    @Binding var trimEnd: Double
    let mode: CutMode
    let segments: [TimeSegment]
    let thumbnails: [NSImage]
    let onSeek: (Double) -> Void

    private let handleWidth: CGFloat = 12
    private let trackHeight: CGFloat = 48

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let trackWidth = max(1, geo.size.width)
                let safeDuration = max(0.1, duration)

                ZStack(alignment: .leading) {
                    ZStack {
                        RoundedRectangle(cornerRadius: StudioTheme.Radius.chip, style: .continuous)
                            .fill(StudioTheme.subtleSurface)

                        if !thumbnails.isEmpty {
                            HStack(spacing: 0) {
                                ForEach(Array(thumbnails.enumerated()), id: \.offset) { _, image in
                                    Image(nsImage: image)
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                        .frame(width: trackWidth / CGFloat(thumbnails.count), height: trackHeight)
                                        .clipped()
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: StudioTheme.Radius.chip, style: .continuous))
                        }
                    }
                    .frame(height: trackHeight)
                    .overlay(
                        RoundedRectangle(cornerRadius: StudioTheme.Radius.chip, style: .continuous)
                            .strokeBorder(StudioTheme.hairlineBorder, lineWidth: 1)
                    )

                    if mode == .singleTrim {
                        let startX = CGFloat(trimStart / safeDuration) * trackWidth
                        let endX = CGFloat(trimEnd / safeDuration) * trackWidth

                        if startX > 0 {
                            Rectangle()
                                .fill(Color.black.opacity(0.48))
                                .frame(width: startX, height: trackHeight)
                                .clipShape(RoundedRectangle(cornerRadius: StudioTheme.Radius.chip, style: .continuous))
                        }
                        if endX < trackWidth {
                            Rectangle()
                                .fill(Color.black.opacity(0.48))
                                .frame(width: max(0, trackWidth - endX), height: trackHeight)
                                .offset(x: endX)
                                .clipShape(RoundedRectangle(cornerRadius: StudioTheme.Radius.chip, style: .continuous))
                        }

                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(Workspace.cutTrim.accentColor, lineWidth: 2)
                            .frame(width: max(4, endX - startX), height: trackHeight)
                            .offset(x: startX)

                        trimHandle(color: Workspace.cutTrim.accentColor)
                            .offset(x: max(0, min(trackWidth - handleWidth, startX - handleWidth / 2)))
                            .gesture(
                                DragGesture()
                                    .onChanged { value in
                                        let ratio = min(max(0, value.location.x / trackWidth), 1)
                                        let newTime = Double(ratio) * safeDuration
                                        trimStart = min(newTime, max(0, trimEnd - 0.05))
                                        onSeek(trimStart)
                                    }
                            )
                            .accessibilityLabel("Trim start handle")

                        trimHandle(color: Workspace.cutTrim.accentColor)
                            .offset(x: max(0, min(trackWidth - handleWidth, endX - handleWidth / 2)))
                            .gesture(
                                DragGesture()
                                    .onChanged { value in
                                        let ratio = min(max(0, value.location.x / trackWidth), 1)
                                        let newTime = Double(ratio) * safeDuration
                                        trimEnd = max(newTime, min(safeDuration, trimStart + 0.05))
                                        onSeek(trimEnd)
                                    }
                            )
                            .accessibilityLabel("Trim end handle")
                    } else {
                        ForEach(segments) { seg in
                            let sx = CGFloat(seg.startSeconds / safeDuration) * trackWidth
                            let ex = CGFloat(seg.endSeconds / safeDuration) * trackWidth
                            let segColor: Color = mode == .keepSegments ? .green : .red
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(segColor.opacity(0.32))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .strokeBorder(segColor, lineWidth: 1.5)
                                )
                                .frame(width: max(3, ex - sx), height: trackHeight - 4)
                                .offset(x: sx)
                        }
                    }

                    let playX = CGFloat(min(max(0, currentTime / safeDuration), 1)) * trackWidth
                    RoundedRectangle(cornerRadius: 1)
                        .fill(Color.white)
                        .frame(width: 2.5, height: trackHeight + 8)
                        .shadow(color: .black.opacity(0.65), radius: 1.5)
                        .offset(x: min(max(0, playX - 1.25), trackWidth - 2.5))
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let ratio = min(max(0, value.location.x / trackWidth), 1)
                            onSeek(Double(ratio) * safeDuration)
                        }
                )
            }
            .frame(height: trackHeight + 8)

            HStack {
                Text(ArgumentTokenizer.formatTimecode(currentTime))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.primary)
                Spacer()
                if mode == .singleTrim {
                    Text("Trim: \(ArgumentTokenizer.formatTimecode(trimStart)) → \(ArgumentTokenizer.formatTimecode(trimEnd))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                } else {
                    Text("\(segments.count) segment\(segments.count == 1 ? "" : "s")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(ArgumentTokenizer.formatTimecode(duration))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Video timeline")
    }

    private func trimHandle(color: Color) -> some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(color)
            .frame(width: handleWidth, height: trackHeight + 2)
            .overlay(
                RoundedRectangle(cornerRadius: 1)
                    .fill(Color.white.opacity(0.92))
                    .frame(width: 2, height: 18)
            )
            .shadow(color: Color.black.opacity(0.22), radius: 1.5, x: 0, y: 1)
    }
}

import AppKit
import SwiftUI
import FFmpegCore

/// Visual timeline scrubber with optional filmstrip thumbnails, draggable trim handles, segment highlights, and playhead.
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
    private let trackHeight: CGFloat = 46

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let trackWidth = max(1, geo.size.width)
                let safeDuration = max(0.1, duration)

                ZStack(alignment: .leading) {
                    // Track background + filmstrip thumbnails
                    ZStack {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color.secondary.opacity(0.18))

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
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                    }
                    .frame(height: trackHeight)

                    if mode == .singleTrim {
                        let startX = CGFloat(trimStart / safeDuration) * trackWidth
                        let endX = CGFloat(trimEnd / safeDuration) * trackWidth

                        // Dim excluded left/right regions for immediate visual clarity
                        if startX > 0 {
                            Rectangle()
                                .fill(Color.black.opacity(0.5))
                                .frame(width: startX, height: trackHeight)
                        }
                        if endX < trackWidth {
                            Rectangle()
                                .fill(Color.black.opacity(0.5))
                                .frame(width: max(0, trackWidth - endX), height: trackHeight)
                                .offset(x: endX)
                        }

                        // Active kept range frame
                        RoundedRectangle(cornerRadius: 4)
                            .strokeBorder(Color.accentColor, lineWidth: 2)
                            .frame(width: max(4, endX - startX), height: trackHeight)
                            .offset(x: startX)

                        // Left handle
                        trimHandle(color: .accentColor)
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

                        // Right handle
                        trimHandle(color: .accentColor)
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
                    } else {
                        // Multi-segment markers
                        ForEach(segments) { seg in
                            let sx = CGFloat(seg.startSeconds / safeDuration) * trackWidth
                            let ex = CGFloat(seg.endSeconds / safeDuration) * trackWidth
                            let segColor: Color = mode == .keepSegments ? .green : .red
                            RoundedRectangle(cornerRadius: 4)
                                .fill(segColor.opacity(0.35))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 4)
                                        .strokeBorder(segColor, lineWidth: 1.5)
                                )
                                .frame(width: max(3, ex - sx), height: trackHeight - 4)
                                .offset(x: sx)
                        }
                    }

                    // Playhead
                    let playX = CGFloat(min(max(0, currentTime / safeDuration), 1)) * trackWidth
                    Rectangle()
                        .fill(Color.white)
                        .frame(width: 2, height: trackHeight + 8)
                        .shadow(color: .black.opacity(0.6), radius: 1.5)
                        .offset(x: min(max(0, playX - 1), trackWidth - 2))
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
                Spacer()
                if mode == .singleTrim {
                    Text("Trim: \(ArgumentTokenizer.formatTimecode(trimStart)) → \(ArgumentTokenizer.formatTimecode(trimEnd))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                } else {
                    Text("\(segments.count) segment(s)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(ArgumentTokenizer.formatTimecode(duration))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func trimHandle(color: Color) -> some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(color)
            .frame(width: handleWidth, height: trackHeight + 2)
            .overlay(
                RoundedRectangle(cornerRadius: 1)
                    .fill(Color.white.opacity(0.9))
                    .frame(width: 2, height: 20)
            )
    }
}

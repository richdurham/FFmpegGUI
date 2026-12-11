import SwiftUI
import FFmpegCore

/// Visual timeline scrubber with draggable trim handles, segment highlights, and playhead.
struct InteractiveTimelineView: View {
    let duration: Double
    @Binding var currentTime: Double
    @Binding var trimStart: Double
    @Binding var trimEnd: Double
    let mode: CutMode
    let segments: [TimeSegment]
    let onSeek: (Double) -> Void

    private let handleWidth: CGFloat = 12

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let trackWidth = max(1, geo.size.width)
                let safeDuration = max(0.1, duration)

                ZStack(alignment: .leading) {
                    // Track background
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.secondary.opacity(0.18))
                        .frame(height: 36)

                    if mode == .singleTrim {
                        let startX = CGFloat(trimStart / safeDuration) * trackWidth
                        let endX = CGFloat(trimEnd / safeDuration) * trackWidth

                        // Active kept range
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.accentColor.opacity(0.28))
                            .overlay(
                                RoundedRectangle(cornerRadius: 4)
                                    .strokeBorder(Color.accentColor, lineWidth: 1.5)
                            )
                            .frame(width: max(4, endX - startX), height: 36)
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
                                        .strokeBorder(segColor, lineWidth: 1)
                                )
                                .frame(width: max(3, ex - sx), height: 32)
                                .offset(x: sx)
                        }
                    }

                    // Playhead
                    let playX = CGFloat(min(max(0, currentTime / safeDuration), 1)) * trackWidth
                    Rectangle()
                        .fill(Color.white)
                        .frame(width: 2, height: 44)
                        .shadow(color: .black.opacity(0.5), radius: 1)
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
            .frame(height: 44)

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
            .frame(width: handleWidth, height: 38)
            .overlay(
                RoundedRectangle(cornerRadius: 1)
                    .fill(Color.white.opacity(0.85))
                    .frame(width: 2, height: 18)
            )
    }
}

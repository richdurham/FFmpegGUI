import AppKit
import Foundation

/// Draws a live native progress bar across the app's Dock icon while FFmpeg jobs are running.
@MainActor
final class DockProgressRenderer {
    private var lastShownProgress: Double?
    private var isShowingOverlay = false

    func update(isActive: Bool, progress: Double, enabled: Bool) {
        guard enabled && isActive else {
            if isShowingOverlay {
                NSApp.dockTile.contentView = nil
                NSApp.dockTile.display()
                isShowingOverlay = false
                lastShownProgress = nil
            }
            return
        }

        let clamped = min(max(progress, 0.0), 1.0)
        if let last = lastShownProgress, abs(last - clamped) < 0.005, isShowingOverlay {
            return
        }
        lastShownProgress = clamped
        isShowingOverlay = true

        let tileSize = NSApp.dockTile.size
        let view = DockProgressTileView(
            frame: NSRect(origin: .zero, size: tileSize),
            icon: NSApp.applicationIconImage,
            progress: clamped
        )
        NSApp.dockTile.contentView = view
        NSApp.dockTile.display()
    }
}

private final class DockProgressTileView: NSView {
    private let icon: NSImage?
    private let progress: Double

    init(frame: NSRect, icon: NSImage?, progress: Double) {
        self.icon = icon
        self.progress = progress
        super.init(frame: frame)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        icon?.draw(in: bounds)

        let barWidth = bounds.width * 0.78
        let barHeight = max(8.0, bounds.height * 0.09)
        let barRect = NSRect(
            x: (bounds.width - barWidth) / 2.0,
            y: bounds.height * 0.09,
            width: barWidth,
            height: barHeight
        )
        let radius = barHeight / 2.0

        let bgPath = NSBezierPath(roundedRect: barRect, xRadius: radius, yRadius: radius)
        NSColor(calibratedWhite: 0.08, alpha: 0.85).setFill()
        bgPath.fill()

        NSColor(calibratedWhite: 1.0, alpha: 0.35).setStroke()
        bgPath.lineWidth = 1.0
        bgPath.stroke()

        let insetRect = barRect.insetBy(dx: 1.5, dy: 1.5)
        let fillWidth = max(insetRect.height, insetRect.width * CGFloat(progress))
        let fillRect = NSRect(x: insetRect.minX, y: insetRect.minY, width: min(insetRect.width, fillWidth), height: insetRect.height)
        let fillPath = NSBezierPath(roundedRect: fillRect, xRadius: insetRect.height / 2.0, yRadius: insetRect.height / 2.0)
        NSColor.controlAccentColor.setFill()
        fillPath.fill()
    }
}

/// Prevents macOS idle system sleep while FFmpeg encodes are running.
@MainActor
final class SleepPreventionManager {
    private var activityToken: NSObjectProtocol?

    func update(shouldPreventSleep: Bool) {
        if shouldPreventSleep {
            if activityToken == nil {
                activityToken = ProcessInfo.processInfo.beginActivity(
                    options: [.idleSystemSleepDisabled, .suddenTerminationDisabled],
                    reason: "FFmpeg encoding in progress"
                )
            }
        } else if let token = activityToken {
            ProcessInfo.processInfo.endActivity(token)
            activityToken = nil
        }
    }
}

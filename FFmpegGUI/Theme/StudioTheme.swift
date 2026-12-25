import AppKit
import SwiftUI

/// Centralized "Calm Tactile Studio" design tokens for Light & Dark Mode parity.
enum StudioTheme {
    enum Spacing {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 20
        static let xxl: CGFloat = 24
    }

    enum Radius {
        static let chip: CGFloat = 6
        static let control: CGFloat = 8
        static let card: CGFloat = 12
        static let hero: CGFloat = 16
    }

    /// Elevated card surface sitting above `windowBackgroundColor`.
    static let cardBackground = Color(nsColor: NSColor(name: "StudioCardBackground") { appearance in
        if appearance.isDark {
            return NSColor(srgbRed: 0.165, green: 0.172, blue: 0.196, alpha: 1.0)
        }
        return NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
    })

    /// Inset subtle surface for metadata chips, inactive pills, and nested wells.
    static let subtleSurface = Color(nsColor: NSColor(name: "StudioSubtleSurface") { appearance in
        if appearance.isDark {
            return NSColor(srgbRed: 0.118, green: 0.125, blue: 0.145, alpha: 1.0)
        }
        return NSColor(srgbRed: 0.953, green: 0.961, blue: 0.976, alpha: 1.0)
    })

    /// High-contrast monospace code/log well for both Light & Dark Mode.
    static let codeSurface = Color(nsColor: NSColor(name: "StudioCodeSurface") { appearance in
        if appearance.isDark {
            return NSColor(srgbRed: 0.078, green: 0.086, blue: 0.106, alpha: 1.0)
        }
        return NSColor(srgbRed: 0.945, green: 0.953, blue: 0.969, alpha: 1.0)
    })

    /// Crisp 1px adaptive border for cards, pills, and inset controls.
    static let hairlineBorder = Color(nsColor: NSColor(name: "StudioHairlineBorder") { appearance in
        if appearance.isDark {
            return NSColor(white: 1.0, alpha: 0.11)
        }
        return NSColor(white: 0.0, alpha: 0.09)
    })

    /// Subtle hover wash for interactive rows, tabs, and disclosure headers.
    static let hoverSurface = Color(nsColor: NSColor(name: "StudioHoverSurface") { appearance in
        if appearance.isDark {
            return NSColor(white: 1.0, alpha: 0.07)
        }
        return NSColor(white: 0.0, alpha: 0.045)
    })

    /// Warm warning banner surface that preserves strong text legibility.
    static let warningSurface = Color(nsColor: NSColor(name: "StudioWarningSurface") { appearance in
        if appearance.isDark {
            return NSColor(srgbRed: 0.96, green: 0.62, blue: 0.08, alpha: 0.14)
        }
        return NSColor(srgbRed: 0.98, green: 0.65, blue: 0.10, alpha: 0.11)
    })

    /// Calm info banner surface tied gently to the cobalt accent.
    static let infoSurface = Color(nsColor: NSColor(name: "StudioInfoSurface") { appearance in
        if appearance.isDark {
            return NSColor(srgbRed: 0.376, green: 0.616, blue: 1.0, alpha: 0.14)
        }
        return NSColor(srgbRed: 0.141, green: 0.388, blue: 0.922, alpha: 0.08)
    })

    static func quickAnimation(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeInOut(duration: 0.16)
    }

    static func smoothAnimation(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.86)
    }
}

private extension NSAppearance {
    var isDark: Bool {
        bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }
}

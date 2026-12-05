import SwiftUI
import AppKit

/// Shared macOS brand & semantic surface tokens matching the Chiffres app icon and iOS companion:
/// warm obsidian graphite (Dark), archival Swiss paper (Light), crisp hairlines, and Swiss Vermilion accent.
enum ChiffresTheme {
    /// Primary brand tint — Swiss Vermilion (matching the icon's single `=` key).
    static let vermilion = Color(
        light: NSColor(srgbRed: 0.898, green: 0.263, blue: 0.157, alpha: 1), // #E54328
        dark: NSColor(srgbRed: 0.949, green: 0.341, blue: 0.239, alpha: 1)   // #F2573D
    )

    static let canvas = Color(
        light: NSColor(srgbRed: 0.961, green: 0.957, blue: 0.941, alpha: 1), // #F5F4F0
        dark: NSColor(srgbRed: 0.086, green: 0.090, blue: 0.102, alpha: 1)   // #16171A
    )

    static let surface = Color(
        light: NSColor(srgbRed: 1.000, green: 1.000, blue: 1.000, alpha: 1), // #FFFFFF
        dark: NSColor(srgbRed: 0.125, green: 0.133, blue: 0.153, alpha: 1)   // #202227
    )

    static let surfaceSubtle = Color(
        light: NSColor(srgbRed: 0.922, green: 0.914, blue: 0.890, alpha: 1), // #EBE9E3
        dark: NSColor(srgbRed: 0.165, green: 0.176, blue: 0.204, alpha: 1)   // #2A2D34
    )

    static let hairline = Color(
        light: NSColor(srgbRed: 0.875, green: 0.863, blue: 0.831, alpha: 1), // #DFDCD4
        dark: NSColor(srgbRed: 0.212, green: 0.227, blue: 0.263, alpha: 1)   // #363A43
    )

    static let positive = Color(
        light: NSColor(srgbRed: 0.086, green: 0.541, blue: 0.322, alpha: 1), // #168A52
        dark: NSColor(srgbRed: 0.204, green: 0.780, blue: 0.482, alpha: 1)   // #34C77B
    )

    static let warning = Color(
        light: NSColor(srgbRed: 0.776, green: 0.478, blue: 0.000, alpha: 1), // #C67A00
        dark: NSColor(srgbRed: 0.961, green: 0.651, blue: 0.137, alpha: 1)   // #F5A623
    )

    static let critical = Color(
        light: NSColor(srgbRed: 0.788, green: 0.165, blue: 0.165, alpha: 1), // #C92A2A
        dark: NSColor(srgbRed: 1.000, green: 0.357, blue: 0.357, alpha: 1)   // #FF5B5B
    )

    static let info = Color(
        light: NSColor(srgbRed: 0.231, green: 0.357, blue: 0.541, alpha: 1), // #3B5B8A
        dark: NSColor(srgbRed: 0.486, green: 0.651, blue: 0.910, alpha: 1)   // #7CA6E8
    )
}

extension Color {
    init(light: NSColor, dark: NSColor) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return isDark ? dark : light
        })
    }
}

struct MacSurfaceModifier: ViewModifier {
    var cornerRadius: CGFloat = 12

    func body(content: Content) -> some View {
        content
            .background(ChiffresTheme.surface, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(ChiffresTheme.hairline, lineWidth: 1)
            )
    }
}

extension View {
    func chiffresCard(cornerRadius: CGFloat = 12) -> some View {
        modifier(MacSurfaceModifier(cornerRadius: cornerRadius))
    }
}

import SwiftUI
import UIKit

/// Chiffres adaptive monochrome visual system — SBB Timetable & Clock discipline:
/// cool-alabaster (Light), deep obsidian graphite (Dark), crisp hairlines,
/// and Swiss Vermilion strictly reserved as a fine precision touch.
enum ChiffresTheme {
    // MARK: - Brand Accent (from the icon's single '=' key)

    /// Primary interactive accent — Swiss Vermilion, tuned for contrast in both Light and Dark Mode.
    static let vermilion = Color(
        light: UIColor(red: 0.839, green: 0.231, blue: 0.133, alpha: 1), // #D63B22
        dark: UIColor(red: 0.949, green: 0.341, blue: 0.239, alpha: 1)   // #F2573D
    )

    // MARK: - Adaptive Monochrome Surfaces

    /// Main screen background: cool alabaster in Light Mode, deep obsidian in Dark Mode.
    static let canvas = Color(
        light: UIColor(red: 0.965, green: 0.965, blue: 0.973, alpha: 1), // #F6F6F8
        dark: UIColor(red: 0.055, green: 0.055, blue: 0.063, alpha: 1)   // #0E0E10
    )

    /// Primary elevated card / row surface.
    static let surface = Color(
        light: UIColor(red: 1.000, green: 1.000, blue: 1.000, alpha: 1), // #FFFFFF
        dark: UIColor(red: 0.098, green: 0.098, blue: 0.114, alpha: 1)   // #19191D
    )

    /// Secondary quiet surface for pills, secondary buttons, and nested strips.
    static let surfaceSubtle = Color(
        light: UIColor(red: 0.925, green: 0.925, blue: 0.941, alpha: 1), // #ECECF0
        dark: UIColor(red: 0.137, green: 0.137, blue: 0.161, alpha: 1)   // #232329
    )

    /// Precision Swiss hairline border.
    static let hairline = Color(
        light: UIColor(red: 0.886, green: 0.886, blue: 0.906, alpha: 1), // #E2E2E7
        dark: UIColor(red: 0.165, green: 0.165, blue: 0.196, alpha: 1)   // #2A2A32
    )

    // MARK: - Monochrome Ink Hierarchy

    static let inkPrimary = Color(
        light: UIColor(red: 0.067, green: 0.067, blue: 0.078, alpha: 1), // #111114
        dark: UIColor(red: 0.957, green: 0.957, blue: 0.965, alpha: 1)   // #F4F4F6
    )

    static let inkSecondary = Color(
        light: UIColor(red: 0.373, green: 0.376, blue: 0.420, alpha: 1), // #5F606B
        dark: UIColor(red: 0.604, green: 0.608, blue: 0.651, alpha: 1)   // #9A9BA6
    )

    static let inkTertiary = Color(
        light: UIColor(red: 0.424, green: 0.427, blue: 0.475, alpha: 1), // #6C6D79
        dark: UIColor(red: 0.525, green: 0.529, blue: 0.580, alpha: 1)   // #868794
    )

    // MARK: - Restrained Semantic Financial States

    static let positive = Color(
        light: UIColor(red: 0.086, green: 0.541, blue: 0.322, alpha: 1), // #168A52
        dark: UIColor(red: 0.204, green: 0.780, blue: 0.482, alpha: 1)   // #34C77B
    )

    static let warning = Color(
        light: UIColor(red: 0.604, green: 0.357, blue: 0.000, alpha: 1), // #9A5B00
        dark: UIColor(red: 0.898, green: 0.627, blue: 0.141, alpha: 1)   // #E5A024
    )

    static let critical = vermilion

    static let info = Color(
        light: UIColor(red: 0.322, green: 0.325, blue: 0.369, alpha: 1), // #52535E
        dark: UIColor(red: 0.631, green: 0.635, blue: 0.682, alpha: 1)   // #A1A2AE
    )
}

extension Color {
    init(light: UIColor, dark: UIColor) {
        self.init(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }
}

/// Vector brand mark matching the Chiffres app icon (graphite casing, warm ivory bezel & keys, single vermilion `=` key).
struct ChiffresBrandMark: View {
    var size: CGFloat = 64

    var body: some View {
        let corner = size * 0.235
        let insetW = size * 0.48
        let insetH = size * 0.62
        let strokeW = max(2, size * 0.068)
        let dot = max(2.2, size * 0.068)
        let gap = size * 0.042

        ZStack {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.20, green: 0.21, blue: 0.24),
                            Color(red: 0.10, green: 0.11, blue: 0.13)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.10), lineWidth: max(0.5, size * 0.012))
                )

            RoundedRectangle(cornerRadius: size * 0.115, style: .continuous)
                .strokeBorder(Color(red: 0.96, green: 0.96, blue: 0.94), lineWidth: strokeW)
                .frame(width: insetW, height: insetH)

            VStack(spacing: gap * 1.45) {
                Capsule()
                    .fill(Color(red: 0.96, green: 0.96, blue: 0.94))
                    .frame(width: insetW * 0.58, height: dot * 0.95)

                HStack(alignment: .top, spacing: gap) {
                    VStack(spacing: gap) {
                        Circle().fill(Color(red: 0.96, green: 0.96, blue: 0.94)).frame(width: dot, height: dot)
                        Circle().fill(Color(red: 0.96, green: 0.96, blue: 0.94)).frame(width: dot, height: dot)
                        Circle().fill(Color(red: 0.96, green: 0.96, blue: 0.94)).frame(width: dot, height: dot)
                    }
                    VStack(spacing: gap) {
                        Circle().fill(Color(red: 0.96, green: 0.96, blue: 0.94)).frame(width: dot, height: dot)
                        Circle().fill(Color(red: 0.96, green: 0.96, blue: 0.94)).frame(width: dot, height: dot)
                        Circle().fill(Color(red: 0.96, green: 0.96, blue: 0.94)).frame(width: dot, height: dot)
                    }
                    VStack(spacing: gap) {
                        Circle().fill(Color(red: 0.96, green: 0.96, blue: 0.94)).frame(width: dot, height: dot)
                        Capsule()
                            .fill(ChiffresTheme.vermilion)
                            .frame(width: dot, height: dot * 2 + gap)
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Consistent Swiss hairline card container used across the Dashboard and summary blocks.
struct ChiffresSurfaceModifier: ViewModifier {
    var cornerRadius: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .background(ChiffresTheme.surface, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(ChiffresTheme.hairline, lineWidth: 0.5)
            )
    }
}

extension View {
    func chiffresSurface(cornerRadius: CGFloat = 16) -> some View {
        modifier(ChiffresSurfaceModifier(cornerRadius: cornerRadius))
    }
}

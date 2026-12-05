import SwiftUI
import UIKit

/// Chiffres adaptive visual system anchored on the app icon:
/// warm obsidian graphite (Dark), archival Swiss paper (Light), and a single Swiss Vermilion accent.
enum ChiffresTheme {
    // MARK: - Brand Accent (from the icon's single '=' key)

    /// Primary interactive tint — Swiss Vermilion, tuned for contrast in both Light and Dark Mode.
    static let vermilion = Color(
        light: UIColor(red: 0.898, green: 0.263, blue: 0.157, alpha: 1), // #E54328
        dark: UIColor(red: 0.949, green: 0.341, blue: 0.239, alpha: 1)   // #F2573D
    )

    // MARK: - Adaptive Surfaces

    /// Main screen background: warm archival paper in Light Mode, deep Braun graphite in Dark Mode.
    static let canvas = Color(
        light: UIColor(red: 0.961, green: 0.957, blue: 0.941, alpha: 1), // #F5F4F0
        dark: UIColor(red: 0.067, green: 0.071, blue: 0.078, alpha: 1)   // #111214
    )

    /// Primary elevated card / row surface.
    static let surface = Color(
        light: UIColor(red: 1.000, green: 1.000, blue: 1.000, alpha: 1), // #FFFFFF
        dark: UIColor(red: 0.106, green: 0.114, blue: 0.129, alpha: 1)   // #1B1D21
    )

    /// Secondary quiet surface for pills, secondary buttons, and nested strips.
    static let surfaceSubtle = Color(
        light: UIColor(red: 0.922, green: 0.914, blue: 0.890, alpha: 1), // #EBE9E3
        dark: UIColor(red: 0.145, green: 0.157, blue: 0.180, alpha: 1)   // #25282E
    )

    /// Precision Swiss hairline border.
    static let hairline = Color(
        light: UIColor(red: 0.886, green: 0.875, blue: 0.843, alpha: 1), // #E2DFD7
        dark: UIColor(red: 0.176, green: 0.188, blue: 0.220, alpha: 1)   // #2D3038
    )

    // MARK: - Semantic Financial States

    static let positive = Color(
        light: UIColor(red: 0.086, green: 0.541, blue: 0.322, alpha: 1), // #168A52
        dark: UIColor(red: 0.204, green: 0.780, blue: 0.482, alpha: 1)   // #34C77B
    )

    static let warning = Color(
        light: UIColor(red: 0.776, green: 0.478, blue: 0.000, alpha: 1), // #C67A00
        dark: UIColor(red: 0.961, green: 0.651, blue: 0.137, alpha: 1)   // #F5A623
    )

    static let critical = Color(
        light: UIColor(red: 0.788, green: 0.165, blue: 0.165, alpha: 1), // #C92A2A
        dark: UIColor(red: 1.000, green: 0.357, blue: 0.357, alpha: 1)   // #FF5B5B
    )

    static let info = Color(
        light: UIColor(red: 0.231, green: 0.357, blue: 0.541, alpha: 1), // #3B5B8A
        dark: UIColor(red: 0.486, green: 0.651, blue: 0.910, alpha: 1)   // #7CA6E8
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

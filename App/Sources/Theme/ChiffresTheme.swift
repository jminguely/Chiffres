import SwiftUI
import AppKit

/// Shared macOS brand & semantic surface tokens — SBB Timetable & Clock monochrome discipline:
/// adaptive cool-alabaster (Light) and obsidian graphite (Dark), crisp 0.5–1pt hairlines,
/// monochrome controls, and Swiss Vermilion strictly reserved as a fine precision touch.
enum ChiffresTheme {
    // MARK: - Brand Accent (Fine Touch Only)

    /// Primary brand accent — Swiss Vermilion (icon `=` key, active rail dot, overdue alerts).
    static let vermilion = Color(
        light: NSColor(srgbRed: 0.839, green: 0.231, blue: 0.133, alpha: 1), // #D63B22 (4.66:1 w/ white)
        dark: NSColor(srgbRed: 0.949, green: 0.341, blue: 0.239, alpha: 1)   // #F2573D (5.5:1 on dark)
    )

    /// High-contrast Swiss Vermilion fill for white-text primary CTAs (≥4.6:1 in both Light & Dark).
    static let vermilionFill = Color(
        light: NSColor(srgbRed: 0.839, green: 0.231, blue: 0.133, alpha: 1), // #D63B22
        dark: NSColor(srgbRed: 0.839, green: 0.231, blue: 0.133, alpha: 1)   // #D63B22
    )

    static let vermilionHover = Color(
        light: NSColor(srgbRed: 0.749, green: 0.196, blue: 0.106, alpha: 1), // #BF321B
        dark: NSColor(srgbRed: 0.788, green: 0.204, blue: 0.110, alpha: 1)   // #C9341C
    )

    // MARK: - Adaptive Monochrome Surfaces

    /// Branded navigation rail background — subtly distinct from canvas.
    static let rail = Color(
        light: NSColor(srgbRed: 0.937, green: 0.937, blue: 0.949, alpha: 1), // #EFEFF2
        dark: NSColor(srgbRed: 0.078, green: 0.078, blue: 0.090, alpha: 1)   // #141417
    )

    /// Main workspace canvas behind elevated cards.
    static let canvas = Color(
        light: NSColor(srgbRed: 0.965, green: 0.965, blue: 0.973, alpha: 1), // #F6F6F8
        dark: NSColor(srgbRed: 0.055, green: 0.055, blue: 0.063, alpha: 1)   // #0E0E10
    )

    /// Elevated card, editor section, and list container surface.
    static let surface = Color(
        light: NSColor(srgbRed: 1.000, green: 1.000, blue: 1.000, alpha: 1), // #FFFFFF
        dark: NSColor(srgbRed: 0.098, green: 0.098, blue: 0.114, alpha: 1)   // #19191D
    )

    /// Quiet nested surface for pills, recessed inputs, and subtle hover fills.
    static let surfaceSubtle = Color(
        light: NSColor(srgbRed: 0.925, green: 0.925, blue: 0.941, alpha: 1), // #ECECF0
        dark: NSColor(srgbRed: 0.137, green: 0.137, blue: 0.161, alpha: 1)   // #232329
    )

    /// Monochrome selection fill for list rows and active rail items (no system blue).
    static let selection = Color(
        light: NSColor(srgbRed: 1.000, green: 1.000, blue: 1.000, alpha: 1), // #FFFFFF (elevated on rail/list)
        dark: NSColor(srgbRed: 0.157, green: 0.157, blue: 0.188, alpha: 1)   // #282830
    )

    /// Monochrome selection fill inside white/dark list panes.
    static let listSelection = Color(
        light: NSColor(srgbRed: 0.918, green: 0.918, blue: 0.933, alpha: 1), // #EAEAEF
        dark: NSColor(srgbRed: 0.157, green: 0.157, blue: 0.188, alpha: 1)   // #282830
    )

    /// Neutral monochrome control tint so Dark Mode Pickers/Switches keep crisp white text
    /// instead of flipping to dark-on-dark when tinted with bright `inkPrimary`.
    static let controlTint = Color(
        light: NSColor(srgbRed: 0.173, green: 0.176, blue: 0.200, alpha: 1), // #2C2D33
        dark: NSColor(srgbRed: 0.369, green: 0.376, blue: 0.424, alpha: 1)   // #5E606C
    )

    /// Crisp Swiss hairline border and divider.
    static let hairline = Color(
        light: NSColor(srgbRed: 0.886, green: 0.886, blue: 0.906, alpha: 1), // #E2E2E7
        dark: NSColor(srgbRed: 0.165, green: 0.165, blue: 0.196, alpha: 1)   // #2A2A32
    )

    // MARK: - Monochrome Ink Hierarchy

    static let inkPrimary = Color(
        light: NSColor(srgbRed: 0.067, green: 0.067, blue: 0.078, alpha: 1), // #111114
        dark: NSColor(srgbRed: 0.957, green: 0.957, blue: 0.965, alpha: 1)   // #F4F4F6
    )

    static let inkSecondary = Color(
        light: NSColor(srgbRed: 0.373, green: 0.376, blue: 0.420, alpha: 1), // #5F606B
        dark: NSColor(srgbRed: 0.604, green: 0.608, blue: 0.651, alpha: 1)   // #9A9BA6
    )

    static let inkTertiary = Color(
        light: NSColor(srgbRed: 0.424, green: 0.427, blue: 0.475, alpha: 1), // #6C6D79 (≥4.6:1 on white/rail)
        dark: NSColor(srgbRed: 0.525, green: 0.529, blue: 0.580, alpha: 1)   // #868794 (≥4.9:1 on dark)
    )

    // MARK: - Restrained Semantic Micro-Indicators

    static let positive = Color(
        light: NSColor(srgbRed: 0.086, green: 0.541, blue: 0.322, alpha: 1), // #168A52
        dark: NSColor(srgbRed: 0.204, green: 0.780, blue: 0.482, alpha: 1)   // #34C77B
    )

    static let warning = Color(
        light: NSColor(srgbRed: 0.604, green: 0.357, blue: 0.000, alpha: 1), // #9A5B00 (≥5.0:1 on light)
        dark: NSColor(srgbRed: 0.898, green: 0.627, blue: 0.141, alpha: 1)   // #E5A024
    )

    /// Unified with Swiss Vermilion so critical/overdue alerts never clash with the brand red.
    static let critical = vermilion

    /// Monochrome slate for neutral-active states (Sent, Issued, Unbilled) — zero system blue.
    static let info = Color(
        light: NSColor(srgbRed: 0.322, green: 0.325, blue: 0.369, alpha: 1), // #52535E
        dark: NSColor(srgbRed: 0.631, green: 0.635, blue: 0.682, alpha: 1)   // #A1A2AE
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

// MARK: - Surface & Card Modifiers

struct MacSurfaceModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var cornerRadius: CGFloat = 12

    func body(content: Content) -> some View {
        content
            .background(ChiffresTheme.surface, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(ChiffresTheme.hairline, lineWidth: 1)
            )
            .shadow(
                color: colorScheme == .light ? Color.black.opacity(0.035) : Color.clear,
                radius: 8,
                x: 0,
                y: 2
            )
    }
}

extension View {
    func chiffresCard(cornerRadius: CGFloat = 12) -> some View {
        modifier(MacSurfaceModifier(cornerRadius: cornerRadius))
    }
}

// MARK: - Custom Monochrome GroupBox Style

struct ChiffresGroupBoxStyle: GroupBoxStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            configuration.label
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ChiffresTheme.inkSecondary)

            configuration.content
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .chiffresCard(cornerRadius: 12)
        }
    }
}

extension GroupBoxStyle where Self == ChiffresGroupBoxStyle {
    static var chiffres: ChiffresGroupBoxStyle { ChiffresGroupBoxStyle() }
}

// MARK: - Custom Branded Button Styles

/// Primary CTA — Swiss Vermilion fine touch. Use strictly once per workspace pane.
struct ChiffresPrimaryButtonStyle: ButtonStyle {
    var compact: Bool = false
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(compact ? .caption.weight(.semibold) : .callout.weight(.semibold))
            .foregroundStyle(Color.white.opacity(isEnabled ? 1.0 : 0.65))
            .padding(.horizontal, compact ? 10 : 13)
            .padding(.vertical, compact ? 5 : 6.5)
            .background(
                (configuration.isPressed || isHovered ? ChiffresTheme.vermilionHover : ChiffresTheme.vermilionFill)
                    .opacity(isEnabled ? 1.0 : 0.45),
                in: RoundedRectangle(cornerRadius: compact ? 7 : 8, style: .continuous)
            )
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.12), value: isHovered)
            .onHover { isHovered = $0 }
    }
}

/// Secondary monochrome button — crisp surface, hairline border, neutral ink. Zero red or blue tint leakage.
struct ChiffresSecondaryButtonStyle: ButtonStyle {
    var compact: Bool = false
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(compact ? .caption.weight(.medium) : .callout.weight(.medium))
            .foregroundStyle(ChiffresTheme.inkPrimary.opacity(isEnabled ? 1.0 : 0.4))
            .padding(.horizontal, compact ? 10 : 12)
            .padding(.vertical, compact ? 5 : 6.5)
            .background(
                (configuration.isPressed || isHovered ? ChiffresTheme.surfaceSubtle : ChiffresTheme.surface),
                in: RoundedRectangle(cornerRadius: compact ? 7 : 8, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: compact ? 7 : 8, style: .continuous)
                    .strokeBorder(ChiffresTheme.hairline, lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed ? 0.985 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.12), value: isHovered)
            .onHover { isHovered = $0 }
    }
}

/// Quiet monochrome ghost button for icon actions and subtle toolbar controls.
struct ChiffresGhostButtonStyle: ButtonStyle {
    var isActive: Bool = false
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.medium))
            .foregroundStyle(isActive ? ChiffresTheme.inkPrimary : ChiffresTheme.inkSecondary)
            .opacity(isEnabled ? 1.0 : 0.4)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                (isActive || isHovered || configuration.isPressed ? ChiffresTheme.surfaceSubtle : Color.clear),
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(isActive ? ChiffresTheme.hairline : Color.clear, lineWidth: 1)
            )
            .animation(.easeOut(duration: 0.12), value: isHovered)
            .onHover { isHovered = $0 }
    }
}

/// Monochrome text link — replaces macOS system-blue `.buttonStyle(.link)`.
struct ChiffresLinkButtonStyle: ButtonStyle {
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isHovered ? ChiffresTheme.vermilion : ChiffresTheme.inkPrimary)
            .underline(isHovered, color: ChiffresTheme.vermilion.opacity(0.6))
            .animation(.easeOut(duration: 0.12), value: isHovered)
            .onHover { isHovered = $0 }
    }
}

extension ButtonStyle where Self == ChiffresPrimaryButtonStyle {
    static var chiffresPrimary: ChiffresPrimaryButtonStyle { ChiffresPrimaryButtonStyle() }
    static var chiffresPrimaryCompact: ChiffresPrimaryButtonStyle { ChiffresPrimaryButtonStyle(compact: true) }
}

extension ButtonStyle where Self == ChiffresSecondaryButtonStyle {
    static var chiffresSecondary: ChiffresSecondaryButtonStyle { ChiffresSecondaryButtonStyle() }
    static var chiffresSecondaryCompact: ChiffresSecondaryButtonStyle { ChiffresSecondaryButtonStyle(compact: true) }
}

extension ButtonStyle where Self == ChiffresGhostButtonStyle {
    static var chiffresGhost: ChiffresGhostButtonStyle { ChiffresGhostButtonStyle() }
    static func chiffresGhost(active: Bool) -> ChiffresGhostButtonStyle { ChiffresGhostButtonStyle(isActive: active) }
}

extension ButtonStyle where Self == ChiffresLinkButtonStyle {
    static var chiffresLink: ChiffresLinkButtonStyle { ChiffresLinkButtonStyle() }
}

// MARK: - Brand Mark (Vector SwiftUI matching App Icon)

struct ChiffresBrandMark: View {
    var size: CGFloat = 24

    var body: some View {
        let corner = size * 0.235
        let insetW = size * 0.48
        let insetH = size * 0.62
        let strokeW = max(1.2, size * 0.068)
        let dot = max(1.6, size * 0.068)
        let gap = size * 0.045

        ZStack {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.20, green: 0.20, blue: 0.23),
                            Color(red: 0.10, green: 0.10, blue: 0.12)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.12), lineWidth: max(0.5, size * 0.015))
                )

            RoundedRectangle(cornerRadius: size * 0.115, style: .continuous)
                .strokeBorder(Color(red: 0.96, green: 0.96, blue: 0.95), lineWidth: strokeW)
                .frame(width: insetW, height: insetH)

            VStack(spacing: gap * 1.45) {
                Capsule()
                    .fill(Color(red: 0.96, green: 0.96, blue: 0.95))
                    .frame(width: insetW * 0.58, height: dot * 0.95)

                HStack(alignment: .top, spacing: gap) {
                    VStack(spacing: gap) {
                        Circle().fill(Color(red: 0.96, green: 0.96, blue: 0.95)).frame(width: dot, height: dot)
                        Circle().fill(Color(red: 0.96, green: 0.96, blue: 0.95)).frame(width: dot, height: dot)
                        Circle().fill(Color(red: 0.96, green: 0.96, blue: 0.95)).frame(width: dot, height: dot)
                    }
                    VStack(spacing: gap) {
                        Circle().fill(Color(red: 0.96, green: 0.96, blue: 0.95)).frame(width: dot, height: dot)
                        Circle().fill(Color(red: 0.96, green: 0.96, blue: 0.95)).frame(width: dot, height: dot)
                        Circle().fill(Color(red: 0.96, green: 0.96, blue: 0.95)).frame(width: dot, height: dot)
                    }
                    VStack(spacing: gap) {
                        Circle().fill(Color(red: 0.96, green: 0.96, blue: 0.95)).frame(width: dot, height: dot)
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

// MARK: - Shared Monochrome Controls & Studio Layout

/// Full-width, left-aligned dropdown replacing floating/centered macOS `Picker` controls.
struct ChiffresMenuPicker<SelectionValue: Hashable>: View {
    @Binding var selection: SelectionValue
    let options: [(SelectionValue, String)]
    var placeholder: String = "—"
    var compact: Bool = false
    var maxLabelLines: Int = 1

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    private var selectedTitle: String {
        options.first(where: { $0.0 == selection })?.1 ?? placeholder
    }

    var body: some View {
        Menu {
            ForEach(Array(options.enumerated()), id: \.offset) { _, opt in
                Button {
                    selection = opt.0
                } label: {
                    if opt.0 == selection {
                        Label(opt.1, systemImage: "checkmark")
                    } else {
                        Text(opt.1)
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text(selectedTitle)
                    .font(compact ? .caption : .callout)
                    .foregroundStyle(ChiffresTheme.inkPrimary)
                    .lineLimit(maxLabelLines)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(ChiffresTheme.inkTertiary)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, compact ? 4.5 : 5.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .background(
                (isHovered && isEnabled ? ChiffresTheme.surfaceSubtle.opacity(0.75) : ChiffresTheme.surface),
                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(ChiffresTheme.hairline, lineWidth: 1)
            )
            .opacity(isEnabled ? 1.0 : 0.48)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .onHover { isHovered = $0 }
    }
}

/// Flat hairline-separated section for Right Inspector sidebars (no nested cards).
struct InspectorSection<Content: View>: View {
    let title: String
    var showTopDivider: Bool = true
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if showTopDivider {
                Rectangle()
                    .fill(ChiffresTheme.hairline)
                    .frame(height: 1)
            }
            VStack(alignment: .leading, spacing: 10) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(ChiffresTheme.inkSecondary)
                content()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Aligned 2-column row inside a flat InspectorSection (fixed label leading · full-width control trailing).
struct InspectorRow<Content: View>: View {
    let label: String
    var labelWidth: CGFloat = 76
    var alignment: VerticalAlignment = .center
    @ViewBuilder var content: () -> Content

    var body: some View {
        HStack(alignment: alignment, spacing: 8) {
            Text(label)
                .font(.caption)
                .foregroundStyle(ChiffresTheme.inkSecondary)
                .frame(width: labelWidth, alignment: .leading)
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Unified 44pt 3-zone header bar across Document, Recurring, Layout, and Voucher editors.
struct StudioTopBar<Leading: View, Center: View, Trailing: View>: View {
    @ViewBuilder var leading: () -> Leading
    @ViewBuilder var center: () -> Center
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 12) {
            leading()
                .frame(maxWidth: .infinity, alignment: .leading)
            center()
                .fixedSize()
            trailing()
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
        .background(ChiffresTheme.surface)
    }
}

/// Shared autosave status pill (`• Saved` / `• Saving…`).
struct AutosaveStatusPill: View {
    let isSaving: Bool

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(isSaving ? ChiffresTheme.warning : ChiffresTheme.positive)
                .frame(width: 5.5, height: 5.5)
            Text(isSaving ? "Saving…" : "Saved")
                .font(.caption.weight(.medium))
                .foregroundStyle(ChiffresTheme.inkSecondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(ChiffresTheme.surfaceSubtle, in: Capsule())
        .fixedSize()
        .help("Changes are saved automatically (⌘S to save immediately)")
    }
}

/// Quiet 28×26pt `⋯` overflow menu button for studio toolbars.
struct CompactEllipsisMenu<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        Menu {
            content()
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(ChiffresTheme.inkSecondary)
                .frame(width: 28, height: 26)
                .contentShape(Rectangle())
                .background(ChiffresTheme.surface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(ChiffresTheme.hairline, lineWidth: 1))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

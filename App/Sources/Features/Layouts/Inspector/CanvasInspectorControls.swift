import SwiftUI
import AppKit
import ChiffresCore

/// Curated Swiss/editorial fonts pinned at top, followed by all installed macOS system fonts.
struct SystemFontPicker: View {
    let label: String
    @Binding var selection: String
    var allowInherit: Bool = false

    private static let pinnedFonts = [
        "Helvetica Neue",
        "Avenir Next",
        "SF Pro",
        "Georgia",
        "Baskerville",
        "Futura",
        "Palatino",
        "Menlo"
    ]

    private static let allSystemFonts: [String] = {
        let installed = Set(NSFontManager.shared.availableFontFamilies)
        let extras = installed.subtracting(pinnedFonts).sorted()
        return extras
    }()

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.caption)
                .foregroundStyle(ChiffresTheme.inkSecondary)
                .frame(width: 44, alignment: .leading)

            Picker(label, selection: $selection) {
                if allowInherit {
                    Text("Inherit Document Font").tag("")
                    Divider()
                }
                ForEach(Self.pinnedFonts, id: \.self) { font in
                    Text(font).tag(font)
                }
                Divider()
                ForEach(Self.allSystemFonts, id: \.self) { font in
                    Text(font).tag(font)
                }
            }
            .labelsHidden()
            .frame(maxWidth: .infinity)
        }
    }
}

/// Native macOS ColorPicker + Hex input + clickable document palette swatches.
struct SwatchColorPicker: View {
    let label: String
    @Binding var hex: String
    @Binding var swatches: [String]
    var onEdit: () -> Void = {}

    @State private var showSwatches = false

    private var colorBinding: Binding<Color> {
        Binding(
            get: { Color.fromHex(hex.isEmpty ? "#111111" : hex) },
            set: { newColor in
                onEdit()
                hex = newColor.toHexString()
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(label)
                    .font(.caption)
                    .foregroundStyle(ChiffresTheme.inkSecondary)
                    .frame(width: 50, alignment: .leading)
                    .lineLimit(1)

                ColorPicker("", selection: colorBinding, supportsOpacity: false)
                    .labelsHidden()
                    .fixedSize()

                TextField("#111111", text: $hex)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption.monospaced())
                    .frame(minWidth: 64, maxWidth: .infinity)

                Button {
                    withAnimation(.easeOut(duration: 0.14)) { showSwatches.toggle() }
                } label: {
                    Image(systemName: "swatchpalette")
                        .font(.caption)
                }
                .buttonStyle(.chiffresGhost(active: showSwatches))
                .fixedSize()
                .help("Document Palette Swatches")
            }

            if showSwatches {
                HStack(spacing: 5) {
                    ForEach(swatches, id: \.self) { swatch in
                        Button {
                            onEdit()
                            hex = swatch
                        } label: {
                            Circle()
                                .fill(Color.fromHex(swatch))
                                .frame(width: 16, height: 16)
                                .overlay(
                                    Circle().strokeBorder(
                                        swatch.uppercased() == hex.uppercased() ? ChiffresTheme.vermilion : ChiffresTheme.hairline,
                                        lineWidth: swatch.uppercased() == hex.uppercased() ? 2 : 1
                                    )
                                )
                        }
                        .buttonStyle(.plain)
                        .help(swatch)
                    }

                    if !hex.isEmpty && !swatches.contains(where: { $0.uppercased() == hex.uppercased() }) {
                        Button {
                            swatches.append(hex.uppercased())
                        } label: {
                            Image(systemName: "plus.circle")
                                .font(.caption)
                                .foregroundStyle(ChiffresTheme.inkSecondary)
                        }
                        .buttonStyle(.plain)
                        .help("Save \(hex) to document palette")
                    }
                }
                .padding(.leading, 56)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Compact precision millimeter input with `.monospacedDigit()` formatting.
struct MillimeterField: View {
    let label: String
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...400
    var step: Double = 0.5
    var onCommit: () -> Void = {}

    var body: some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(ChiffresTheme.inkTertiary)
                .frame(width: 14, alignment: .leading)

            TextField("", value: $value, format: .number.precision(.fractionLength(0...1)))
                .textFieldStyle(.roundedBorder)
                .font(.caption.monospacedDigit())
                .multilineTextAlignment(.trailing)
                .frame(minWidth: 34, maxWidth: .infinity)
                .onSubmit {
                    value = min(max(value, range.lowerBound), range.upperBound)
                    onCommit()
                }

            Stepper("", value: Binding(
                get: { value },
                set: {
                    onCommit()
                    value = min(max($0, range.lowerBound), range.upperBound)
                }
            ), in: range, step: step)
            .labelsHidden()
            .controlSize(.mini)
            .fixedSize()
        }
        .frame(maxWidth: .infinity)
    }
}

/// Friendly "+ Insert Variable" dropdown menu for custom text blocks.
struct DynamicVariableMenu: View {
    let isVoucher: Bool
    let onInsert: (String) -> Void

    private var items: [(label: String, token: String)] {
        if isVoucher {
            return [
                ("Voucher Code", "{voucher.code}"),
                ("Recipient Name", "{voucher.recipient}"),
                ("Buyer Name", "{voucher.buyer}"),
                ("Service Name", "{voucher.service}"),
                ("Voucher Amount", "{voucher.amount}"),
                ("Valid Until", "{voucher.validUntil}"),
                ("Business Name", "{profile.name}"),
                ("Business Email", "{profile.email}"),
                ("Business Phone", "{profile.phone}")
            ]
        } else {
            return [
                ("Document Number", "{document.number}"),
                ("Document Title", "{document.title}"),
                ("Issue Date", "{document.date}"),
                ("Due Date", "{document.dueDate}"),
                ("Client Name", "{client.name}"),
                ("Project Name", "{project.name}"),
                ("Grand Total", "{total}"),
                ("Current Page", "{page}"),
                ("Total Pages", "{pages}"),
                ("Business Name", "{profile.name}"),
                ("Business Email", "{profile.email}"),
                ("Business Phone", "{profile.phone}")
            ]
        }
    }

    var body: some View {
        Menu {
            ForEach(items, id: \.token) { item in
                Button("\(item.label)  \(item.token)") {
                    onInsert(item.token)
                }
            }
        } label: {
            Label("Insert Variable", systemImage: "curlybraces")
                .font(.caption)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }
}

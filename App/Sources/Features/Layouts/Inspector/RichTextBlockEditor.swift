import SwiftUI
import AppKit
import ChiffresCore

/// Native AppKit-backed inline Rich Text editor for `CanvasBlock` text zones.
/// Supports per-selection Bold, Italic, Underline, Size, Color, and categorized `{tag}` insertion
/// with subtle Swiss Vermilion badge highlighting on tags.
struct RichTextBlockEditor: View {
    @Binding var runs: [RichTextRun]
    let baseFontSizePt: Double
    let baseColorHex: String
    let isVoucher: Bool
    let onCommitEdit: () -> Void

    @State private var pendingAction: RichTextEditorAction? = nil
    @State private var selectionColor: Color = .primary

    enum RichTextEditorAction: Equatable {
        case toggleBold(UUID)
        case toggleItalic(UUID)
        case toggleUnderline(UUID)
        case setColor(String, UUID)
        case setSize(Double?, UUID)
        case insertTag(String, UUID)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Compact Swiss formatting toolbar
            HStack(spacing: 3) {
                fmtButton("bold", help: "Bold selection (⌘B)") {
                    pendingAction = .toggleBold(UUID())
                }
                fmtButton("italic", help: "Italic selection (⌘I)") {
                    pendingAction = .toggleItalic(UUID())
                }
                fmtButton("underline", help: "Underline selection (⌘U)") {
                    pendingAction = .toggleUnderline(UUID())
                }

                Divider().frame(height: 14).padding(.horizontal, 2)

                // Selection size override menu
                Menu {
                    Button("Default (\(String(format: "%.1f", baseFontSizePt)) pt)") {
                        pendingAction = .setSize(nil, UUID())
                    }
                    Divider()
                    ForEach([7.0, 8.0, 9.0, 9.5, 10.0, 11.0, 12.0, 14.0, 18.0, 22.0, 28.0, 34.0], id: \.self) { sz in
                        Button(String(format: "%.1f pt", sz)) {
                            pendingAction = .setSize(sz, UUID())
                        }
                    }
                } label: {
                    Text("Size")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(ChiffresTheme.inkSecondary)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Font size for selected text")

                ColorPicker("", selection: Binding(
                    get: { selectionColor },
                    set: { newCol in
                        selectionColor = newCol
                        pendingAction = .setColor(newCol.toHexString(), UUID())
                    }
                ), supportsOpacity: false)
                .labelsHidden()
                .fixedSize()
                .help("Color for selected text")

                Spacer(minLength: 4)

                // Categorized "+ Tag" menu
                Menu {
                    let allTags = isVoucher ? LayoutTagCatalog.voucherTags : LayoutTagCatalog.documentTags
                    let categories: [LayoutTagCategory] = isVoucher ? [.voucher, .sender] : [.client, .sender, .document]
                    ForEach(categories) { cat in
                        let catItems = allTags.filter { $0.category == cat }
                        if !catItems.isEmpty {
                            Menu(cat.rawValue) {
                                ForEach(catItems) { item in
                                    Button("\(item.label)   \(item.token)") {
                                        pendingAction = .insertTag(item.token, UUID())
                                    }
                                }
                            }
                        }
                    }
                } label: {
                    Label("Tag", systemImage: "curlybraces")
                        .font(.caption2.weight(.semibold))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Insert dynamic tag at cursor")
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(ChiffresTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 6, style: .continuous))

            // Native Rich TextView
            RichTextNSViewRepresentable(
                runs: $runs,
                baseFontSizePt: baseFontSizePt,
                baseColorHex: baseColorHex,
                pendingAction: $pendingAction,
                onCommitEdit: onCommitEdit
            )
            .frame(minHeight: 82, maxHeight: 130)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(ChiffresTheme.hairline, lineWidth: 1)
            )
        }
    }

    private func fmtButton(_ systemName: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 22, height: 20)
        }
        .buttonStyle(.chiffresGhost)
        .help(help)
    }
}

// MARK: - AppKit NSTextView Bridge

private struct RichTextNSViewRepresentable: NSViewRepresentable {
    @Binding var runs: [RichTextRun]
    let baseFontSizePt: Double
    let baseColorHex: String
    @Binding var pendingAction: RichTextBlockEditor.RichTextEditorAction?
    let onCommitEdit: () -> Void

    private static let customSizeKey = NSAttributedString.Key("chiffresCustomFontSizePt")
    private static let customColorKey = NSAttributedString.Key("chiffresCustomColorHex")
    private static let tagRegex = try! NSRegularExpression(pattern: "\\{[a-zA-Z0-9_.]+\\}")

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.borderType = .noBorder
        scroll.drawsBackground = true
        scroll.backgroundColor = NSColor.textBackgroundColor

        let tv = NSTextView()
        tv.isRichText = true
        tv.allowsUndo = true
        tv.isEditable = true
        tv.isSelectable = true
        tv.usesFontPanel = false
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.textContainerInset = NSSize(width: 6, height: 6)
        tv.backgroundColor = NSColor.textBackgroundColor
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        tv.delegate = context.coordinator
        context.coordinator.textView = tv

        scroll.documentView = tv
        context.coordinator.syncFromRuns(runs)
        return scroll
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        if !context.coordinator.isInternalUpdate && context.coordinator.lastSyncedRuns != runs {
            context.coordinator.syncFromRuns(runs)
        }

        if let action = pendingAction {
            DispatchQueue.main.async {
                context.coordinator.apply(action: action)
                self.pendingAction = nil
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: RichTextNSViewRepresentable
        weak var textView: NSTextView?
        var isInternalUpdate = false
        var lastSyncedRuns: [RichTextRun] = []

        init(parent: RichTextNSViewRepresentable) {
            self.parent = parent
        }

        func syncFromRuns(_ runs: [RichTextRun]) {
            guard let tv = textView else { return }
            isInternalUpdate = true
            defer { isInternalUpdate = false }

            let attr = buildAttributedString(from: runs)
            let prevRange = tv.selectedRange()
            tv.textStorage?.setAttributedString(attr)
            applyTagHighlighting(in: tv)
            let clampedLoc = min(prevRange.location, attr.length)
            tv.setSelectedRange(NSRange(location: clampedLoc, length: 0))
            lastSyncedRuns = runs
        }

        func textDidChange(_ notification: Notification) {
            guard !isInternalUpdate, let tv = textView else { return }
            applyTagHighlighting(in: tv)
            pushToRuns(from: tv)
        }

        func apply(action: RichTextBlockEditor.RichTextEditorAction) {
            guard let tv = textView, let storage = tv.textStorage else { return }
            let range = tv.selectedRange()

            switch action {
            case .insertTag(let token, _):
                parent.onCommitEdit()
                let insertAttrs = tv.typingAttributes
                let insertStr = NSAttributedString(string: token, attributes: insertAttrs)
                storage.replaceCharacters(in: range, with: insertStr)
                tv.setSelectedRange(NSRange(location: range.location + (token as NSString).length, length: 0))
                applyTagHighlighting(in: tv)
                pushToRuns(from: tv)

            case .toggleBold:
                guard range.length > 0 else { return }
                parent.onCommitEdit()
                let currentFont = (storage.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont) ?? NSFont.systemFont(ofSize: 12)
                let currentlyBold = NSFontManager.shared.traits(of: currentFont).contains(.boldFontMask)
                storage.enumerateAttribute(.font, in: range) { val, subRange, _ in
                    let f = (val as? NSFont) ?? NSFont.systemFont(ofSize: 12)
                    let next = currentlyBold
                        ? NSFontManager.shared.convert(f, toNotHaveTrait: .boldFontMask)
                        : NSFontManager.shared.convert(f, toHaveTrait: .boldFontMask)
                    storage.addAttribute(.font, value: next, range: subRange)
                }
                pushToRuns(from: tv)

            case .toggleItalic:
                guard range.length > 0 else { return }
                parent.onCommitEdit()
                let currentFont = (storage.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont) ?? NSFont.systemFont(ofSize: 12)
                let currentlyItalic = NSFontManager.shared.traits(of: currentFont).contains(.italicFontMask)
                storage.enumerateAttribute(.font, in: range) { val, subRange, _ in
                    let f = (val as? NSFont) ?? NSFont.systemFont(ofSize: 12)
                    let next = currentlyItalic
                        ? NSFontManager.shared.convert(f, toNotHaveTrait: .italicFontMask)
                        : NSFontManager.shared.convert(f, toHaveTrait: .italicFontMask)
                    storage.addAttribute(.font, value: next, range: subRange)
                }
                pushToRuns(from: tv)

            case .toggleUnderline:
                guard range.length > 0 else { return }
                parent.onCommitEdit()
                let current = (storage.attribute(.underlineStyle, at: range.location, effectiveRange: nil) as? Int) ?? 0
                let next = current == 0 ? NSUnderlineStyle.single.rawValue : 0
                storage.addAttribute(.underlineStyle, value: next, range: range)
                pushToRuns(from: tv)

            case .setColor(let hex, _):
                guard range.length > 0 else { return }
                parent.onCommitEdit()
                storage.addAttribute(.foregroundColor, value: nsColor(hex: hex), range: range)
                storage.addAttribute(RichTextNSViewRepresentable.customColorKey, value: hex, range: range)
                pushToRuns(from: tv)

            case .setSize(let sizePt, _):
                guard range.length > 0 else { return }
                parent.onCommitEdit()
                let displayPt = CGFloat(min(max(sizePt ?? parent.baseFontSizePt, 10), 20))
                storage.enumerateAttribute(.font, in: range) { val, subRange, _ in
                    let f = (val as? NSFont) ?? NSFont.systemFont(ofSize: 12)
                    let resized = NSFontManager.shared.convert(f, toSize: displayPt)
                    storage.addAttribute(.font, value: resized, range: subRange)
                }
                if let sizePt {
                    storage.addAttribute(RichTextNSViewRepresentable.customSizeKey, value: sizePt, range: range)
                } else {
                    storage.removeAttribute(RichTextNSViewRepresentable.customSizeKey, range: range)
                }
                pushToRuns(from: tv)
            }
        }

        private func pushToRuns(from tv: NSTextView) {
            guard let storage = tv.textStorage else { return }
            let extracted = extractRuns(from: storage)
            isInternalUpdate = true
            lastSyncedRuns = extracted
            parent.runs = extracted
            isInternalUpdate = false
        }

        private func buildAttributedString(from runs: [RichTextRun]) -> NSAttributedString {
            let result = NSMutableAttributedString()
            let defaultEditorSize: CGFloat = 12
            for run in runs {
                let displaySize = run.fontSizePt.map { CGFloat(min(max($0, 10), 20)) } ?? defaultEditorSize
                var font = NSFont.systemFont(ofSize: displaySize, weight: run.isBold ? .bold : .regular)
                if run.isItalic {
                    font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
                }
                var attrs: [NSAttributedString.Key: Any] = [
                    .font: font,
                    .foregroundColor: run.colorHex.map { nsColor(hex: $0) } ?? NSColor.labelColor
                ]
                if run.isUnderline {
                    attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
                }
                if let sz = run.fontSizePt {
                    attrs[RichTextNSViewRepresentable.customSizeKey] = sz
                }
                if let hex = run.colorHex {
                    attrs[RichTextNSViewRepresentable.customColorKey] = hex
                }
                result.append(NSAttributedString(string: run.text, attributes: attrs))
            }
            return result
        }

        private func applyTagHighlighting(in tv: NSTextView) {
            guard let storage = tv.textStorage else { return }
            let full = NSRange(location: 0, length: storage.length)
            storage.removeAttribute(.backgroundColor, range: full)
            let str = storage.string
            let tagTint = NSColor(srgbRed: 0.839, green: 0.231, blue: 0.133, alpha: 0.12)
            for match in RichTextNSViewRepresentable.tagRegex.matches(in: str, range: full) {
                storage.addAttribute(.backgroundColor, value: tagTint, range: match.range)
            }
        }

        private func extractRuns(from storage: NSTextStorage) -> [RichTextRun] {
            var runs: [RichTextRun] = []
            let full = NSRange(location: 0, length: storage.length)
            storage.enumerateAttributes(in: full, options: []) { attrs, range, _ in
                let substring = (storage.string as NSString).substring(with: range)
                guard !substring.isEmpty else { return }
                let font = attrs[.font] as? NSFont
                let traits = font.map { NSFontManager.shared.traits(of: $0) } ?? []
                let isBold = traits.contains(.boldFontMask)
                let isItalic = traits.contains(.italicFontMask)
                let isUnderline = ((attrs[.underlineStyle] as? Int) ?? 0) != 0
                let customSize = attrs[RichTextNSViewRepresentable.customSizeKey] as? Double
                let customColor = attrs[RichTextNSViewRepresentable.customColorKey] as? String

                // Coalesce adjacent runs with identical style
                if var last = runs.last,
                   last.isBold == isBold,
                   last.isItalic == isItalic,
                   last.isUnderline == isUnderline,
                   last.fontSizePt == customSize,
                   last.colorHex == customColor {
                    last.text += substring
                    runs[runs.count - 1] = last
                } else {
                    runs.append(RichTextRun(
                        text: substring,
                        isBold: isBold,
                        isItalic: isItalic,
                        isUnderline: isUnderline,
                        fontSizePt: customSize,
                        colorHex: customColor
                    ))
                }
            }
            return runs.isEmpty ? [RichTextRun(text: "")] : runs
        }

        private func nsColor(hex: String) -> NSColor {
            let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
            var int: UInt64 = 0
            Scanner(string: cleaned).scanHexInt64(&int)
            let r = CGFloat((int >> 16) & 0xFF) / 255.0
            let g = CGFloat((int >> 8) & 0xFF) / 255.0
            let b = CGFloat(int & 0xFF) / 255.0
            return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
        }
    }
}

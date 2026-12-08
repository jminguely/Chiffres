import SwiftUI
import AppKit
import ChiffresCore

/// Coordinates inline rich formatting state (`B` / `I` / `U` / `•`) between the currently focused
/// `AutoSizingRichTextView` and toolbar formatting buttons without stealing responder focus.
@MainActor
@Observable
final class RichFormattingController {
    weak var activeTextView: AutoSizingRichTextView?
    var hasActiveEditor: Bool = false
    var isBold: Bool = false
    var isItalic: Bool = false
    var isUnderline: Bool = false

    func register(_ textView: AutoSizingRichTextView) {
        activeTextView = textView
        hasActiveEditor = textView.isEditable
        syncSelectionState()
    }

    func unregister(_ textView: AutoSizingRichTextView) {
        guard activeTextView === textView else { return }
        activeTextView = nil
        hasActiveEditor = false
        isBold = false
        isItalic = false
        isUnderline = false
    }

    func syncSelectionState() {
        guard let tv = activeTextView, tv.isEditable else {
            hasActiveEditor = false
            isBold = false
            isItalic = false
            isUnderline = false
            return
        }
        hasActiveEditor = true
        let state = tv.currentSelectionStyle()
        isBold = state.isBold
        isItalic = state.isItalic
        isUnderline = state.isUnderline
    }

    func toggleBold() {
        activeTextView?.toggleBold()
    }

    func toggleItalic() {
        activeTextView?.toggleItalic()
    }

    func toggleUnderline() {
        activeTextView?.toggleUnderline()
    }

    func toggleBullet() {
        activeTextView?.toggleBullet()
    }
}

/// Shared discreet B / I / U / • toolbar controls bound to a `RichFormattingController`.
struct RichFormattingToolbarButtons: View {
    let controller: RichFormattingController

    var body: some View {
        HStack(spacing: 2) {
            Button { controller.toggleBold() } label: {
                Image(systemName: "bold").font(.caption)
            }
            .buttonStyle(.chiffresGhost(active: controller.isBold))
            .disabled(!controller.hasActiveEditor)
            .help("Bold (⌘B)")

            Button { controller.toggleItalic() } label: {
                Image(systemName: "italic").font(.caption)
            }
            .buttonStyle(.chiffresGhost(active: controller.isItalic))
            .disabled(!controller.hasActiveEditor)
            .help("Italic (⌘I)")

            Button { controller.toggleUnderline() } label: {
                Image(systemName: "underline").font(.caption)
            }
            .buttonStyle(.chiffresGhost(active: controller.isUnderline))
            .disabled(!controller.hasActiveEditor)
            .help("Underline (⌘U)")

            Button { controller.toggleBullet() } label: {
                Image(systemName: "list.bullet").font(.caption)
            }
            .buttonStyle(.chiffresGhost)
            .disabled(!controller.hasActiveEditor)
            .help("Toggle Bullet Point")
        }
    }
}

/// Auto-sizing AppKit `NSTextView` editing clean inline HTML markup (`<b>`, `<i>`, `<u>`, `\n`)
/// natively as rich text while keeping fonts/colors/paste clean.
final class AutoSizingRichTextView: NSTextView {
    var baseFontFamily: String = ""
    var baseFontSize: CGFloat = 10
    var baseFont: NSFont = NSFont.systemFont(ofSize: 10)
    var baseColor: NSColor = .textColor
    var lineSpacing: CGFloat = 2
    weak var formattingController: RichFormattingController?
    var onMarkupChanged: ((String) -> Void)?
    var isApplyingExternalMarkup: Bool = false
    var lastSerializedMarkup: String = ""

    static func resolveFont(family: String, size: CGFloat, bold: Bool, italic: Bool) -> NSFont {
        let weight: NSFont.Weight = bold ? .bold : .regular
        let fmWeight = bold ? 9 : 5
        var traits: NSFontTraitMask = []
        if bold { traits.insert(.boldFontMask) }
        if italic { traits.insert(.italicFontMask) }

        if family.isEmpty || family == "SF Pro" || family == "System" {
            let base = NSFont.systemFont(ofSize: size, weight: weight)
            if italic {
                return NSFontManager.shared.convert(base, toHaveTrait: .italicFontMask)
            }
            return base
        }

        if let f = NSFontManager.shared.font(withFamily: family, traits: traits, weight: fmWeight, size: size) {
            return f
        }
        if let f = NSFont(name: family, size: size) {
            var converted = f
            if bold { converted = NSFontManager.shared.convert(converted, toHaveTrait: .boldFontMask) }
            if italic { converted = NSFontManager.shared.convert(converted, toHaveTrait: .italicFontMask) }
            return converted
        }
        let fallback = NSFont.systemFont(ofSize: size, weight: weight)
        return italic ? NSFontManager.shared.convert(fallback, toHaveTrait: .italicFontMask) : fallback
    }

    private func defaultTypingAttributes() -> [NSAttributedString.Key: Any] {
        let pStyle = NSMutableParagraphStyle()
        pStyle.lineSpacing = lineSpacing
        return [
            .font: baseFont,
            .foregroundColor: baseColor,
            .paragraphStyle: pStyle
        ]
    }

    private static func hasBoldTrait(_ font: NSFont) -> Bool {
        NSFontManager.shared.traits(of: font).contains(.boldFontMask)
            || font.fontDescriptor.symbolicTraits.contains(.bold)
    }

    private static func hasItalicTrait(_ font: NSFont) -> Bool {
        NSFontManager.shared.traits(of: font).contains(.italicFontMask)
            || font.fontDescriptor.symbolicTraits.contains(.italic)
    }

    func currentSelectionStyle() -> (isBold: Bool, isItalic: Bool, isUnderline: Bool) {
        let range = selectedRange()
        if range.length > 0, let storage = textStorage, range.location < storage.length {
            let attrs = storage.attributes(at: range.location, effectiveRange: nil)
            let font = (attrs[.font] as? NSFont) ?? baseFont
            let underline = ((attrs[.underlineStyle] as? Int) ?? 0) != 0
            return (Self.hasBoldTrait(font), Self.hasItalicTrait(font), underline)
        } else {
            let attrs = typingAttributes
            let font = (attrs[.font] as? NSFont) ?? baseFont
            let underline = ((attrs[.underlineStyle] as? Int) ?? 0) != 0
            return (Self.hasBoldTrait(font), Self.hasItalicTrait(font), underline)
        }
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok {
            formattingController?.register(self)
        }
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok {
            formattingController?.unregister(self)
        }
        return ok
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isEditable,
              window?.firstResponder === self,
              event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
              let key = event.charactersIgnoringModifiers?.lowercased() else {
            return super.performKeyEquivalent(with: event)
        }
        switch key {
        case "b":
            toggleBold()
            return true
        case "i":
            toggleItalic()
            return true
        case "u":
            toggleUnderline()
            return true
        default:
            return super.performKeyEquivalent(with: event)
        }
    }

    func toggleBold() {
        guard isEditable else { return }
        toggleFontStyle(isBoldToggle: true)
    }

    func toggleItalic() {
        guard isEditable else { return }
        toggleFontStyle(isBoldToggle: false)
    }

    private func toggleFontStyle(isBoldToggle: Bool) {
        let range = selectedRange()
        if range.length > 0, let storage = textStorage, NSMaxRange(range) <= storage.length {
            let headFont = (storage.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont) ?? baseFont
            let currentlyOn = isBoldToggle ? Self.hasBoldTrait(headFont) : Self.hasItalicTrait(headFont)
            let targetOn = !currentlyOn

            guard shouldChangeText(in: range, replacementString: nil) else { return }
            storage.beginEditing()
            storage.enumerateAttribute(.font, in: range) { val, subRange, _ in
                let f = (val as? NSFont) ?? self.baseFont
                let nextBold = isBoldToggle ? targetOn : Self.hasBoldTrait(f)
                let nextItalic = isBoldToggle ? Self.hasItalicTrait(f) : targetOn
                let converted = Self.resolveFont(
                    family: self.baseFontFamily,
                    size: self.baseFontSize,
                    bold: nextBold,
                    italic: nextItalic
                )
                storage.addAttribute(.font, value: converted, range: subRange)
            }
            storage.endEditing()
            didChangeText()
            notifyMarkupAndState()
        } else {
            var attrs = typingAttributes.isEmpty ? defaultTypingAttributes() : typingAttributes
            let curFont = (attrs[.font] as? NSFont) ?? baseFont
            let nextBold = isBoldToggle ? !Self.hasBoldTrait(curFont) : Self.hasBoldTrait(curFont)
            let nextItalic = isBoldToggle ? Self.hasItalicTrait(curFont) : !Self.hasItalicTrait(curFont)
            attrs[.font] = Self.resolveFont(
                family: baseFontFamily,
                size: baseFontSize,
                bold: nextBold,
                italic: nextItalic
            )
            typingAttributes = attrs
            formattingController?.syncSelectionState()
        }
    }

    func toggleUnderline() {
        guard isEditable else { return }
        let range = selectedRange()
        if range.length > 0, let storage = textStorage, NSMaxRange(range) <= storage.length {
            let cur = (storage.attribute(.underlineStyle, at: range.location, effectiveRange: nil) as? Int) ?? 0
            let next = (cur == 0) ? NSUnderlineStyle.single.rawValue : 0
            guard shouldChangeText(in: range, replacementString: nil) else { return }
            storage.beginEditing()
            if next == 0 {
                storage.removeAttribute(.underlineStyle, range: range)
            } else {
                storage.addAttribute(.underlineStyle, value: next, range: range)
            }
            storage.endEditing()
            didChangeText()
            notifyMarkupAndState()
        } else {
            var attrs = typingAttributes.isEmpty ? defaultTypingAttributes() : typingAttributes
            let cur = (attrs[.underlineStyle] as? Int) ?? 0
            if cur == 0 {
                attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
            } else {
                attrs.removeValue(forKey: .underlineStyle)
            }
            typingAttributes = attrs
            formattingController?.syncSelectionState()
        }
    }

    func toggleBullet() {
        guard isEditable, let storage = textStorage else { return }
        let nsStr = storage.string as NSString
        let sel = selectedRange()
        let paraRange = nsStr.paragraphRange(for: sel)

        // Collect line start indices within paraRange
        var lineStarts: [(start: Int, text: String)] = []
        var cursor = paraRange.location
        let end = NSMaxRange(paraRange)
        if cursor == end {
            lineStarts.append((cursor, ""))
        } else {
            while cursor < end {
                var lineEnd = 0
                var contentEnd = 0
                nsStr.getLineStart(nil, end: &lineEnd, contentsEnd: &contentEnd, for: NSRange(location: cursor, length: 0))
                let contentLen = max(0, min(contentEnd, end) - cursor)
                let lineText = nsStr.substring(with: NSRange(location: cursor, length: contentLen))
                lineStarts.append((cursor, lineText))
                if lineEnd <= cursor { break }
                cursor = lineEnd
            }
        }

        let nonEmpty = lineStarts.filter { !$0.text.isEmpty }
        let targetLines = nonEmpty.isEmpty ? lineStarts : nonEmpty
        let allHaveBullet = !targetLines.isEmpty && targetLines.allSatisfy {
            $0.text.hasPrefix("• ") || $0.text.hasPrefix("- ")
        }

        guard shouldChangeText(in: paraRange, replacementString: nil) else { return }
        storage.beginEditing()
        var newSel = sel
        let bulletAttrs = defaultTypingAttributes()

        for entry in targetLines.reversed() {
            if allHaveBullet {
                let delRange = NSRange(location: entry.start, length: 2)
                storage.deleteCharacters(in: delRange)
                if entry.start < newSel.location {
                    newSel.location = max(entry.start, newSel.location - 2)
                } else if newSel.length > 0 && entry.start < NSMaxRange(newSel) {
                    newSel.length = max(0, newSel.length - 2)
                }
            } else if !entry.text.hasPrefix("• ") && !entry.text.hasPrefix("- ") {
                storage.insert(NSAttributedString(string: "• ", attributes: bulletAttrs), at: entry.start)
                if entry.start <= newSel.location {
                    newSel.location += 2
                } else if newSel.length > 0 && entry.start < NSMaxRange(newSel) {
                    newSel.length += 2
                }
            }
        }
        storage.endEditing()
        didChangeText()
        let clampedLoc = min(max(0, newSel.location), storage.length)
        let clampedLen = min(max(0, newSel.length), storage.length - clampedLoc)
        setSelectedRange(NSRange(location: clampedLoc, length: clampedLen))
        notifyMarkupAndState()
    }

    override func paste(_ sender: Any?) {
        performCleanPaste()
    }

    override func pasteAsRichText(_ sender: Any?) {
        performCleanPaste()
    }

    private func performCleanPaste() {
        guard isEditable, let storage = textStorage else { return }
        let pb = NSPasteboard.general
        let cleanAttr: NSAttributedString?

        if let rtfData = pb.data(forType: .rtf),
           let parsed = try? NSAttributedString(
               data: rtfData,
               options: [.documentType: NSAttributedString.DocumentType.rtf],
               documentAttributes: nil
           ) {
            cleanAttr = sanitizePastedAttributedString(parsed)
        } else if let htmlData = pb.data(forType: .html),
                  let parsed = try? NSAttributedString(
                      data: htmlData,
                      options: [
                          .documentType: NSAttributedString.DocumentType.html,
                          .characterEncoding: String.Encoding.utf8.rawValue
                      ],
                      documentAttributes: nil
                  ) {
            cleanAttr = sanitizePastedAttributedString(parsed)
        } else if let plain = pb.string(forType: .string) {
            let normalized = plain
                .replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
            let attrs = typingAttributes.isEmpty ? defaultTypingAttributes() : typingAttributes
            cleanAttr = NSAttributedString(string: normalized, attributes: attrs)
        } else {
            cleanAttr = nil
        }

        guard let insertion = cleanAttr else { return }
        let range = selectedRange()
        guard shouldChangeText(in: range, replacementString: insertion.string) else { return }
        storage.replaceCharacters(in: range, with: insertion)
        didChangeText()
        setSelectedRange(NSRange(location: range.location + insertion.length, length: 0))
        notifyMarkupAndState()
    }

    private func sanitizePastedAttributedString(_ source: NSAttributedString) -> NSAttributedString {
        var runs: [InlineMarkupRun] = []
        let fullRange = NSRange(location: 0, length: source.length)
        source.enumerateAttributes(in: fullRange, options: []) { attrs, subRange, _ in
            let text = (source.string as NSString).substring(with: subRange)
            guard !text.isEmpty else { return }
            let font = attrs[.font] as? NSFont
            let bold = font.map { Self.hasBoldTrait($0) } ?? false
            let italic = font.map { Self.hasItalicTrait($0) } ?? false
            let underline = ((attrs[.underlineStyle] as? Int) ?? 0) != 0
            runs.append(InlineMarkupRun(text: text, isBold: bold, isItalic: italic, isUnderline: underline))
        }
        let cleaned = InlineMarkup.serialize(runs)
        var parsedRuns = InlineMarkup.parse(cleaned)
        let plainPb = NSPasteboard.general.string(forType: .string) ?? ""
        if !plainPb.isEmpty && !plainPb.hasSuffix("\n"),
           var last = parsedRuns.last,
           last.text.hasSuffix("\n") {
            last.text.removeLast()
            if last.text.isEmpty {
                parsedRuns.removeLast()
            } else {
                parsedRuns[parsedRuns.count - 1] = last
            }
        }
        return buildAttributedString(from: parsedRuns)
    }

    func extractMarkup() -> String {
        guard let storage = textStorage, storage.length > 0 else { return "" }
        var runs: [InlineMarkupRun] = []
        let full = NSRange(location: 0, length: storage.length)
        storage.enumerateAttributes(in: full, options: []) { attrs, subRange, _ in
            let text = (storage.string as NSString).substring(with: subRange)
            guard !text.isEmpty else { return }
            let font = attrs[.font] as? NSFont
            let bold = font.map { Self.hasBoldTrait($0) } ?? false
            let italic = font.map { Self.hasItalicTrait($0) } ?? false
            let underline = ((attrs[.underlineStyle] as? Int) ?? 0) != 0
            runs.append(InlineMarkupRun(text: text, isBold: bold, isItalic: italic, isUnderline: underline))
        }
        return InlineMarkup.serialize(runs)
    }

    func buildAttributedString(from runs: [InlineMarkupRun]) -> NSAttributedString {
        let pStyle = NSMutableParagraphStyle()
        pStyle.lineSpacing = lineSpacing
        let result = NSMutableAttributedString()
        for run in runs {
            let font = Self.resolveFont(
                family: baseFontFamily,
                size: baseFontSize,
                bold: run.isBold,
                italic: run.isItalic
            )
            var attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: baseColor,
                .paragraphStyle: pStyle
            ]
            if run.isUnderline {
                attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
            }
            result.append(NSAttributedString(string: run.text, attributes: attrs))
        }
        return result
    }

    func applyMarkup(_ raw: String, force: Bool = false) {
        let normalized = InlineMarkup.normalize(raw)
        if !force && normalized == lastSerializedMarkup { return }
        guard let storage = textStorage else { return }

        let oldRange = selectedRange()
        let wasFirstResponder = (window?.firstResponder === self)

        isApplyingExternalMarkup = true
        lastSerializedMarkup = normalized
        let runs = InlineMarkup.parse(normalized)
        storage.setAttributedString(buildAttributedString(from: runs))
        typingAttributes = defaultTypingAttributes()
        if wasFirstResponder {
            let len = storage.length
            let clampedLoc = min(oldRange.location, len)
            let clampedLen = min(oldRange.length, len - clampedLoc)
            setSelectedRange(NSRange(location: clampedLoc, length: clampedLen))
        }
        isApplyingExternalMarkup = false
        invalidateIntrinsicContentSize()
    }

    func notifyMarkupAndState() {
        let markup = extractMarkup()
        lastSerializedMarkup = markup
        invalidateIntrinsicContentSize()
        onMarkupChanged?(markup)
        formattingController?.syncSelectionState()
    }

    func measuredHeight(forWidth width: CGFloat) -> CGFloat {
        guard let lm = layoutManager, let tc = textContainer else {
            return ceil(baseFontSize * 1.35)
        }
        let targetW = max(20, width)
        if abs(tc.containerSize.width - targetW) > 0.5 || tc.containerSize.height < 1_000_000 {
            tc.containerSize = CGSize(width: targetW, height: CGFloat.greatestFiniteMagnitude)
        }
        lm.ensureLayout(for: tc)
        let used = lm.usedRect(for: tc)
        let lineMin = ceil(baseFontSize * 1.35)
        return ceil(max(used.height, lineMin))
    }

    override var intrinsicContentSize: NSSize {
        let w = bounds.width > 1 ? bounds.width : 240
        return NSSize(width: NSView.noIntrinsicMetric, height: measuredHeight(forWidth: w))
    }
}

/// Borderless inline rich text field for `DocumentItem.notes` and `CatalogItem.notes`.
/// Edits `<b>`, `<i>`, `<u>`, and `\n` natively as rich text without ever showing raw HTML tags.
struct InlineRichTextEditor: View {
    @Binding var markup: String
    let placeholder: String
    let fontFamily: String
    let fontSize: CGFloat
    let textColor: NSColor
    let isEditable: Bool
    var lineSpacing: CGFloat = 2
    var minHeight: CGFloat = 0
    let controller: RichFormattingController?

    var body: some View {
        ZStack(alignment: .topLeading) {
            if isEditable && InlineMarkup.plainText(from: markup).isEmpty {
                Text(placeholder)
                    .font(Font(AutoSizingRichTextView.resolveFont(
                        family: fontFamily,
                        size: fontSize,
                        bold: false,
                        italic: false
                    )))
                    .foregroundStyle(Color(nsColor: textColor).opacity(0.38))
                    .allowsHitTesting(false)
            }

            InlineRichTextNSViewRepresentable(
                markup: $markup,
                fontFamily: fontFamily,
                fontSize: fontSize,
                textColor: textColor,
                isEditable: isEditable,
                lineSpacing: lineSpacing,
                minHeight: minHeight,
                controller: controller
            )
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

private struct InlineRichTextNSViewRepresentable: NSViewRepresentable {
    @Binding var markup: String
    let fontFamily: String
    let fontSize: CGFloat
    let textColor: NSColor
    let isEditable: Bool
    let lineSpacing: CGFloat
    let minHeight: CGFloat
    let controller: RichFormattingController?

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> AutoSizingRichTextView {
        let tv = AutoSizingRichTextView()
        tv.drawsBackground = false
        tv.isRichText = true
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.usesFontPanel = false
        tv.usesRuler = false
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.textContainerInset = .zero
        tv.textContainer?.lineFragmentPadding = 0
        tv.textContainer?.widthTracksTextView = true
        tv.isHorizontallyResizable = false
        tv.isVerticallyResizable = false
        tv.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        tv.setContentHuggingPriority(.required, for: .vertical)
        tv.delegate = context.coordinator
        configureAppearance(tv)
        tv.formattingController = controller
        tv.onMarkupChanged = { newMarkup in
            if context.coordinator.parent.markup != newMarkup {
                context.coordinator.parent.markup = newMarkup
            }
        }
        tv.applyMarkup(markup, force: true)
        return tv
    }

    func updateNSView(_ tv: AutoSizingRichTextView, context: Context) {
        context.coordinator.parent = self
        tv.formattingController = controller
        let appearanceChanged = configureAppearance(tv)
        let normalizedIncoming = InlineMarkup.normalize(markup)
        if appearanceChanged || (normalizedIncoming != tv.lastSerializedMarkup && !tv.isApplyingExternalMarkup) {
            tv.applyMarkup(markup, force: appearanceChanged)
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: AutoSizingRichTextView, context: Context) -> CGSize? {
        let proposedW: CGFloat? = proposal.width.flatMap { $0.isFinite && $0 > 1 ? $0 : nil }
        let width = proposedW ?? max(nsView.bounds.width, 160)
        let height = max(minHeight, nsView.measuredHeight(forWidth: width))
        return CGSize(width: width, height: height)
    }

    @discardableResult
    private func configureAppearance(_ tv: AutoSizingRichTextView) -> Bool {
        let fontChanged = tv.baseFontFamily != fontFamily
            || abs(tv.baseFontSize - fontSize) > 0.05
            || abs(tv.lineSpacing - lineSpacing) > 0.05
            || !tv.baseColor.isEqual(textColor)

        tv.baseFontFamily = fontFamily
        tv.baseFontSize = fontSize
        tv.lineSpacing = lineSpacing
        tv.baseColor = textColor
        tv.baseFont = AutoSizingRichTextView.resolveFont(
            family: fontFamily,
            size: fontSize,
            bold: false,
            italic: false
        )
        if tv.isEditable != isEditable {
            tv.isEditable = isEditable
            tv.isSelectable = true
            tv.insertionPointColor = textColor
            if tv.window?.firstResponder === tv {
                controller?.syncSelectionState()
            }
        } else {
            tv.insertionPointColor = textColor
        }
        return fontChanged
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: InlineRichTextNSViewRepresentable

        init(_ parent: InlineRichTextNSViewRepresentable) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? AutoSizingRichTextView,
                  !tv.isApplyingExternalMarkup else { return }
            tv.notifyMarkupAndState()
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let tv = notification.object as? AutoSizingRichTextView,
                  !tv.isApplyingExternalMarkup,
                  tv.window?.firstResponder === tv else { return }
            tv.formattingController?.syncSelectionState()
        }
    }
}

import Foundation
import CoreGraphics
import CoreText
import AppKit
import ChiffresCore

public struct VoucherRenderContext: Sendable {
    public let voucher: Voucher
    public let profile: BusinessProfile
    public let layout: VoucherLayoutConfig
    public let logoData: Data?
    public let backgroundImageData: Data?

    public init(
        voucher: Voucher,
        profile: BusinessProfile,
        layout: VoucherLayoutConfig,
        logoData: Data? = nil,
        backgroundImageData: Data? = nil
    ) {
        self.voucher = voucher
        self.profile = profile
        self.layout = layout
        self.logoData = logoData
        self.backgroundImageData = backgroundImageData
    }
}

public enum VoucherPDFRenderer {
    private static func mm(_ value: Double) -> CGFloat {
        CGFloat(value * 2.83464567)
    }

    public static func renderPDFData(context input: VoucherRenderContext) -> Data {
        let layout = input.layout
        let size = layout.pageFormat.sizePt
        let pageW = CGFloat(size.width)
        let pageH = CGFloat(size.height)
        var mediaBox = CGRect(x: 0, y: 0, width: pageW, height: pageH)

        let pdfData = NSMutableData()
        guard let consumer = CGDataConsumer(data: pdfData as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil)
        else { return Data() }

        let bgColor = nsColor(hex: layout.backgroundColorHex)
        let accentColor = nsColor(hex: layout.accentColorHex)
        let textColor = nsColor(hex: layout.textColorHex)
        let mutedColor = nsColor(hex: layout.mutedColorHex)

        // Adaptive scale factor so A6 and DL cards remain balanced without overflowing
        let scale: CGFloat
        switch layout.pageFormat {
        case .a4Portrait: scale = 1.08
        case .a5Landscape: scale = 1.0
        case .a6Landscape: scale = 0.74
        case .dlLandscape: scale = 0.78
        }

        let margin = mm(layout.marginMm) * (layout.pageFormat == .a6Landscape || layout.pageFormat == .dlLandscape ? 0.72 : 1.0)
        let innerPad: CGFloat = (layout.borderStyle == .doubleFrame ? 18 : 14) * scale
        let leftPadExtra: CGFloat = (layout.borderStyle == .accentBarLeft ? 16 : 0)
        let topPadExtra: CGFloat = (layout.borderStyle == .accentBarTop ? 12 : 0)

        let contentLeft = margin + innerPad + leftPadExtra
        let contentRight = pageW - margin - innerPad
        let contentW = max(100, contentRight - contentLeft)
        let contentTop = margin + innerPad + topPadExtra
        let contentBottom = margin + innerPad

        let eyebrowFont = makeFont(family: "Helvetica Neue", size: max(7, 8.5 * scale), bold: true)
        let brandFont = makeFont(family: layout.fontFamily, size: max(12, CGFloat(layout.titleFontSizePt) * scale), bold: false)
        let subtitleFont = makeFont(family: layout.fontFamily, size: max(8, CGFloat(layout.bodyFontSizePt) * 0.95 * scale), bold: false)
        let heroFont = makeFont(family: layout.fontFamily, size: max(14, CGFloat(layout.titleFontSizePt) * 0.92 * scale), bold: true)
        let valuePillFont = makeFont(family: "Helvetica Neue", size: max(9.5, CGFloat(layout.bodyFontSizePt) * 1.15 * scale), bold: true)
        let bodyFont = makeFont(family: layout.fontFamily, size: max(8.5, CGFloat(layout.bodyFontSizePt) * scale), bold: false)
        let bodyBoldFont = makeFont(family: layout.fontFamily, size: max(8.5, CGFloat(layout.bodyFontSizePt) * scale), bold: true)
        let metaFont = makeFont(family: "Helvetica Neue", size: max(7.5, 8.8 * scale), bold: false)
        let codeFont = makeFont(family: "Menlo", size: max(8.0, 9.5 * scale), bold: true)
        let footerFont = makeFont(family: "Helvetica Neue", size: max(6.8, 7.8 * scale), bold: false)

        let lang = input.voucher.language
        let labels = VoucherLocalizedLabels.forLanguage(lang)

        ctx.beginPDFPage(nil)

        // 1. Background fill
        ctx.saveGState()
        ctx.setFillColor(bgColor.cgColor)
        ctx.fill(mediaBox)
        ctx.restoreGState()

        // 2. Optional full-bleed background image
        if let bgImgData = input.backgroundImageData {
            drawBackgroundGraphic(data: bgImgData, opacity: CGFloat(max(0.02, min(1.0, layout.backgroundImageOpacity))), in: ctx, rect: mediaBox)
        }

        // 3. Decorative border / accent band
        drawBorder(style: layout.borderStyle, margin: margin, accentColor: accentColor.cgColor, in: ctx, pageW: pageW, pageH: pageH)

        // Helper converting top-down offset to CoreGraphics bottom-up Y
        func cgY(_ topOffset: CGFloat) -> CGFloat { pageH - topOffset }

        var cursorY = contentTop + (layout.pageFormat == .a4Portrait ? 24 : 4)

        // 4. Optional centered logo
        if layout.showLogo, let logoData = input.logoData {
            let logoSide = mm(layout.logoSizeMm) * scale
            let logoRect = CGRect(
                x: contentLeft + (contentW - logoSide) / 2,
                y: cgY(cursorY + logoSide),
                width: logoSide,
                height: logoSide
            )
            drawGraphic(data: logoData, in: ctx, rect: logoRect)
            cursorY += logoSide + 8 * scale
        }

        // 5. Eyebrow ("BON CADEAU")
        let eyebrow = layout.eyebrow(for: lang).trimmingCharacters(in: .whitespacesAndNewlines)
        if !eyebrow.isEmpty {
            let h = drawCenteredText(eyebrow.uppercased(), font: eyebrowFont, color: accentColor, kern: 3.0 * scale, x: contentLeft, topY: cursorY, width: contentW, in: ctx, pageH: pageH)
            cursorY += h + 6 * scale
        }

        // 6. Brand Title & Subtitle
        let brandTitle = layout.brandTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? input.profile.displayName
            : layout.brandTitle
        if !brandTitle.isEmpty {
            let h = drawCenteredText(brandTitle, font: brandFont, color: textColor, kern: 0.4, x: contentLeft, topY: cursorY, width: contentW, in: ctx, pageH: pageH)
            cursorY += h + 3 * scale
        }

        let subtitle = layout.brandSubtitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !subtitle.isEmpty {
            let h = drawCenteredText(subtitle, font: subtitleFont, color: mutedColor, kern: 0.2, x: contentLeft, topY: cursorY, width: contentW, in: ctx, pageH: pageH)
            cursorY += h + 8 * scale
        } else {
            cursorY += 6 * scale
        }

        // Hairline ornamental accent divider
        let ruleW: CGFloat = min(contentW * 0.26, 72 * scale)
        ctx.saveGState()
        ctx.setStrokeColor(accentColor.withAlphaComponent(0.55).cgColor)
        ctx.setLineWidth(0.9)
        let ruleY = cgY(cursorY)
        ctx.move(to: CGPoint(x: contentLeft + (contentW - ruleW) / 2, y: ruleY))
        ctx.addLine(to: CGPoint(x: contentLeft + (contentW + ruleW) / 2, y: ruleY))
        ctx.strokePath()
        ctx.restoreGState()
        cursorY += (layout.pageFormat == .a4Portrait ? 34 : 16) * scale

        // 7. Focal Hero: Service Name and/or Monetary Value
        let v = input.voucher
        if v.voucherType == .service && !v.serviceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let h = drawCenteredText(v.serviceName, font: heroFont, color: textColor, kern: 0, x: contentLeft, topY: cursorY, width: contentW, in: ctx, pageH: pageH)
            cursorY += h + 6 * scale

            if layout.showValueAmount && v.voucherValueDecimal > 0 {
                let valStr = SwissFormat.amount(v.voucherValueDecimal, currency: v.currencyCode)
                let vh = drawCenteredText(valStr, font: valuePillFont, color: accentColor, kern: 0.6, x: contentLeft, topY: cursorY, width: contentW, in: ctx, pageH: pageH)
                cursorY += vh + 10 * scale
            } else {
                cursorY += 8 * scale
            }
        } else {
            let valStr = SwissFormat.amount(v.voucherValueDecimal, currency: v.currencyCode)
            let h = drawCenteredText(valStr, font: heroFont, color: accentColor, kern: 0.6, x: contentLeft, topY: cursorY, width: contentW, in: ctx, pageH: pageH)
            cursorY += h + 12 * scale
        }

        // 8. Recipient & Buyer personalization
        let extraSpaceBeforePeople: CGFloat = layout.pageFormat == .a4Portrait ? 24 : 4
        cursorY += extraSpaceBeforePeople

        if layout.showRecipient {
            let recipText = v.recipientName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "__________________________"
                : v.recipientName
            let h = drawLabelValueCentered(label: labels.forRecipient, value: recipText, labelFont: bodyFont, valueFont: bodyBoldFont, labelColor: mutedColor, valueColor: textColor, x: contentLeft, topY: cursorY, width: contentW, in: ctx, pageH: pageH)
            cursorY += h + 5 * scale
        }

        if layout.showBuyer && !v.buyerName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let h = drawLabelValueCentered(label: labels.fromBuyer, value: v.buyerName, labelFont: bodyFont, valueFont: bodyFont, labelColor: mutedColor, valueColor: textColor, x: contentLeft, topY: cursorY, width: contentW, in: ctx, pageH: pageH)
            cursorY += h + 4 * scale
        }

        // 9. Bottom-Anchored Footer (Code, Validity, Booking Note, Studio Contact)
        let contactText = resolveContactLine(layout: layout, profile: input.profile)
        let footerNote = layout.footerNote(for: lang).trimmingCharacters(in: .whitespacesAndNewlines)

        let contactH: CGFloat = contactText.isEmpty ? 0 : measureMultiline(contactText, font: footerFont, width: contentW) + 4
        let noteH: CGFloat = footerNote.isEmpty ? 0 : measureMultiline(footerNote, font: footerFont, width: contentW) + 6
        let metaRowH: CGFloat = (layout.showVoucherCode || layout.showValidityDate || layout.showDeliveryNote) ? (18 * scale) : 0
        let totalFooterH = metaRowH + noteH + contactH + 10 * scale

        var footerY = max(cursorY + 12 * scale, pageH - contentBottom - totalFooterH)

        // Thin horizontal divider above footer
        ctx.saveGState()
        ctx.setStrokeColor(accentColor.withAlphaComponent(0.32).cgColor)
        ctx.setLineWidth(0.6)
        let divY = cgY(footerY)
        ctx.move(to: CGPoint(x: contentLeft, y: divY))
        ctx.addLine(to: CGPoint(x: contentRight, y: divY))
        ctx.strokePath()
        ctx.restoreGState()
        footerY += 8 * scale

        // Meta row: Voucher Code (left) + Validity Date (right)
        if metaRowH > 0 {
            if layout.showVoucherCode {
                let codeDisplay = v.code.isEmpty ? (v.stripePaymentIntentId ?? "—") : v.code
                _ = drawSingleLine("\(labels.codePrefix) \(codeDisplay)", font: codeFont, color: textColor, x: contentLeft, topY: footerY, width: contentW * 0.55, align: .left, in: ctx, pageH: pageH)
            }
            if layout.showValidityDate {
                let validText: String
                if let validUntil = v.validUntil {
                    validText = "\(labels.validUntil) \(SwissFormat.date(validUntil))"
                } else {
                    validText = "\(labels.issuedOn) \(SwissFormat.date(v.purchaseDate))"
                }
                _ = drawSingleLine(validText, font: metaFont, color: mutedColor, x: contentLeft + contentW * 0.45, topY: footerY, width: contentW * 0.55, align: .right, in: ctx, pageH: pageH)
            }
            footerY += metaRowH
        }

        if !footerNote.isEmpty {
            let h = drawCenteredText(footerNote, font: footerFont, color: mutedColor, kern: 0, x: contentLeft, topY: footerY, width: contentW, in: ctx, pageH: pageH)
            footerY += h + 4 * scale
        }

        if !contactText.isEmpty {
            _ = drawCenteredText(contactText, font: footerFont, color: mutedColor, kern: 0.2, x: contentLeft, topY: footerY, width: contentW, in: ctx, pageH: pageH)
        }

        ctx.endPDFPage()
        ctx.closePDF()
        return pdfData as Data
    }

    // MARK: - Helpers

    private static func resolveContactLine(layout: VoucherLayoutConfig, profile: BusinessProfile) -> String {
        let override = layout.footerContactOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        if !override.isEmpty { return override }
        let cityLine = [profile.zip, profile.city].filter { !$0.isEmpty }.joined(separator: " ")
        let addr = [profile.address, cityLine].filter { !$0.isEmpty }.joined(separator: ", ")
        return [addr, profile.phone, profile.email, profile.website]
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .joined(separator: "  •  ")
    }

    private static func drawBorder(
        style: VoucherBorderStyle,
        margin: CGFloat,
        accentColor: CGColor,
        in ctx: CGContext,
        pageW: CGFloat,
        pageH: CGFloat
    ) {
        ctx.saveGState()
        switch style {
        case .none:
            break
        case .thinFrame:
            ctx.setStrokeColor(accentColor)
            ctx.setLineWidth(0.85)
            ctx.stroke(CGRect(x: margin, y: margin, width: pageW - margin * 2, height: pageH - margin * 2))
        case .doubleFrame:
            ctx.setStrokeColor(accentColor)
            ctx.setLineWidth(1.1)
            ctx.stroke(CGRect(x: margin, y: margin, width: pageW - margin * 2, height: pageH - margin * 2))
            ctx.setLineWidth(0.45)
            let inset: CGFloat = 4.5
            ctx.stroke(CGRect(x: margin + inset, y: margin + inset, width: pageW - (margin + inset) * 2, height: pageH - (margin + inset) * 2))
        case .accentBarTop:
            ctx.setFillColor(accentColor)
            ctx.fill(CGRect(x: 0, y: pageH - 12, width: pageW, height: 12))
        case .accentBarLeft:
            ctx.setFillColor(accentColor)
            ctx.fill(CGRect(x: 0, y: 0, width: 16, height: pageH))
        }
        ctx.restoreGState()
    }

    private static func drawBackgroundGraphic(data: Data, opacity: CGFloat, in ctx: CGContext, rect: CGRect) {
        ctx.saveGState()
        ctx.setAlpha(opacity)
        if data.starts(with: Data("%PDF".utf8)),
           let provider = CGDataProvider(data: data as CFData),
           let pdfDoc = CGPDFDocument(provider),
           let page = pdfDoc.page(at: 1) {
            let box = page.getBoxRect(.mediaBox)
            let scale = max(rect.width / max(box.width, 1), rect.height / max(box.height, 1))
            let drawW = box.width * scale
            let drawH = box.height * scale
            ctx.clip(to: rect)
            ctx.translateBy(x: rect.minX + (rect.width - drawW) / 2, y: rect.minY + (rect.height - drawH) / 2)
            ctx.scaleBy(x: scale, y: scale)
            ctx.translateBy(x: -box.minX, y: -box.minY)
            ctx.drawPDFPage(page)
        } else if let nsImg = NSImage(data: data),
                  let cgImg = nsImg.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let scale = max(rect.width / CGFloat(cgImg.width), rect.height / CGFloat(cgImg.height))
            let drawW = CGFloat(cgImg.width) * scale
            let drawH = CGFloat(cgImg.height) * scale
            ctx.clip(to: rect)
            let dest = CGRect(x: rect.minX + (rect.width - drawW) / 2, y: rect.minY + (rect.height - drawH) / 2, width: drawW, height: drawH)
            ctx.draw(cgImg, in: dest)
        }
        ctx.restoreGState()
    }

    private static func drawGraphic(data: Data, in ctx: CGContext, rect: CGRect) {
        if data.starts(with: Data("%PDF".utf8)),
           let provider = CGDataProvider(data: data as CFData),
           let pdfDoc = CGPDFDocument(provider),
           let page = pdfDoc.page(at: 1) {
            let box = page.getBoxRect(.mediaBox)
            let scale = min(rect.width / max(box.width, 1), rect.height / max(box.height, 1))
            let drawW = box.width * scale
            let drawH = box.height * scale
            ctx.saveGState()
            ctx.translateBy(x: rect.minX + (rect.width - drawW) / 2, y: rect.minY + (rect.height - drawH) / 2)
            ctx.scaleBy(x: scale, y: scale)
            ctx.translateBy(x: -box.minX, y: -box.minY)
            ctx.drawPDFPage(page)
            ctx.restoreGState()
            return
        }
        if let nsImg = NSImage(data: data),
           let cgImg = nsImg.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let scale = min(rect.width / CGFloat(cgImg.width), rect.height / CGFloat(cgImg.height))
            let drawW = CGFloat(cgImg.width) * scale
            let drawH = CGFloat(cgImg.height) * scale
            let dest = CGRect(x: rect.minX + (rect.width - drawW) / 2, y: rect.minY + (rect.height - drawH) / 2, width: drawW, height: drawH)
            ctx.draw(cgImg, in: dest)
        }
    }

    @discardableResult
    private static func drawCenteredText(
        _ text: String,
        font: NSFont,
        color: NSColor,
        kern: CGFloat,
        x: CGFloat,
        topY: CGFloat,
        width: CGFloat,
        in ctx: CGContext,
        pageH: CGFloat
    ) -> CGFloat {
        let pStyle = NSMutableParagraphStyle()
        pStyle.alignment = .center
        pStyle.lineSpacing = 2.5
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .kern: kern,
            .paragraphStyle: pStyle
        ]
        let astr = NSAttributedString(string: text, attributes: attrs)
        let fs = CTFramesetterCreateWithAttributedString(astr)
        let fit = CTFramesetterSuggestFrameSizeWithConstraints(fs, CFRange(location: 0, length: astr.length), nil, CGSize(width: max(width, 1), height: 1200), nil)
        let h = max(ceil(fit.height), ceil(font.pointSize * 1.25))
        let rect = CGRect(x: x, y: pageH - topY - h, width: max(width, 1), height: h + 2)
        let path = CGPath(rect: rect, transform: nil)
        let frame = CTFramesetterCreateFrame(fs, CFRange(location: 0, length: 0), path, nil)
        CTFrameDraw(frame, ctx)
        return h
    }

    @discardableResult
    private static func drawLabelValueCentered(
        label: String,
        value: String,
        labelFont: NSFont,
        valueFont: NSFont,
        labelColor: NSColor,
        valueColor: NSColor,
        x: CGFloat,
        topY: CGFloat,
        width: CGFloat,
        in ctx: CGContext,
        pageH: CGFloat
    ) -> CGFloat {
        let pStyle = NSMutableParagraphStyle()
        pStyle.alignment = .center
        let result = NSMutableAttributedString()
        result.append(NSAttributedString(string: "\(label) ", attributes: [.font: labelFont, .foregroundColor: labelColor, .paragraphStyle: pStyle]))
        result.append(NSAttributedString(string: value, attributes: [.font: valueFont, .foregroundColor: valueColor, .paragraphStyle: pStyle]))
        let fs = CTFramesetterCreateWithAttributedString(result)
        let fit = CTFramesetterSuggestFrameSizeWithConstraints(fs, CFRange(location: 0, length: result.length), nil, CGSize(width: max(width, 1), height: 400), nil)
        let h = max(ceil(fit.height), ceil(valueFont.pointSize * 1.3))
        let rect = CGRect(x: x, y: pageH - topY - h, width: max(width, 1), height: h + 2)
        let path = CGPath(rect: rect, transform: nil)
        let frame = CTFramesetterCreateFrame(fs, CFRange(location: 0, length: 0), path, nil)
        CTFrameDraw(frame, ctx)
        return h
    }

    @discardableResult
    private static func drawSingleLine(
        _ text: String,
        font: NSFont,
        color: NSColor,
        x: CGFloat,
        topY: CGFloat,
        width: CGFloat,
        align: NSTextAlignment,
        in ctx: CGContext,
        pageH: CGFloat
    ) -> CGFloat {
        let pStyle = NSMutableParagraphStyle()
        pStyle.alignment = align
        let astr = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: pStyle])
        let fs = CTFramesetterCreateWithAttributedString(astr)
        let fit = CTFramesetterSuggestFrameSizeWithConstraints(fs, CFRange(location: 0, length: astr.length), nil, CGSize(width: max(width, 1), height: 200), nil)
        let h = max(ceil(fit.height), ceil(font.pointSize * 1.25))
        let rect = CGRect(x: x, y: pageH - topY - h, width: max(width, 1), height: h + 2)
        let path = CGPath(rect: rect, transform: nil)
        let frame = CTFramesetterCreateFrame(fs, CFRange(location: 0, length: 0), path, nil)
        CTFrameDraw(frame, ctx)
        return h
    }

    private static func measureMultiline(_ text: String, font: NSFont, width: CGFloat) -> CGFloat {
        let pStyle = NSMutableParagraphStyle()
        pStyle.alignment = .center
        pStyle.lineSpacing = 2.5
        let astr = NSAttributedString(string: text, attributes: [.font: font, .paragraphStyle: pStyle])
        let fs = CTFramesetterCreateWithAttributedString(astr)
        let fit = CTFramesetterSuggestFrameSizeWithConstraints(fs, CFRange(location: 0, length: astr.length), nil, CGSize(width: max(width, 1), height: 800), nil)
        return ceil(fit.height)
    }

    private static func makeFont(family: String, size: CGFloat, bold: Bool) -> NSFont {
        if let custom = NSFont(name: bold ? "\(family)-Bold" : family, size: size) {
            return custom
        }
        if let font = NSFontManager.shared.font(withFamily: family, traits: bold ? .boldFontMask : [], weight: bold ? 9 : 5, size: size) {
            return font
        }
        return NSFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
    }

    private static func nsColor(hex: String) -> NSColor {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = CGFloat((int >> 16) & 0xFF) / 255.0
        let g = CGFloat((int >> 8) & 0xFF) / 255.0
        let b = CGFloat(int & 0xFF) / 255.0
        return NSColor(calibratedRed: r, green: g, blue: b, alpha: 1.0)
    }
}

private struct VoucherLocalizedLabels {
    let forRecipient: String
    let fromBuyer: String
    let codePrefix: String
    let validUntil: String
    let issuedOn: String

    static func forLanguage(_ language: DocumentLanguage) -> VoucherLocalizedLabels {
        switch language {
        case .fr:
            return VoucherLocalizedLabels(
                forRecipient: "Pour :",
                fromBuyer: "Offert par :",
                codePrefix: "Code :",
                validUntil: "Valable jusqu’au",
                issuedOn: "Émis le"
            )
        case .en:
            return VoucherLocalizedLabels(
                forRecipient: "For:",
                fromBuyer: "From:",
                codePrefix: "Code:",
                validUntil: "Valid until",
                issuedOn: "Issued on"
            )
        case .de:
            return VoucherLocalizedLabels(
                forRecipient: "Für:",
                fromBuyer: "Geschenkt von:",
                codePrefix: "Code:",
                validUntil: "Gültig bis",
                issuedOn: "Ausgestellt am"
            )
        }
    }
}

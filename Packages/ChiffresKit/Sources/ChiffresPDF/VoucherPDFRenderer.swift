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

        // Compute card rect on the PDF page
        let rawMargin = layout.marginMm <= 0 ? 0 : mm(layout.marginMm)
        let cardRect: CGRect
        switch layout.pageFormat {
        case .a4Portrait:
            // Center a crisp landscape gift card (1.65:1) on the A4 sheet for clean printing & cutting
            let m = max(rawMargin, mm(12))
            let cw = max(200, pageW - m * 2)
            let ch = min(pageH - m * 2, cw / 1.65)
            let cx = (pageW - cw) / 2
            let cy = (pageH - ch) / 2
            cardRect = CGRect(x: cx, y: cy, width: cw, height: ch)
        case .a5Landscape:
            let m = rawMargin
            cardRect = mediaBox.insetBy(dx: m, dy: m)
        case .a6Landscape, .dlLandscape:
            let m = rawMargin * 0.72
            cardRect = mediaBox.insetBy(dx: m, dy: m)
        }

        let cardW = cardRect.width
        let cardH = cardRect.height
        let cornerRadius: CGFloat = (rawMargin > 0 || layout.pageFormat == .a4Portrait)
            ? min(cardW, cardH) * 0.068
            : 0

        // Scale typography relative to an A5 reference card (~550 x 374 pt)
        let scale = min(cardW / 550.0, cardH / 374.0)

        let padX = cardW * 0.068
        let padY = cardH * 0.105
        let innerLeft = cardRect.minX + padX
        let innerRight = cardRect.maxX - padX
        let innerW = max(120, innerRight - innerLeft)
        let cardTop = cardRect.maxY
        let cardBottom = cardRect.minY

        let lang = input.voucher.language
        let labels = VoucherLocalizedLabels.forLanguage(lang)
        let v = input.voucher

        // Fonts
        let eyebrowFont = makeFont(family: "Helvetica Neue", size: max(8.0, 11.5 * scale), bold: false)
        let brandTitleFont = makeFont(family: layout.fontFamily, size: max(15.0, 26.0 * scale), bold: false)
        let brandSubFont = makeFont(family: "Helvetica Neue", size: max(6.2, 7.4 * scale), bold: false)
        let heroBaseSize = max(18.0, CGFloat(layout.titleFontSizePt) * scale)
        let heroAmountFont = makeFont(family: layout.fontFamily, size: heroBaseSize, bold: true)
        let heroServiceSubFont = makeFont(family: "Helvetica Neue", size: max(9.0, 12.5 * scale), bold: false)
        let recipientFont = makeFont(family: "Helvetica Neue", size: max(10.0, CGFloat(layout.bodyFontSizePt) * 1.32 * scale), bold: true)
        let buyerFont = makeFont(family: "Helvetica Neue", size: max(7.8, 9.2 * scale), bold: false)
        let addressFont = makeFont(family: "Helvetica Neue", size: max(6.5, 8.2 * scale), bold: false)
        let noteFont = makeFont(family: "Helvetica Neue", size: max(6.5, 7.8 * scale), bold: false)
        let codeFont = makeFont(family: "Menlo", size: max(6.8, 8.0 * scale), bold: false)
        let validFont = makeFont(family: "Helvetica Neue", size: max(6.4, 7.4 * scale), bold: false)

        ctx.beginPDFPage(nil)

        // 1. Crisp white outer page background
        ctx.saveGState()
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fill(mediaBox)
        ctx.restoreGState()

        // 2. Clip to rounded card & fill card background
        ctx.saveGState()
        let cardPath = CGPath(roundedRect: cardRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
        ctx.addPath(cardPath)
        ctx.clip()

        ctx.setFillColor(bgColor.cgColor)
        ctx.fill(cardRect)

        // 3. Optional full-bleed background image inside card
        if let bgImgData = input.backgroundImageData {
            drawBackgroundGraphic(
                data: bgImgData,
                opacity: CGFloat(max(0.02, min(1.0, layout.backgroundImageOpacity))),
                in: ctx,
                rect: cardRect
            )
        }

        // 4. Subtle translucent geometric circles (matching modern gift card aesthetic)
        drawAmbientCircles(in: ctx, cardRect: cardRect, accentColor: accentColor)

        // 5. Optional decorative border inside card
        drawBorder(
            style: layout.borderStyle,
            inset: max(8, 12 * scale),
            cornerRadius: max(0, cornerRadius - 6),
            accentColor: accentColor.withAlphaComponent(0.65).cgColor,
            in: ctx,
            cardRect: cardRect
        )

        // 6. Zone 1 — Top-Left Brand / Logo
        let topZoneTop = cardTop - padY
        if layout.showLogo, let logoData = input.logoData {
            let maxLogoH = max(24, mm(layout.logoSizeMm) * scale * 1.15)
            let maxLogoW = innerW * 0.44
            let logoRect = CGRect(
                x: innerLeft,
                y: topZoneTop - maxLogoH,
                width: maxLogoW,
                height: maxLogoH
            )
            drawGraphicTopLeft(
                data: logoData,
                tintColor: layout.renderLogoInLightColor ? textColor : nil,
                in: ctx,
                rect: logoRect
            )
        } else {
            let brandTitle = layout.brandTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? input.profile.displayName
                : layout.brandTitle
            var brandTopY = topZoneTop
            if !brandTitle.isEmpty {
                let h = drawText(
                    brandTitle,
                    font: brandTitleFont,
                    color: textColor,
                    kern: 0.3,
                    align: .left,
                    x: innerLeft,
                    cgTopY: brandTopY,
                    width: innerW * 0.52,
                    in: ctx
                )
                brandTopY -= (h + 2 * scale)
            }
            let subtitle = layout.brandSubtitle.trimmingCharacters(in: .whitespacesAndNewlines)
            if !subtitle.isEmpty {
                _ = drawText(
                    subtitle.uppercased(),
                    font: brandSubFont,
                    color: textColor.withAlphaComponent(0.82),
                    kern: 1.4 * scale,
                    align: .left,
                    x: innerLeft,
                    cgTopY: brandTopY,
                    width: innerW * 0.52,
                    in: ctx
                )
            }
        }

        // 7. Zone 2 — Middle-Right Hero (Eyebrow + Amount or Service)
        let heroW = innerW * 0.68
        let heroX = innerRight - heroW
        var heroTopY = cardTop - cardH * 0.34

        let eyebrow = layout.eyebrow(for: lang).trimmingCharacters(in: .whitespacesAndNewlines)
        if !eyebrow.isEmpty {
            let h = drawText(
                eyebrow.uppercased(),
                font: eyebrowFont,
                color: mutedColor,
                kern: 2.2 * scale,
                align: .right,
                x: heroX,
                cgTopY: heroTopY,
                width: heroW,
                in: ctx
            )
            heroTopY -= (h + 6 * scale)
        }

        if v.voucherType == .service && !v.serviceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let serviceText = v.serviceName.trimmingCharacters(in: .whitespacesAndNewlines)
            let serviceSize: CGFloat = serviceText.count > 26
                ? min(heroBaseSize, 20.0 * scale)
                : min(heroBaseSize, 27.0 * scale)
            let heroServiceFont = makeFont(family: layout.fontFamily, size: max(14.0, serviceSize), bold: true)
            let h = drawText(
                serviceText,
                font: heroServiceFont,
                color: textColor,
                kern: 0.2,
                align: .right,
                x: heroX,
                cgTopY: heroTopY,
                width: heroW,
                in: ctx
            )
            heroTopY -= (h + 5 * scale)

            if layout.showValueAmount && v.voucherValueDecimal > 0 {
                let valStr = SwissFormat.amount(v.voucherValueDecimal, currency: v.currencyCode)
                _ = drawText(
                    valStr,
                    font: heroServiceSubFont,
                    color: mutedColor,
                    kern: 0.6,
                    align: .right,
                    x: heroX,
                    cgTopY: heroTopY,
                    width: heroW,
                    in: ctx
                )
            }
        } else {
            let valStr = SwissFormat.amount(v.voucherValueDecimal, currency: v.currencyCode)
            _ = drawText(
                valStr,
                font: heroAmountFont,
                color: textColor,
                kern: 0.4,
                align: .right,
                x: heroX,
                cgTopY: heroTopY,
                width: heroW,
                in: ctx
            )
        }

        // 8. Zone 4 — Bottom-Right Metadata (Subtle Code & Validity Date)
        let hasRightMeta = layout.showVoucherCode || layout.showValidityDate
        let rightMetaW = innerW * 0.36
        let rightMetaX = innerRight - rightMetaW
        var rightBottomY = cardBottom + padY

        if layout.showValidityDate {
            let validText: String
            if let validUntil = v.validUntil {
                validText = "\(labels.validUntil) \(SwissFormat.date(validUntil))"
            } else {
                validText = "\(labels.issuedOn) \(SwissFormat.date(v.purchaseDate))"
            }
            let h = measureText(validText, font: validFont, kern: 0.3, width: rightMetaW, align: .right)
            _ = drawText(
                validText,
                font: validFont,
                color: mutedColor.withAlphaComponent(0.85),
                kern: 0.3,
                align: .right,
                x: rightMetaX,
                cgTopY: rightBottomY + h,
                width: rightMetaW,
                in: ctx
            )
            rightBottomY += h + 2.5 * scale
        }

        if layout.showVoucherCode {
            let codeDisplay = v.code.isEmpty ? (v.stripePaymentIntentId ?? "—") : v.code
            let h = measureText(codeDisplay, font: codeFont, kern: 0.4, width: rightMetaW, align: .right)
            _ = drawText(
                codeDisplay,
                font: codeFont,
                color: mutedColor,
                kern: 0.4,
                align: .right,
                x: rightMetaX,
                cgTopY: rightBottomY + h,
                width: rightMetaW,
                in: ctx
            )
        }

        // 9. Zone 3 — Bottom-Left (Studio Address, Optional Note, Optional Buyer, Recipient)
        let leftMetaW = hasRightMeta ? innerW * 0.62 : innerW
        var leftBottomY = cardBottom + padY

        let contactText = resolveContactLine(layout: layout, profile: input.profile)
        if !contactText.isEmpty {
            let upperContact = contactText.uppercased()
            let h = measureText(upperContact, font: addressFont, kern: 1.2 * scale, width: leftMetaW, align: .left)
            _ = drawText(
                upperContact,
                font: addressFont,
                color: mutedColor,
                kern: 1.2 * scale,
                align: .left,
                x: innerLeft,
                cgTopY: leftBottomY + h,
                width: leftMetaW,
                in: ctx
            )
            leftBottomY += h + 4 * scale
        }

        let footerNote = layout.footerNote(for: lang).trimmingCharacters(in: .whitespacesAndNewlines)
        if !footerNote.isEmpty {
            let h = measureText(footerNote, font: noteFont, kern: 0.1, width: leftMetaW, align: .left)
            _ = drawText(
                footerNote,
                font: noteFont,
                color: mutedColor.withAlphaComponent(0.85),
                kern: 0.1,
                align: .left,
                x: innerLeft,
                cgTopY: leftBottomY + h,
                width: leftMetaW,
                in: ctx
            )
            leftBottomY += h + 5 * scale
        }

        if layout.showBuyer && !v.buyerName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let buyerLine = "\(labels.fromBuyer) \(v.buyerName.trimmingCharacters(in: .whitespacesAndNewlines))"
            let h = measureText(buyerLine, font: buyerFont, kern: 0.1, width: leftMetaW, align: .left)
            _ = drawText(
                buyerLine,
                font: buyerFont,
                color: mutedColor,
                kern: 0.1,
                align: .left,
                x: innerLeft,
                cgTopY: leftBottomY + h,
                width: leftMetaW,
                in: ctx
            )
            leftBottomY += h + 3 * scale
        }

        if layout.showRecipient {
            let recipName = v.recipientName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "________________________"
                : v.recipientName.trimmingCharacters(in: .whitespacesAndNewlines)
            let recipLine = "\(labels.forRecipient) \(recipName)"
            let h = measureText(recipLine, font: recipientFont, kern: 0.1, width: leftMetaW, align: .left)
            let gapAboveFooter: CGFloat = contactText.isEmpty ? 0 : 8 * scale
            _ = drawText(
                recipLine,
                font: recipientFont,
                color: textColor.withAlphaComponent(0.92),
                kern: 0.1,
                align: .left,
                x: innerLeft,
                cgTopY: leftBottomY + gapAboveFooter + h,
                width: leftMetaW,
                in: ctx
            )
        }

        ctx.restoreGState()

        ctx.endPDFPage()
        ctx.closePDF()
        return pdfData as Data
    }

    // MARK: - Ambient Circles & Border

    private static func drawAmbientCircles(in ctx: CGContext, cardRect: CGRect, accentColor: NSColor) {
        let cardW = cardRect.width
        let cardH = cardRect.height

        ctx.saveGState()

        // Top-left subtle translucent circle behind the brand/logo
        let tlRadius = cardH * 0.31
        let tlCenter = CGPoint(
            x: cardRect.minX + cardW * 0.08,
            y: cardRect.maxY - cardH * 0.08
        )
        ctx.setFillColor(accentColor.withAlphaComponent(0.28).cgColor)
        ctx.fillEllipse(in: CGRect(
            x: tlCenter.x - tlRadius,
            y: tlCenter.y - tlRadius,
            width: tlRadius * 2,
            height: tlRadius * 2
        ))

        // Bottom-right slightly larger, softer translucent circle
        let brRadius = cardH * 0.37
        let brCenter = CGPoint(
            x: cardRect.maxX - cardW * 0.11,
            y: cardRect.minY + cardH * 0.14
        )
        ctx.setFillColor(accentColor.withAlphaComponent(0.18).cgColor)
        ctx.fillEllipse(in: CGRect(
            x: brCenter.x - brRadius,
            y: brCenter.y - brRadius,
            width: brRadius * 2,
            height: brRadius * 2
        ))

        ctx.restoreGState()
    }

    private static func drawBorder(
        style: VoucherBorderStyle,
        inset: CGFloat,
        cornerRadius: CGFloat,
        accentColor: CGColor,
        in ctx: CGContext,
        cardRect: CGRect
    ) {
        ctx.saveGState()
        switch style {
        case .none:
            break
        case .thinFrame:
            let r = cardRect.insetBy(dx: inset, dy: inset)
            let path = CGPath(roundedRect: r, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
            ctx.setStrokeColor(accentColor)
            ctx.setLineWidth(0.85)
            ctx.addPath(path)
            ctx.strokePath()
        case .doubleFrame:
            let r1 = cardRect.insetBy(dx: inset, dy: inset)
            let p1 = CGPath(roundedRect: r1, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
            ctx.setStrokeColor(accentColor)
            ctx.setLineWidth(1.0)
            ctx.addPath(p1)
            ctx.strokePath()

            let r2 = cardRect.insetBy(dx: inset + 4, dy: inset + 4)
            let p2 = CGPath(roundedRect: r2, cornerWidth: max(0, cornerRadius - 3), cornerHeight: max(0, cornerRadius - 3), transform: nil)
            ctx.setLineWidth(0.45)
            ctx.addPath(p2)
            ctx.strokePath()
        case .accentBarTop:
            ctx.setFillColor(accentColor)
            ctx.fill(CGRect(x: cardRect.minX, y: cardRect.maxY - 10, width: cardRect.width, height: 10))
        case .accentBarLeft:
            ctx.setFillColor(accentColor)
            ctx.fill(CGRect(x: cardRect.minX, y: cardRect.minY, width: 12, height: cardRect.height))
        }
        ctx.restoreGState()
    }

    // MARK: - Helpers

    private static func resolveContactLine(layout: VoucherLayoutConfig, profile: BusinessProfile) -> String {
        let override = layout.footerContactOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        if !override.isEmpty { return override }

        let brand = layout.brandTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? profile.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
            : layout.brandTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let cityLine = [profile.zip, profile.city]
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        let addressParts = [brand, profile.address.trimmingCharacters(in: .whitespaces), cityLine]
            .filter { !$0.isEmpty }
        if !addressParts.isEmpty {
            return addressParts.joined(separator: " · ")
        }
        return [profile.phone, profile.email, profile.website]
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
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

    /// Draws a logo top-left aligned inside `rect`. If `tintColor` is non-nil, renders a crisp high-res monochrome tinted version so dark logos stay legible on dark cards.
    private static func drawGraphicTopLeft(data: Data, tintColor: NSColor?, in ctx: CGContext, rect: CGRect) {
        if data.starts(with: Data("%PDF".utf8)),
           let provider = CGDataProvider(data: data as CFData),
           let pdfDoc = CGPDFDocument(provider),
           let page = pdfDoc.page(at: 1) {
            let box = page.getBoxRect(.mediaBox)
            let scale = min(rect.width / max(box.width, 1), rect.height / max(box.height, 1))
            let drawW = box.width * scale
            let drawH = box.height * scale
            let dest = CGRect(x: rect.minX, y: rect.maxY - drawH, width: drawW, height: drawH)

            if let tint = tintColor, let tinted = renderTintedPDFPage(page, targetSize: dest.size, tint: tint) {
                ctx.draw(tinted, in: dest)
                return
            }

            ctx.saveGState()
            ctx.translateBy(x: dest.minX, y: dest.minY)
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
            let dest = CGRect(x: rect.minX, y: rect.maxY - drawH, width: drawW, height: drawH)

            if let tint = tintColor, let tinted = renderTintedCGImage(cgImg, targetSize: dest.size, tint: tint) {
                ctx.draw(tinted, in: dest)
                return
            }
            ctx.draw(cgImg, in: dest)
        }
    }

    private static func renderTintedPDFPage(_ page: CGPDFPage, targetSize: CGSize, tint: NSColor) -> CGImage? {
        let pxScale: CGFloat = 4.0
        let w = max(1, Int(ceil(targetSize.width * pxScale)))
        let h = max(1, Int(ceil(targetSize.height * pxScale)))
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let bmp = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        let box = page.getBoxRect(.mediaBox)
        let s = min(CGFloat(w) / max(box.width, 1), CGFloat(h) / max(box.height, 1))
        bmp.saveGState()
        bmp.scaleBy(x: s, y: s)
        bmp.translateBy(x: -box.minX, y: -box.minY)
        bmp.drawPDFPage(page)
        bmp.restoreGState()

        bmp.setBlendMode(.sourceIn)
        bmp.setFillColor(tint.cgColor)
        bmp.fill(CGRect(x: 0, y: 0, width: w, height: h))
        return bmp.makeImage()
    }

    private static func renderTintedCGImage(_ image: CGImage, targetSize: CGSize, tint: NSColor) -> CGImage? {
        let pxScale: CGFloat = 4.0
        let w = max(1, Int(ceil(targetSize.width * pxScale)))
        let h = max(1, Int(ceil(targetSize.height * pxScale)))
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let bmp = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        let fullRect = CGRect(x: 0, y: 0, width: w, height: h)
        bmp.draw(image, in: fullRect)
        bmp.setBlendMode(.sourceIn)
        bmp.setFillColor(tint.cgColor)
        bmp.fill(fullRect)
        return bmp.makeImage()
    }

    @discardableResult
    private static func drawText(
        _ text: String,
        font: NSFont,
        color: NSColor,
        kern: CGFloat,
        align: NSTextAlignment,
        x: CGFloat,
        cgTopY: CGFloat,
        width: CGFloat,
        in ctx: CGContext
    ) -> CGFloat {
        let pStyle = NSMutableParagraphStyle()
        pStyle.alignment = align
        pStyle.lineSpacing = 2.0
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .kern: kern,
            .paragraphStyle: pStyle
        ]
        let astr = NSAttributedString(string: text, attributes: attrs)
        let fs = CTFramesetterCreateWithAttributedString(astr)
        let fit = CTFramesetterSuggestFrameSizeWithConstraints(
            fs,
            CFRange(location: 0, length: astr.length),
            nil,
            CGSize(width: max(width, 1), height: 800),
            nil
        )
        let h = max(ceil(fit.height), ceil(font.pointSize * 1.2))
        let rect = CGRect(x: x, y: cgTopY - h, width: max(width, 1), height: h + 2)
        let path = CGPath(rect: rect, transform: nil)
        let frame = CTFramesetterCreateFrame(fs, CFRange(location: 0, length: 0), path, nil)
        CTFrameDraw(frame, ctx)
        return h
    }

    private static func measureText(
        _ text: String,
        font: NSFont,
        kern: CGFloat,
        width: CGFloat,
        align: NSTextAlignment
    ) -> CGFloat {
        let pStyle = NSMutableParagraphStyle()
        pStyle.alignment = align
        pStyle.lineSpacing = 2.0
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .kern: kern,
            .paragraphStyle: pStyle
        ]
        let astr = NSAttributedString(string: text, attributes: attrs)
        let fs = CTFramesetterCreateWithAttributedString(astr)
        let fit = CTFramesetterSuggestFrameSizeWithConstraints(
            fs,
            CFRange(location: 0, length: astr.length),
            nil,
            CGSize(width: max(width, 1), height: 800),
            nil
        )
        return max(ceil(fit.height), ceil(font.pointSize * 1.2))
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
    let validUntil: String
    let issuedOn: String

    static func forLanguage(_ language: DocumentLanguage) -> VoucherLocalizedLabels {
        switch language {
        case .fr:
            return VoucherLocalizedLabels(
                forRecipient: "Pour",
                fromBuyer: "Offert par",
                validUntil: "Valable jusqu’au",
                issuedOn: "Émis le"
            )
        case .en:
            return VoucherLocalizedLabels(
                forRecipient: "For",
                fromBuyer: "From",
                validUntil: "Valid until",
                issuedOn: "Issued on"
            )
        case .de:
            return VoucherLocalizedLabels(
                forRecipient: "Für",
                fromBuyer: "Geschenkt von",
                validUntil: "Gültig bis",
                issuedOn: "Ausgestellt am"
            )
        }
    }
}

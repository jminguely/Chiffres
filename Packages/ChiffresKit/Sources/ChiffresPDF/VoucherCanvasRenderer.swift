import Foundation
import CoreGraphics
import CoreText
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif
import ChiffresCore

/// Renders a `VoucherRenderContext` using a free-form `LayoutCanvas` with full z-order block placement,
/// card surface styling, decorative borders, and dynamic voucher variables.
enum VoucherCanvasRenderer {
    private static let ptPerMm: CGFloat = 72.0 / 25.4
    private static func mm(_ value: Double) -> CGFloat { CGFloat(value) * ptPerMm }

    static func renderPDFData(context input: VoucherRenderContext, canvas: LayoutCanvas) -> Data {
        let pageW = CGFloat(canvas.pageWidthPt)
        let pageH = CGFloat(canvas.pageHeightPt)
        var mediaBox = CGRect(x: 0, y: 0, width: pageW, height: pageH)

        let pdfData = NSMutableData()
        guard let consumer = CGDataConsumer(data: pdfData as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil)
        else { return Data() }

        let v = input.voucher
        let lang = v.language
        let accentColor = PlatformGraphics.color(hex: canvas.defaultAccentColorHex)
        let cardBgHex = canvas.cardBackgroundColorHex ?? canvas.pageBackgroundColorHex
        let cardBgColor = PlatformGraphics.color(hex: cardBgHex)

        ctx.beginPDFPage(nil)

        // 1. Outer page background
        ctx.saveGState()
        ctx.setFillColor(PlatformGraphics.color(hex: canvas.pageBackgroundColorHex).cgColor)
        ctx.fill(mediaBox)
        ctx.restoreGState()

        // 2. Optional rounded card surface
        let cardRect: CGRect
        if let insetMm = canvas.cardInsetMm {
            let insetPt = mm(max(0, insetMm))
            if pageH > pageW * 1.15 {
                // Portrait sheet (e.g. A4 printable) -> centered 1.65:1 landscape card
                let m = max(insetPt, mm(12))
                let cw = max(200, pageW - m * 2)
                let ch = min(pageH - m * 2, cw / 1.65)
                cardRect = CGRect(x: (pageW - cw) / 2, y: (pageH - ch) / 2, width: cw, height: ch)
            } else {
                cardRect = mediaBox.insetBy(dx: insetPt, dy: insetPt)
            }
        } else {
            cardRect = mediaBox
        }

        let cornerR = mm(canvas.cardCornerRadiusMm ?? 0)
        ctx.saveGState()
        let cardPath = cornerR > 0.5
            ? CGPath(roundedRect: cardRect, cornerWidth: cornerR, cornerHeight: cornerR, transform: nil)
            : CGPath(rect: cardRect, transform: nil)
        ctx.addPath(cardPath)
        ctx.clip()

        ctx.setFillColor(cardBgColor.cgColor)
        ctx.fill(cardRect)

        // 3. Optional background image
        let bgData: Data?
        if let bgRel = canvas.backgroundImageRelPath, let loaded = input.assetLoader?(bgRel) {
            bgData = loaded
        } else {
            bgData = input.backgroundImageData
        }
        if let bgData {
            CanvasPDFEngine.drawGraphic(
                data: bgData,
                tintColor: nil,
                contentMode: .fill,
                opacity: canvas.backgroundImageOpacity,
                fallbackLetter: nil,
                in: ctx,
                rect: cardRect
            )
        }

        // 4. Optional subtle ambient circles
        if canvas.showAmbientCircles {
            drawAmbientCircles(in: ctx, cardRect: cardRect, accentColor: accentColor)
        }

        // 5. Optional decorative border
        if let borderStyle = canvas.decorativeBorderStyle, borderStyle != .none {
            drawDecorativeBorder(
                style: borderStyle,
                inset: mm(4),
                cornerRadius: max(0, cornerR - 6),
                accentColor: accentColor.withAlphaComponent(0.65).cgColor,
                in: ctx,
                cardRect: cardRect
            )
        }
        ctx.restoreGState()

        // 6. Dynamic tokens for custom text blocks
        let tokens = buildTokens(input: input)

        // 7. Render all visible canvas blocks in z-order
        for block in canvas.blocks where block.isVisible {
            let rect = CanvasPDFEngine.cgRect(for: block, pageHeightPt: pageH)
            let inner = CanvasPDFEngine.innerRect(for: rect, style: block.boxStyle)

            if block.kind != .shapeRect && block.kind != .dividerLine {
                CanvasPDFEngine.drawBoxStyle(block.boxStyle, in: rect, ctx: ctx)
            }

            switch block.kind {
            case .logo:
                let cfg = block.logoConfig ?? LogoBlockConfig()
                let data = cfg.assetRelPath.flatMap { input.assetLoader?($0) } ?? input.logoData
                let tint = cfg.renderInLightColor ? PlatformGraphics.color(hex: canvas.defaultTextColorHex) : nil
                CanvasPDFEngine.drawGraphic(
                    data: data,
                    tintColor: tint,
                    contentMode: cfg.contentMode,
                    opacity: block.boxStyle.opacity,
                    fallbackLetter: nil,
                    in: ctx,
                    rect: inner
                )

            case .voucherBrandTitle:
                let cfg = block.voucherBrandConfig ?? VoucherBrandBlockConfig()
                let title = cfg.brandTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? input.profile.displayName
                    : cfg.brandTitle
                var yTop = inner.maxY
                if !title.isEmpty {
                    let h = CanvasPDFEngine.drawStyledText(
                        title,
                        typography: block.typography,
                        canvas: canvas,
                        in: CGRect(x: inner.minX, y: inner.minY, width: inner.width, height: max(1, yTop - inner.minY)),
                        ctx: ctx,
                        opacity: block.boxStyle.opacity
                    )
                    yTop -= (h + 2)
                }
                let sub = cfg.brandSubtitle.trimmingCharacters(in: .whitespacesAndNewlines)
                if !sub.isEmpty && yTop > inner.minY + 4 {
                    var subTypo = block.typography
                    subTypo.fontFamily = "Helvetica Neue"
                    subTypo.fontSizePt = 7.5
                    subTypo.fontWeight = .regular
                    subTypo.textTransform = .uppercase
                    subTypo.letterSpacingPt = 1.4
                    CanvasPDFEngine.drawStyledText(
                        sub,
                        typography: subTypo,
                        canvas: canvas,
                        in: CGRect(x: inner.minX, y: inner.minY, width: inner.width, height: max(1, yTop - inner.minY)),
                        ctx: ctx,
                        opacity: block.boxStyle.opacity * 0.82
                    )
                }

            case .voucherHero:
                let cfg = block.voucherHeroConfig ?? VoucherHeroBlockConfig()
                var yTop = inner.maxY
                let eyebrow = cfg.eyebrow(for: lang).trimmingCharacters(in: .whitespacesAndNewlines)
                if !eyebrow.isEmpty {
                    var ebTypo = block.typography
                    ebTypo.fontFamily = "Helvetica Neue"
                    ebTypo.fontSizePt = 10.5
                    ebTypo.fontWeight = .regular
                    ebTypo.textTransform = .uppercase
                    ebTypo.letterSpacingPt = 2.0
                    ebTypo.textColorHex = canvas.defaultMutedColorHex
                    let h = CanvasPDFEngine.drawStyledText(
                        eyebrow,
                        typography: ebTypo,
                        canvas: canvas,
                        in: CGRect(x: inner.minX, y: inner.minY, width: inner.width, height: max(1, yTop - inner.minY)),
                        ctx: ctx,
                        opacity: block.boxStyle.opacity
                    )
                    yTop -= (h + 5)
                }

                if v.voucherType == .service && !v.serviceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let baseSize = block.typography.fontSizePt ?? canvas.defaultFontSizePt
                    let effectiveSize: Double = v.serviceName.count > 22
                        ? min(baseSize, 20)
                        : (v.serviceName.count > 14 ? min(baseSize, 25) : baseSize)
                    let h = CanvasPDFEngine.drawStyledText(
                        v.serviceName,
                        typography: block.typography,
                        canvas: canvas,
                        in: CGRect(x: inner.minX, y: inner.minY, width: inner.width, height: max(1, yTop - inner.minY)),
                        ctx: ctx,
                        opacity: block.boxStyle.opacity,
                        overrideSizePt: effectiveSize
                    )
                    yTop -= (h + 4)
                    if cfg.showValueAmountOnService && v.voucherValueDecimal > 0 && yTop > inner.minY + 4 {
                        var valTypo = block.typography
                        valTypo.fontFamily = "Helvetica Neue"
                        valTypo.fontSizePt = 12
                        valTypo.fontWeight = .regular
                        valTypo.textColorHex = canvas.defaultMutedColorHex
                        CanvasPDFEngine.drawStyledText(
                            SwissFormat.amount(v.voucherValueDecimal, currency: v.currencyCode),
                            typography: valTypo,
                            canvas: canvas,
                            in: CGRect(x: inner.minX, y: inner.minY, width: inner.width, height: max(1, yTop - inner.minY)),
                            ctx: ctx,
                            opacity: block.boxStyle.opacity
                        )
                    }
                } else {
                    CanvasPDFEngine.drawStyledText(
                        SwissFormat.amount(v.voucherValueDecimal, currency: v.currencyCode),
                        typography: block.typography,
                        canvas: canvas,
                        in: CGRect(x: inner.minX, y: inner.minY, width: inner.width, height: max(1, yTop - inner.minY)),
                        ctx: ctx,
                        opacity: block.boxStyle.opacity
                    )
                }

            case .voucherRecipient:
                let cfg = block.voucherRecipientConfig ?? VoucherRecipientBlockConfig()
                var lines: [String] = []
                let forPrefix: String = switch lang { case .fr: "Pour :"; case .en: "For:"; case .de: "Für:" }
                let byPrefix: String = switch lang { case .fr: "Offert par :"; case .en: "From:"; case .de: "Von:" }
                if cfg.showRecipient && !v.recipientName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    lines.append("\(forPrefix) \(v.recipientName)")
                }
                if cfg.showBuyer && !v.buyerName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    lines.append("\(byPrefix) \(v.buyerName)")
                }
                if !lines.isEmpty {
                    CanvasPDFEngine.drawStyledText(lines.joined(separator: "\n"), typography: block.typography, canvas: canvas, in: inner, ctx: ctx, opacity: block.boxStyle.opacity)
                }

            case .voucherCode:
                let cfg = block.voucherCodeConfig ?? VoucherCodeBlockConfig()
                var lines: [String] = []
                if cfg.showVoucherCode && !v.code.isEmpty {
                    lines.append(v.code)
                }
                if cfg.showValidityDate, let valid = v.validUntil {
                    let validPrefix: String = switch lang { case .fr: "Valable jusqu'au"; case .en: "Valid until"; case .de: "Gültig bis" }
                    lines.append("\(validPrefix) \(SwissFormat.date(valid))")
                }
                if !lines.isEmpty {
                    CanvasPDFEngine.drawStyledText(lines.joined(separator: "\n"), typography: block.typography, canvas: canvas, in: inner, ctx: ctx, opacity: block.boxStyle.opacity)
                }

            case .voucherInstructions:
                let cfg = block.voucherInstructionsConfig ?? VoucherInstructionsBlockConfig()
                var lines: [String] = []
                let note = cfg.footerNote(for: lang).trimmingCharacters(in: .whitespacesAndNewlines)
                if !note.isEmpty { lines.append(note) }
                let contact = cfg.footerContactOverride.trimmingCharacters(in: .whitespacesAndNewlines)
                if !contact.isEmpty {
                    lines.append(contact)
                } else {
                    let autoContact = [
                        input.profile.address,
                        [input.profile.zip, input.profile.city].filter { !$0.isEmpty }.joined(separator: " "),
                        input.profile.phone,
                        input.profile.email
                    ].filter { !$0.isEmpty }.joined(separator: " • ")
                    if !autoContact.isEmpty { lines.append(autoContact) }
                }
                if !lines.isEmpty {
                    CanvasPDFEngine.drawStyledText(lines.joined(separator: "\n"), typography: block.typography, canvas: canvas, in: inner, ctx: ctx, opacity: block.boxStyle.opacity)
                }

            case .customText:
                let cfg = block.textConfig ?? CustomTextBlockConfig()
                let runs = cfg.resolvedRuns(for: lang)
                CanvasPDFEngine.drawRichRuns(
                    runs,
                    typography: block.typography,
                    canvas: canvas,
                    tokens: tokens,
                    collapseEmptyTagLines: cfg.collapseEmptyTagLines,
                    in: inner,
                    ctx: ctx,
                    opacity: block.boxStyle.opacity
                )

            case .customImage:
                let cfg = block.imageConfig ?? CustomImageBlockConfig()
                let data = cfg.assetRelPath.flatMap { input.assetLoader?($0) }
                let tint = cfg.renderInLightColor ? PlatformGraphics.color(hex: canvas.defaultTextColorHex) : nil
                CanvasPDFEngine.drawGraphic(
                    data: data,
                    tintColor: tint,
                    contentMode: cfg.contentMode,
                    opacity: block.boxStyle.opacity,
                    fallbackLetter: nil,
                    in: ctx,
                    rect: inner
                )

            case .dividerLine:
                CanvasPDFEngine.drawDividerLine(block.dividerConfig ?? DividerLineBlockConfig(), canvas: canvas, boxOpacity: block.boxStyle.opacity, in: rect, ctx: ctx)

            case .shapeRect:
                CanvasPDFEngine.drawShape(block.shapeConfig ?? ShapeRectBlockConfig(), boxStyle: block.boxStyle, canvas: canvas, in: rect, ctx: ctx)

            default:
                break
            }
        }

        ctx.endPDFPage()
        ctx.closePDF()
        return pdfData as Data
    }

    private static func buildTokens(input: VoucherRenderContext) -> [String: String] {
        let v = input.voucher
        let lang = v.language
        let eyebrow = input.layout.eyebrow(for: lang)
        let amountStr = SwissFormat.amount(v.voucherValueDecimal, currency: v.currencyCode)
        let headline = (v.voucherType == .service && !v.serviceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            ? v.serviceName
            : amountStr
        let autoContact = [
            input.profile.address,
            [input.profile.zip, input.profile.city].filter { !$0.isEmpty }.joined(separator: " "),
            input.profile.phone,
            input.profile.email
        ].filter { !$0.isEmpty }.joined(separator: " • ")
        let contact = input.layout.footerContactOverride.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? autoContact
            : input.layout.footerContactOverride
        return [
            "voucher.eyebrow": eyebrow,
            "voucher.headline": headline,
            "voucher.code": v.code,
            "voucher.recipient": v.recipientName,
            "voucher.buyer": v.buyerName,
            "voucher.service": v.serviceName,
            "voucher.amount": amountStr,
            "voucher.validUntil": v.validUntil.map { SwissFormat.date($0) } ?? "",
            "voucher.contact": contact,
            "sender.name": input.profile.displayName,
            "sender.email": input.profile.email,
            "sender.phone": input.profile.phone,
            "sender.website": input.profile.website,
            "profile.name": input.profile.displayName,
            "profile.email": input.profile.email,
            "profile.phone": input.profile.phone,
            "profile.website": input.profile.website
        ]
    }

    private static func drawAmbientCircles(in ctx: CGContext, cardRect: CGRect, accentColor: PlatformColor) {
        ctx.saveGState()
        let c1 = accentColor.withAlphaComponent(0.18).cgColor
        ctx.setFillColor(c1)
        let r1 = max(cardRect.width, cardRect.height) * 0.42
        ctx.fillEllipse(in: CGRect(x: cardRect.maxX - r1 * 0.72, y: cardRect.maxY - r1 * 0.78, width: r1, height: r1))
        let r2 = max(cardRect.width, cardRect.height) * 0.30
        ctx.setFillColor(accentColor.withAlphaComponent(0.12).cgColor)
        ctx.fillEllipse(in: CGRect(x: cardRect.minX - r2 * 0.35, y: cardRect.minY - r2 * 0.35, width: r2, height: r2))
        ctx.restoreGState()
    }

    private static func drawDecorativeBorder(
        style: VoucherBorderStyle,
        inset: CGFloat,
        cornerRadius: CGFloat,
        accentColor: CGColor,
        in ctx: CGContext,
        cardRect: CGRect
    ) {
        ctx.saveGState()
        ctx.setStrokeColor(accentColor)
        ctx.setFillColor(accentColor)
        switch style {
        case .none:
            break
        case .thinFrame:
            ctx.setLineWidth(0.9)
            let r = cardRect.insetBy(dx: inset, dy: inset)
            ctx.addPath(CGPath(roundedRect: r, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil))
            ctx.strokePath()
        case .doubleFrame:
            ctx.setLineWidth(0.8)
            let outer = cardRect.insetBy(dx: inset, dy: inset)
            let inner = cardRect.insetBy(dx: inset + 4, dy: inset + 4)
            ctx.addPath(CGPath(roundedRect: outer, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil))
            ctx.addPath(CGPath(roundedRect: inner, cornerWidth: max(0, cornerRadius - 3), cornerHeight: max(0, cornerRadius - 3), transform: nil))
            ctx.strokePath()
        case .accentBarTop:
            ctx.fill(CGRect(x: cardRect.minX, y: cardRect.maxY - 8, width: cardRect.width, height: 8))
        case .accentBarLeft:
            ctx.fill(CGRect(x: cardRect.minX, y: cardRect.minY, width: 10, height: cardRect.height))
        }
        ctx.restoreGState()
    }
}

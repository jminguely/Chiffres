import Foundation
import CoreGraphics
import CoreText
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif
import ChiffresCore

/// Shared CoreGraphics + CoreText rendering primitives for `LayoutCanvas` blocks (Documents & Vouchers).
enum CanvasPDFEngine {
    static let ptPerMm: CGFloat = 72.0 / 25.4

    static func mm(_ value: Double) -> CGFloat {
        CGFloat(value) * ptPerMm
    }

    static func cgRect(for block: CanvasBlock, pageHeightPt: CGFloat) -> CGRect {
        let x = mm(block.xMm)
        let w = max(1, mm(block.widthMm))
        let h = max(1, mm(block.heightMm))
        let y = pageHeightPt - mm(block.yMm) - h
        return CGRect(x: x, y: y, width: w, height: h)
    }

    static func innerRect(for rect: CGRect, style: BlockBoxStyle) -> CGRect {
        let padL = mm(style.paddingLeftMm)
        let padR = mm(style.paddingRightMm)
        let padT = mm(style.paddingTopMm)
        let padB = mm(style.paddingBottomMm)
        return CGRect(
            x: rect.minX + padL,
            y: rect.minY + padB,
            width: max(1, rect.width - padL - padR),
            height: max(1, rect.height - padT - padB)
        )
    }

    // MARK: - Box & Border Drawing

    static func drawBoxStyle(_ style: BlockBoxStyle, in rect: CGRect, ctx: CGContext) {
        let radius = mm(style.cornerRadiusMm)
        let clampedR = min(radius, min(rect.width, rect.height) / 2.0)

        // Fill
        if let fillHex = style.fillColorHex, !fillHex.isEmpty, style.fillOpacity > 0.001 {
            ctx.saveGState()
            let color = PlatformGraphics.color(hex: fillHex).withAlphaComponent(CGFloat(style.fillOpacity * style.opacity))
            ctx.setFillColor(color.cgColor)
            if clampedR > 0.1 {
                let path = CGPath(roundedRect: rect, cornerWidth: clampedR, cornerHeight: clampedR, transform: nil)
                ctx.addPath(path)
                ctx.fillPath()
            } else {
                ctx.fill(rect)
            }
            ctx.restoreGState()
        }

        // Border
        if let borderHex = style.borderColorHex, !borderHex.isEmpty, style.borderWidthPt > 0.05, style.borderEdges.anyEdge {
            ctx.saveGState()
            let strokeColor = PlatformGraphics.color(hex: borderHex).withAlphaComponent(CGFloat(style.opacity))
            ctx.setStrokeColor(strokeColor.cgColor)
            ctx.setLineWidth(CGFloat(style.borderWidthPt))
            if style.borderStyle == .dashed {
                ctx.setLineDash(phase: 0, lengths: [4, 3])
            }

            if style.borderEdges.allEdges {
                let inset = CGFloat(style.borderWidthPt) / 2.0
                let strokeRect = rect.insetBy(dx: inset, dy: inset)
                if clampedR > 0.1 {
                    let path = CGPath(roundedRect: strokeRect, cornerWidth: clampedR, cornerHeight: clampedR, transform: nil)
                    ctx.addPath(path)
                    ctx.strokePath()
                } else {
                    ctx.stroke(strokeRect)
                }
            } else {
                // Individual edges (note CoreGraphics origin is bottom-left)
                if style.borderEdges.top {
                    ctx.move(to: CGPoint(x: rect.minX, y: rect.maxY))
                    ctx.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
                }
                if style.borderEdges.bottom {
                    ctx.move(to: CGPoint(x: rect.minX, y: rect.minY))
                    ctx.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
                }
                if style.borderEdges.left {
                    ctx.move(to: CGPoint(x: rect.minX, y: rect.minY))
                    ctx.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
                }
                if style.borderEdges.right {
                    ctx.move(to: CGPoint(x: rect.maxX, y: rect.minY))
                    ctx.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
                }
                ctx.strokePath()
            }
            ctx.restoreGState()
        }
    }

    // MARK: - Divider & Shape

    static func drawDividerLine(_ config: DividerLineBlockConfig, canvas: LayoutCanvas, boxOpacity: Double, in rect: CGRect, ctx: CGContext) {
        ctx.saveGState()
        let hex = config.colorHex ?? canvas.defaultRuleColorHex
        let color = PlatformGraphics.color(hex: hex).withAlphaComponent(CGFloat(boxOpacity))
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(CGFloat(max(0.25, config.thicknessPt)))
        if config.lineStyle == .dashed {
            ctx.setLineDash(phase: 0, lengths: [4, 3])
        }
        switch config.orientation {
        case .horizontal:
            let y = rect.midY
            ctx.move(to: CGPoint(x: rect.minX, y: y))
            ctx.addLine(to: CGPoint(x: rect.maxX, y: y))
        case .vertical:
            let x = rect.midX
            ctx.move(to: CGPoint(x: x, y: rect.minY))
            ctx.addLine(to: CGPoint(x: x, y: rect.maxY))
        }
        ctx.strokePath()
        ctx.restoreGState()
    }

    static func drawShape(_ config: ShapeRectBlockConfig, boxStyle: BlockBoxStyle, canvas: LayoutCanvas, in rect: CGRect, ctx: CGContext) {
        ctx.saveGState()
        let path: CGPath
        switch config.shapeKind {
        case .rectangle:
            let r = min(mm(boxStyle.cornerRadiusMm), min(rect.width, rect.height) / 2.0)
            path = r > 0.1
                ? CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
                : CGPath(rect: rect, transform: nil)
        case .pill:
            let r = min(rect.width, rect.height) / 2.0
            path = CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
        case .ellipse:
            path = CGPath(ellipseIn: rect, transform: nil)
        }

        let fillHex = boxStyle.fillColorHex ?? canvas.defaultAccentColorHex
        if !fillHex.isEmpty && boxStyle.fillOpacity > 0.001 {
            let fillColor = PlatformGraphics.color(hex: fillHex).withAlphaComponent(CGFloat(boxStyle.fillOpacity * boxStyle.opacity))
            ctx.setFillColor(fillColor.cgColor)
            ctx.addPath(path)
            ctx.fillPath()
        }

        if let borderHex = boxStyle.borderColorHex, !borderHex.isEmpty, boxStyle.borderWidthPt > 0.05 {
            let strokeColor = PlatformGraphics.color(hex: borderHex).withAlphaComponent(CGFloat(boxStyle.opacity))
            ctx.setStrokeColor(strokeColor.cgColor)
            ctx.setLineWidth(CGFloat(boxStyle.borderWidthPt))
            if boxStyle.borderStyle == .dashed {
                ctx.setLineDash(phase: 0, lengths: [4, 3])
            }
            ctx.addPath(path)
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    // MARK: - Typography & Text Drawing

    static func transformedText(_ raw: String, transform: CanvasTextTransform) -> String {
        switch transform {
        case .none: return raw
        case .uppercase: return raw.uppercased()
        case .lowercase: return raw.lowercased()
        }
    }

    static func resolvedFont(
        typography: BlockTypography,
        canvas: LayoutCanvas,
        overrideSizePt: Double? = nil,
        overrideWeight: CanvasTextWeight? = nil
    ) -> PlatformFont {
        let family = typography.fontFamily ?? canvas.defaultFontFamily
        let size = CGFloat(overrideSizePt ?? typography.fontSizePt ?? canvas.defaultFontSizePt)
        let weight = overrideWeight ?? typography.fontWeight ?? .regular
        return PlatformGraphics.font(family: family, size: size, weight: weight, italic: typography.isItalic)
    }

    static func resolvedTextColor(
        typography: BlockTypography,
        canvas: LayoutCanvas,
        overrideHex: String? = nil,
        opacity: Double = 1.0
    ) -> PlatformColor {
        let hex = overrideHex ?? typography.textColorHex ?? canvas.defaultTextColorHex
        return PlatformGraphics.color(hex: hex).withAlphaComponent(CGFloat(opacity))
    }

    @discardableResult
    static func drawStyledText(
        _ rawText: String,
        typography: BlockTypography,
        canvas: LayoutCanvas,
        in rect: CGRect,
        ctx: CGContext,
        opacity: Double = 1.0,
        overrideSizePt: Double? = nil,
        overrideWeight: CanvasTextWeight? = nil,
        overrideColorHex: String? = nil,
        overrideAlignment: CanvasTextAlignment? = nil
    ) -> CGFloat {
        let text = transformedText(rawText, transform: typography.textTransform)
        guard !text.isEmpty, rect.width > 1, rect.height > 1 else { return 0 }

        let font = resolvedFont(typography: typography, canvas: canvas, overrideSizePt: overrideSizePt, overrideWeight: overrideWeight)
        let color = resolvedTextColor(typography: typography, canvas: canvas, overrideHex: overrideColorHex, opacity: opacity)

        let pStyle = NSMutableParagraphStyle()
        let align = overrideAlignment ?? typography.alignment
        switch align {
        case .leading: pStyle.alignment = .left
        case .center: pStyle.alignment = .center
        case .trailing: pStyle.alignment = .right
        }
        let mult = CGFloat(max(0.4, typography.lineHeightMultiple))
        let baseFontSize = CGFloat(overrideSizePt ?? typography.fontSizePt ?? canvas.defaultFontSizePt)
        pStyle.minimumLineHeight = baseFontSize * mult
        pStyle.maximumLineHeight = baseFontSize * mult
        pStyle.lineBreakMode = .byWordWrapping

        var attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: pStyle
        ]
        if abs(typography.letterSpacingPt) > 0.01 {
            attrs[.kern] = CGFloat(typography.letterSpacingPt)
        }

        let attrStr = NSAttributedString(string: text, attributes: attrs)
        let framesetter = CTFramesetterCreateWithAttributedString(attrStr)
        let suggested = CTFramesetterSuggestFrameSizeWithConstraints(
            framesetter,
            CFRange(location: 0, length: attrStr.length),
            nil,
            CGSize(width: rect.width, height: max(rect.height, 4000)),
            nil
        )
        let drawHeight = min(ceil(suggested.height) + 2, rect.height)
        // Align text to top of CoreGraphics rect (rect.maxY is top)
        let textRect = CGRect(x: rect.minX, y: rect.maxY - drawHeight, width: rect.width, height: drawHeight)
        let path = CGPath(rect: textRect, transform: nil)
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: attrStr.length), path, nil)

        ctx.saveGState()
        ctx.textMatrix = .identity
        CTFrameDraw(frame, ctx)
        ctx.restoreGState()

        return ceil(suggested.height)
    }

    static func measureStyledText(
        _ rawText: String,
        typography: BlockTypography,
        canvas: LayoutCanvas,
        width: CGFloat,
        overrideSizePt: Double? = nil,
        overrideWeight: CanvasTextWeight? = nil
    ) -> CGFloat {
        let text = transformedText(rawText, transform: typography.textTransform)
        guard !text.isEmpty, width > 1 else { return 0 }
        let font = resolvedFont(typography: typography, canvas: canvas, overrideSizePt: overrideSizePt, overrideWeight: overrideWeight)
        let pStyle = NSMutableParagraphStyle()
        let mult = CGFloat(max(0.4, typography.lineHeightMultiple))
        let baseFontSize = CGFloat(overrideSizePt ?? typography.fontSizePt ?? canvas.defaultFontSizePt)
        pStyle.minimumLineHeight = baseFontSize * mult
        pStyle.maximumLineHeight = baseFontSize * mult
        var attrs: [NSAttributedString.Key: Any] = [.font: font, .paragraphStyle: pStyle]
        if abs(typography.letterSpacingPt) > 0.01 {
            attrs[.kern] = CGFloat(typography.letterSpacingPt)
        }
        let attrStr = NSAttributedString(string: text, attributes: attrs)
        let framesetter = CTFramesetterCreateWithAttributedString(attrStr)
        let fit = CTFramesetterSuggestFrameSizeWithConstraints(
            framesetter,
            CFRange(location: 0, length: attrStr.length),
            nil,
            CGSize(width: width, height: 4000),
            nil
        )
        return ceil(fit.height)
    }

    // MARK: - Graphic / Image / PDF Asset Drawing

    static func drawGraphic(
        data: Data?,
        tintColor: PlatformColor?,
        contentMode: CanvasImageContentMode,
        opacity: Double,
        fallbackLetter: String?,
        in ctx: CGContext,
        rect: CGRect
    ) {
        ctx.saveGState()
        ctx.setAlpha(CGFloat(opacity))
        defer { ctx.restoreGState() }

        if let data {
            // Vector PDF asset
            if let provider = CGDataProvider(data: data as CFData),
               let pdfDoc = CGPDFDocument(provider),
               let page = pdfDoc.page(at: 1) {
                let media = page.getBoxRect(.mediaBox)
                if media.width > 0 && media.height > 0 {
                    let scale = contentMode == .fill
                        ? max(rect.width / media.width, rect.height / media.height)
                        : min(rect.width / media.width, rect.height / media.height)
                    let drawW = media.width * scale
                    let drawH = media.height * scale
                    let dx = rect.minX + (rect.width - drawW) / 2
                    let dy = rect.minY + (rect.height - drawH) / 2

                    ctx.clip(to: rect)
                    if let tintColor {
                        let targetRect = CGRect(x: dx, y: dy, width: drawW, height: drawH)
                        let pxScale: CGFloat = 3.0
                        let pxW = max(1, Int(ceil(drawW * pxScale)))
                        let pxH = max(1, Int(ceil(drawH * pxScale)))
                        if let bmp = CGContext(
                            data: nil,
                            width: pxW,
                            height: pxH,
                            bitsPerComponent: 8,
                            bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                        ) {
                            bmp.scaleBy(x: pxScale, y: pxScale)
                            bmp.scaleBy(x: scale, y: scale)
                            bmp.drawPDFPage(page)
                            if let maskImg = bmp.makeImage() {
                                ctx.clip(to: targetRect, mask: maskImg)
                                ctx.setFillColor(tintColor.cgColor)
                                ctx.fill(targetRect)
                                return
                            }
                        }
                    }

                    ctx.translateBy(x: dx, y: dy)
                    ctx.scaleBy(x: scale, y: scale)
                    ctx.translateBy(x: -media.minX, y: -media.minY)
                    ctx.drawPDFPage(page)
                    return
                }
            }

            // Raster PNG/JPEG asset
            if let cgImg = PlatformGraphics.cgImage(from: data) {
                let iw = CGFloat(cgImg.width)
                let ih = CGFloat(cgImg.height)
                if iw > 0 && ih > 0 {
                    let scale = contentMode == .fill
                        ? max(rect.width / iw, rect.height / ih)
                        : min(rect.width / iw, rect.height / ih)
                    let drawW = iw * scale
                    let drawH = ih * scale
                    let targetRect = CGRect(
                        x: rect.minX + (rect.width - drawW) / 2,
                        y: rect.minY + (rect.height - drawH) / 2,
                        width: drawW,
                        height: drawH
                    )
                    ctx.clip(to: rect)
                    if let tintColor {
                        ctx.clip(to: targetRect, mask: cgImg)
                        ctx.setFillColor(tintColor.cgColor)
                        ctx.fill(targetRect)
                    } else {
                        ctx.draw(cgImg, in: targetRect)
                    }
                    return
                }
            }
        }

        // Fallback monogram circle for logo
        if let letter = fallbackLetter, !letter.isEmpty {
            let side = min(rect.width, rect.height)
            let circleRect = CGRect(x: rect.minX, y: rect.maxY - side, width: side, height: side)
            ctx.setFillColor(CGColor(gray: 0.1, alpha: 1.0))
            ctx.fillEllipse(in: circleRect)
            let monoFont = PlatformGraphics.font(family: "Helvetica Neue", size: side * 0.52, weight: .bold, italic: false)
            let pStyle = NSMutableParagraphStyle()
            pStyle.alignment = .center
            let attr = NSAttributedString(string: letter, attributes: [
                .font: monoFont,
                .foregroundColor: PlatformColor.white,
                .paragraphStyle: pStyle
            ])
            let fs = CTFramesetterCreateWithAttributedString(attr)
            let textRect = CGRect(x: circleRect.minX, y: circleRect.minY + side * 0.18, width: side, height: side * 0.65)
            let frame = CTFramesetterCreateFrame(fs, CFRange(location: 0, length: attr.length), CGPath(rect: textRect, transform: nil), nil)
            ctx.textMatrix = .identity
            CTFrameDraw(frame, ctx)
        }
    }

    @discardableResult
    static func drawRichRuns(
        _ runs: [RichTextRun],
        typography: BlockTypography,
        canvas: LayoutCanvas,
        tokens: [String: String],
        collapseEmptyTagLines: Bool,
        in rect: CGRect,
        ctx: CGContext,
        opacity: Double = 1.0
    ) -> CGFloat {
        let resolvedRuns = RichTextTagResolver.resolve(
            runs: runs,
            tokens: tokens,
            collapseEmptyTagLines: collapseEmptyTagLines
        )
        guard !resolvedRuns.isEmpty, rect.width > 1, rect.height > 1 else { return 0 }

        let pStyle = NSMutableParagraphStyle()
        switch typography.alignment {
        case .leading: pStyle.alignment = .left
        case .center: pStyle.alignment = .center
        case .trailing: pStyle.alignment = .right
        }
        let mult = CGFloat(max(0.4, typography.lineHeightMultiple))
        let baseSize = typography.fontSizePt ?? canvas.defaultFontSizePt
        pStyle.minimumLineHeight = CGFloat(baseSize) * mult
        pStyle.maximumLineHeight = CGFloat(baseSize) * mult
        pStyle.lineBreakMode = .byWordWrapping

        let baseFamily = typography.fontFamily ?? canvas.defaultFontFamily
        let baseWeight = typography.fontWeight ?? .regular
        let baseColorHex = typography.textColorHex ?? canvas.defaultTextColorHex

        let attrStr = NSMutableAttributedString()
        for run in resolvedRuns {
            let text = transformedText(run.text, transform: typography.textTransform)
            guard !text.isEmpty else { continue }
            let weight: CanvasTextWeight = run.isBold ? .bold : baseWeight
            let italic = run.isItalic || typography.isItalic
            let size = CGFloat(run.fontSizePt ?? baseSize)
            let font = PlatformGraphics.font(family: baseFamily, size: size, weight: weight, italic: italic)
            let color = PlatformGraphics.color(hex: run.colorHex ?? baseColorHex).withAlphaComponent(CGFloat(opacity))

            var attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: color,
                .paragraphStyle: pStyle
            ]
            if run.isUnderline {
                attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
            }
            if abs(typography.letterSpacingPt) > 0.01 {
                attrs[.kern] = CGFloat(typography.letterSpacingPt)
            }
            attrStr.append(NSAttributedString(string: text, attributes: attrs))
        }

        guard attrStr.length > 0 else { return 0 }
        let framesetter = CTFramesetterCreateWithAttributedString(attrStr)
        let suggested = CTFramesetterSuggestFrameSizeWithConstraints(
            framesetter,
            CFRange(location: 0, length: attrStr.length),
            nil,
            CGSize(width: rect.width, height: max(rect.height, 4000)),
            nil
        )
        let drawHeight = min(ceil(suggested.height) + 2, rect.height)
        let textRect = CGRect(x: rect.minX, y: rect.maxY - drawHeight, width: rect.width, height: drawHeight)
        let path = CGPath(rect: textRect, transform: nil)
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: attrStr.length), path, nil)

        ctx.saveGState()
        ctx.textMatrix = .identity
        CTFrameDraw(frame, ctx)
        ctx.restoreGState()

        return ceil(suggested.height)
    }

    /// Builds an attributed string from lightweight inline HTML (`<b>`, `<i>`, `<u>`, `\n`)
    /// for line item and catalog descriptions.
    internal static func inlineMarkupAttributedString(
        _ raw: String,
        family: String,
        size: CGFloat,
        color: PlatformColor,
        lineSpacing: CGFloat = 2
    ) -> NSAttributedString {
        let runs = InlineMarkup.parse(raw)
        let pStyle = NSMutableParagraphStyle()
        pStyle.lineSpacing = lineSpacing

        let regularFont = PlatformGraphics.font(family: family, size: size, weight: .regular, italic: false)
        let boldFont = PlatformGraphics.font(family: family, size: size, weight: .bold, italic: false)
        let italicFont = PlatformGraphics.font(family: family, size: size, weight: .regular, italic: true)
        let boldItalicFont = PlatformGraphics.font(family: family, size: size, weight: .bold, italic: true)

        let result = NSMutableAttributedString()
        for run in runs {
            let font: PlatformFont
            switch (run.isBold, run.isItalic) {
            case (false, false): font = regularFont
            case (true, false): font = boldFont
            case (false, true): font = italicFont
            case (true, true): font = boldItalicFont
            }
            var attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: color,
                .paragraphStyle: pStyle
            ]
            if run.isUnderline {
                attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
            }
            result.append(NSAttributedString(string: run.text, attributes: attrs))
        }
        return result
    }

    // MARK: - Dynamic Variables

    static func resolveVariables(_ template: String, tokens: [String: String]) -> String {
        var result = template
        for (key, value) in tokens {
            result = result.replacingOccurrences(of: "{\(key)}", with: value)
        }
        return result
    }
}

// MARK: - Official SIX Swiss QR-Bill (105 mm Payment Slip)

/// Renders a spec-compliant 105 mm Swiss QR-Bill payment slip (Receipt 62 mm + Payment Part 148 mm) at the bottom of an A4 page.
enum SwissQRBillSlipRenderer {
    private static let ptPerMm: CGFloat = 72.0 / 25.4
    private static func mm(_ v: Double) -> CGFloat { CGFloat(v) * ptPerMm }

    struct Labels {
        let receipt: String
        let paymentPart: String
        let accountPayableTo: String
        let additionalInfo: String
        let payableBy: String
        let currency: String
        let amount: String
        let acceptancePoint: String
        let separateBeforePayment: String

        static func forLanguage(_ lang: DocumentLanguage) -> Labels {
            switch lang {
            case .fr:
                return Labels(
                    receipt: "Récépissé",
                    paymentPart: "Section paiement",
                    accountPayableTo: "Compte / Payable à",
                    additionalInfo: "Informations supplémentaires",
                    payableBy: "Payable par",
                    currency: "Monnaie",
                    amount: "Montant",
                    acceptancePoint: "Point de dépôt",
                    separateBeforePayment: "Séparer avant le paiement"
                )
            case .de:
                return Labels(
                    receipt: "Empfangsschein",
                    paymentPart: "Zahlteil",
                    accountPayableTo: "Konto / Zahlbar an",
                    additionalInfo: "Zusätzliche Informationen",
                    payableBy: "Zahlbar durch",
                    currency: "Währung",
                    amount: "Betrag",
                    acceptancePoint: "Annahmestelle",
                    separateBeforePayment: "Vor der Einzahlung abtrennen"
                )
            case .en:
                return Labels(
                    receipt: "Receipt",
                    paymentPart: "Payment part",
                    accountPayableTo: "Account / Payable to",
                    additionalInfo: "Additional information",
                    payableBy: "Payable by",
                    currency: "Currency",
                    amount: "Amount",
                    acceptancePoint: "Acceptance point",
                    separateBeforePayment: "Separate before paying in"
                )
            }
        }
    }

    static func draw(
        in ctx: CGContext,
        pageW: CGFloat,
        slipBottomY: CGFloat = 0,
        input: DocumentRenderContext,
        calc: DocumentCalculation,
        strings: DocumentPDFStrings
    ) {
        let slipH = mm(105)
        let slipTopY = slipBottomY + slipH
        let receiptW = mm(62)
        let pad = mm(5)
        let labels = Labels.forLanguage(input.document.language)

        let titleFont = PlatformGraphics.font(family: "Helvetica Neue", size: 11, weight: .bold, italic: false)
        let headFont = PlatformGraphics.font(family: "Helvetica Neue", size: 6.5, weight: .bold, italic: false)
        let headFontPay = PlatformGraphics.font(family: "Helvetica Neue", size: 8, weight: .bold, italic: false)
        let valFontReceipt = PlatformGraphics.font(family: "Helvetica Neue", size: 8, weight: .regular, italic: false)
        let valFontPay = PlatformGraphics.font(family: "Helvetica Neue", size: 9.5, weight: .regular, italic: false)
        let black = PlatformColor.black

        // White background for slip
        ctx.saveGState()
        ctx.setFillColor(CGColor(gray: 1.0, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: slipBottomY, width: pageW, height: slipH))

        // Dashed separation lines (SIX spec: horizontal at 105 mm from bottom, vertical at 62 mm from left)
        ctx.setStrokeColor(CGColor(gray: 0.35, alpha: 1.0))
        ctx.setLineWidth(0.55)
        ctx.setLineDash(phase: 0, lengths: [3, 2.5])
        ctx.move(to: CGPoint(x: 0, y: slipTopY))
        ctx.addLine(to: CGPoint(x: pageW, y: slipTopY))
        ctx.move(to: CGPoint(x: receiptW, y: slipBottomY))
        ctx.addLine(to: CGPoint(x: receiptW, y: slipTopY))
        ctx.strokePath()
        ctx.restoreGState()

        let iban = (input.paymentMethod?.iban.isEmpty == false ? input.paymentMethod!.iban : input.profile.iban)
        let creditorBlock = [
            iban,
            input.profile.displayName,
            input.profile.address,
            [input.profile.zip, input.profile.city].filter { !$0.isEmpty }.joined(separator: " ")
        ].filter { !$0.isEmpty }.joined(separator: "\n")

        let debtorBlock: String
        if let client = input.client {
            debtorBlock = client.formattedAddressLines.joined(separator: "\n")
        } else {
            debtorBlock = ""
        }

        let currency = input.document.currencyCode.uppercased() == "EUR" ? "EUR" : "CHF"
        let amountFormatted = SwissFormat.amount(calc.grandTotal)
        let additionalMsg = "\(strings.invoiceTitle) \(input.document.number)".trimmingCharacters(in: .whitespaces)

        // MARK: Left — Receipt (62 mm)
        let rX = pad
        let rW = receiptW - pad * 2
        drawCT(labels.receipt, font: titleFont, color: black, align: .left,
               rect: CGRect(x: rX, y: slipTopY - mm(12), width: rW, height: mm(7)), in: ctx)

        var rCursor = slipTopY - mm(15)
        drawCT(labels.accountPayableTo, font: headFont, color: black, align: .left,
               rect: CGRect(x: rX, y: rCursor - 9, width: rW, height: 9), in: ctx)
        rCursor -= 9
        let credH = drawCT(creditorBlock, font: valFontReceipt, color: black, align: .left,
                           rect: CGRect(x: rX, y: rCursor - mm(22), width: rW, height: mm(22)), in: ctx)
        rCursor -= (credH + mm(4))

        if !debtorBlock.isEmpty {
            drawCT(labels.payableBy, font: headFont, color: black, align: .left,
                   rect: CGRect(x: rX, y: rCursor - 9, width: rW, height: 9), in: ctx)
            rCursor -= 9
            _ = drawCT(debtorBlock, font: valFontReceipt, color: black, align: .left,
                       rect: CGRect(x: rX, y: rCursor - mm(20), width: rW, height: mm(20)), in: ctx)
        }

        // Receipt Currency & Amount (at 37 mm from bottom)
        let amtY = slipBottomY + mm(24)
        drawCT(labels.currency, font: headFont, color: black, align: .left,
               rect: CGRect(x: rX, y: amtY + 10, width: mm(16), height: 9), in: ctx)
        drawCT(currency, font: valFontReceipt, color: black, align: .left,
               rect: CGRect(x: rX, y: amtY - 2, width: mm(16), height: 11), in: ctx)

        drawCT(labels.amount, font: headFont, color: black, align: .left,
               rect: CGRect(x: rX + mm(18), y: amtY + 10, width: rW - mm(18), height: 9), in: ctx)
        drawCT(amountFormatted, font: valFontReceipt, color: black, align: .left,
               rect: CGRect(x: rX + mm(18), y: amtY - 2, width: rW - mm(18), height: 11), in: ctx)

        // Acceptance point (bottom right of receipt)
        drawCT(labels.acceptancePoint, font: headFont, color: black, align: .right,
               rect: CGRect(x: rX, y: slipBottomY + mm(12), width: rW, height: 9), in: ctx)

        // MARK: Right — Payment Part (148 mm)
        let pLeftX = receiptW + pad
        drawCT(labels.paymentPart, font: titleFont, color: black, align: .left,
               rect: CGRect(x: pLeftX, y: slipTopY - mm(12), width: mm(50), height: mm(7)), in: ctx)

        // 46 × 46 mm Swiss QR Code (SIX exact size)
        let qrSize = mm(46)
        let qrRect = CGRect(x: pLeftX, y: slipTopY - mm(17) - qrSize, width: qrSize, height: qrSize)
        let qrPayload = SwissQRGenerator.buildPayload(.init(
            iban: iban,
            creditorName: input.profile.displayName,
            creditorAddress: input.profile.address,
            creditorZip: input.profile.zip,
            creditorCity: input.profile.city,
            creditorCountry: input.profile.countryCode,
            amount: calc.grandTotal,
            currency: currency,
            debtorName: input.client?.displayName ?? "",
            debtorAddress: input.client?.address ?? "",
            debtorZip: input.client?.zip ?? "",
            debtorCity: input.client?.city ?? "",
            debtorCountry: input.client?.countryCode ?? "CH",
            unstructuredMessage: additionalMsg
        ))
        SwissQRGenerator.draw(payload: qrPayload, in: ctx, rect: qrRect)

        // Payment Part Currency & Amount below QR
        let pAmtY = slipBottomY + mm(24)
        drawCT(labels.currency, font: headFontPay, color: black, align: .left,
               rect: CGRect(x: pLeftX, y: pAmtY + 12, width: mm(16), height: 11), in: ctx)
        drawCT(currency, font: valFontPay, color: black, align: .left,
               rect: CGRect(x: pLeftX, y: pAmtY - 2, width: mm(16), height: 13), in: ctx)

        drawCT(labels.amount, font: headFontPay, color: black, align: .left,
               rect: CGRect(x: pLeftX + mm(18), y: pAmtY + 12, width: mm(32), height: 11), in: ctx)
        drawCT(amountFormatted, font: valFontPay, color: black, align: .left,
               rect: CGRect(x: pLeftX + mm(18), y: pAmtY - 2, width: mm(32), height: 13), in: ctx)

        // Payment Part Right Info Column (at 62 + 5 + 46 + 5 = 118 mm)
        let infoX = pLeftX + qrSize + mm(5)
        let infoW = max(mm(40), pageW - pad - infoX)
        var iCursor = slipTopY - mm(8)

        drawCT(labels.accountPayableTo, font: headFontPay, color: black, align: .left,
               rect: CGRect(x: infoX, y: iCursor - 11, width: infoW, height: 11), in: ctx)
        iCursor -= 11
        let pCredH = drawCT(creditorBlock, font: valFontPay, color: black, align: .left,
                            rect: CGRect(x: infoX, y: iCursor - mm(26), width: infoW, height: mm(26)), in: ctx)
        iCursor -= (pCredH + mm(4))

        if !additionalMsg.isEmpty {
            drawCT(labels.additionalInfo, font: headFontPay, color: black, align: .left,
                   rect: CGRect(x: infoX, y: iCursor - 11, width: infoW, height: 11), in: ctx)
            iCursor -= 11
            let msgH = drawCT(additionalMsg, font: valFontPay, color: black, align: .left,
                              rect: CGRect(x: infoX, y: iCursor - mm(14), width: infoW, height: mm(14)), in: ctx)
            iCursor -= (msgH + mm(4))
        }

        if !debtorBlock.isEmpty {
            drawCT(labels.payableBy, font: headFontPay, color: black, align: .left,
                   rect: CGRect(x: infoX, y: iCursor - 11, width: infoW, height: 11), in: ctx)
            iCursor -= 11
            _ = drawCT(debtorBlock, font: valFontPay, color: black, align: .left,
                       rect: CGRect(x: infoX, y: iCursor - mm(26), width: infoW, height: mm(26)), in: ctx)
        }
    }

    @discardableResult
    private static func drawCT(
        _ text: String,
        font: PlatformFont,
        color: PlatformColor,
        align: NSTextAlignment,
        rect: CGRect,
        in ctx: CGContext
    ) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        let pStyle = NSMutableParagraphStyle()
        pStyle.alignment = align
        pStyle.lineSpacing = 1.5
        let attr = NSAttributedString(string: text, attributes: [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: pStyle
        ])
        let fs = CTFramesetterCreateWithAttributedString(attr)
        let fit = CTFramesetterSuggestFrameSizeWithConstraints(
            fs,
            CFRange(location: 0, length: attr.length),
            nil,
            CGSize(width: max(1, rect.width), height: 1000),
            nil
        )
        let h = min(ceil(fit.height) + 2, max(rect.height, ceil(fit.height) + 2))
        let drawRect = CGRect(x: rect.minX, y: rect.maxY - h, width: rect.width, height: h)
        let frame = CTFramesetterCreateFrame(fs, CFRange(location: 0, length: attr.length), CGPath(rect: drawRect, transform: nil), nil)
        ctx.saveGState()
        ctx.textMatrix = .identity
        CTFrameDraw(frame, ctx)
        ctx.restoreGState()
        return ceil(fit.height)
    }
}

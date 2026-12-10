import Foundation
import CoreGraphics
import CoreText
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif
import ChiffresCore

/// Renders a `DocumentRenderContext` using a free-form `LayoutCanvas` with hybrid multi-page line-item table flow,
/// dynamic variables (`{page}`, `{pages}`, `{client.name}`, etc.), custom blocks, and Full SIX Swiss QR-Bill support.
enum DocumentCanvasRenderer {
    private static let ptPerMm: CGFloat = 72.0 / 25.4
    private static func mm(_ value: Double) -> CGFloat { CGFloat(value) * ptPerMm }

    static func renderPDFData(context input: DocumentRenderContext, canvas: LayoutCanvas) -> Data {
        let calc = PricingEngine.calculate(
            items: input.items,
            documentDiscountPercent: input.document.documentDiscountPercentDecimal,
            vatEnabled: input.document.vatEnabled,
            vatRate: input.document.vatRateDecimal,
            roundToFiveCentimes: PricingEngine.shouldRoundToFiveCentimes(currencyCode: input.document.currencyCode)
        )

        // Pass 1: Determine exact total page count (for {page}/{pages} variables)
        let totalPages = renderPass(context: input, canvas: canvas, calc: calc, knownTotalPages: 1, writeOutput: false, headerBackdropOnly: false).pageCount
        // Pass 2: Render final vector PDF with exact page numbers
        return renderPass(context: input, canvas: canvas, calc: calc, knownTotalPages: max(1, totalPages), writeOutput: true, headerBackdropOnly: false).data
    }

    /// Renders Page 1's background + static header/graphic blocks only (omitting table, payment footer, and CGV annex).
    static func renderHeaderBackdropPDFData(context input: DocumentRenderContext, canvas: LayoutCanvas) -> Data {
        let calc = PricingEngine.calculate(
            items: input.items,
            documentDiscountPercent: input.document.documentDiscountPercentDecimal,
            vatEnabled: input.document.vatEnabled,
            vatRate: input.document.vatRateDecimal,
            roundToFiveCentimes: PricingEngine.shouldRoundToFiveCentimes(currencyCode: input.document.currencyCode)
        )
        return renderPass(context: input, canvas: canvas, calc: calc, knownTotalPages: 1, writeOutput: false, headerBackdropOnly: true).data
    }

    private struct PassResult {
        let data: Data
        let pageCount: Int
    }

    private static func renderPass(
        context input: DocumentRenderContext,
        canvas: LayoutCanvas,
        calc: DocumentCalculation,
        knownTotalPages: Int,
        writeOutput: Bool,
        headerBackdropOnly: Bool
    ) -> PassResult {
        let pageW = CGFloat(canvas.pageWidthPt)
        let pageH = CGFloat(canvas.pageHeightPt)
        var mediaBox = CGRect(x: 0, y: 0, width: pageW, height: pageH)

        let pdfData = NSMutableData()
        guard let consumer = CGDataConsumer(data: pdfData as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil)
        else { return PassResult(data: Data(), pageCount: 1) }

        let strings = DocumentPDFStrings.forLanguage(input.document.language)
        let mTop = mm(canvas.marginTopMm)
        let mBottom = mm(canvas.marginBottomMm)
        let mLeft = mm(canvas.marginLeftMm)
        let mRight = mm(canvas.marginRightMm)
        let contentW = max(40, pageW - mLeft - mRight)

        let baseTokens = buildBaseTokens(input: input, calc: calc, strings: strings)
        let visibleBlocks = canvas.blocks.filter { $0.isVisible }

        let tableBlock = visibleBlocks.first(where: { $0.kind == .lineItemsTable })
        let paymentBlock = visibleBlocks.first(where: { $0.kind == .paymentFooter })

        let staticBlocks = visibleBlocks.filter { $0.kind != .lineItemsTable && $0.kind != .paymentFooter }
        let page1Blocks = staticBlocks.filter { $0.pageVisibility == .firstPageOnly && $0.flowAnchor == .absolute }
        let allPageBlocks = staticBlocks.filter { $0.pageVisibility == .allPages && $0.flowAnchor == .absolute }
        let lastPageBlocks = staticBlocks.filter { $0.pageVisibility == .lastPageOnly || $0.flowAnchor != .absolute }

        var currentPage = 0

        func cgY(_ topOffset: CGFloat) -> CGFloat { pageH - topOffset }

        func tokensForPage(_ pageNum: Int) -> [String: String] {
            var t = baseTokens
            t["page"] = "\(pageNum)"
            t["pages"] = "\(knownTotalPages)"
            return t
        }

        func drawPageBackground() {
            let bgHex = canvas.pageBackgroundColorHex
            if !bgHex.isEmpty && bgHex.uppercased() != "#FFFFFF" {
                ctx.saveGState()
                ctx.setFillColor(PlatformGraphics.color(hex: bgHex).cgColor)
                ctx.fill(mediaBox)
                ctx.restoreGState()
            }
            if let bgPath = canvas.backgroundImageRelPath,
               let loader = input.assetLoader,
               let bgData = loader(bgPath) {
                CanvasPDFEngine.drawGraphic(
                    data: bgData,
                    tintColor: nil,
                    contentMode: .fill,
                    opacity: canvas.backgroundImageOpacity,
                    fallbackLetter: nil,
                    in: ctx,
                    rect: mediaBox
                )
            }
        }

        func beginNewPage() {
            currentPage += 1
            ctx.beginPDFPage(nil)
            drawPageBackground()
            let pTokens = tokensForPage(currentPage)
            for block in allPageBlocks {
                drawStaticBlock(block, canvas: canvas, input: input, strings: strings, tokens: pTokens, pageH: pageH, in: ctx)
            }
            if currentPage == 1 {
                for block in page1Blocks {
                    drawStaticBlock(block, canvas: canvas, input: input, strings: strings, tokens: pTokens, pageH: pageH, in: ctx)
                }
            }
        }

        func endCurrentPage() {
            ctx.endPDFPage()
        }

        // Start Page 1
        beginNewPage()

        if headerBackdropOnly {
            endCurrentPage()
            ctx.closePDF()
            return PassResult(data: pdfData as Data, pageCount: 1)
        }

        // Render flowing Line Items Table
        var tableBottomTopY: CGFloat = tableBlock.map { mm($0.yMm) } ?? mTop
        if let tBlock = tableBlock {
            let tCfg = tBlock.tableConfig ?? TableBlockConfig()
            let tX = mm(tBlock.xMm)
            let tW = max(60, mm(tBlock.widthMm))
            let tStartY = mm(tBlock.yMm)
            let maxBottomY = pageH - mBottom - 10

            let bodyFont = CanvasPDFEngine.resolvedFont(typography: tBlock.typography, canvas: canvas)
            let boldFont = CanvasPDFEngine.resolvedFont(typography: tBlock.typography, canvas: canvas, overrideWeight: .bold)
            let notesFamily = tBlock.typography.fontFamily ?? canvas.defaultFontFamily
            let notesSize = CGFloat(tCfg.notesFontSizePt)
            let textColor = CanvasPDFEngine.resolvedTextColor(typography: tBlock.typography, canvas: canvas, opacity: tBlock.boxStyle.opacity)
            let mutedColor = PlatformGraphics.color(hex: canvas.defaultMutedColorHex)
            let ruleColor = PlatformGraphics.color(hex: canvas.defaultRuleColorHex).cgColor

            let showQty = tCfg.showQuantityColumn
            let showUnit = tCfg.showUnitPriceColumn
            let qtyW: CGFloat = showQty ? mm(tCfg.quantityColumnWidthMm) : 0
            let unitW: CGFloat = showUnit ? mm(tCfg.unitPriceColumnWidthMm) : 0
            let priceW: CGFloat = mm(tCfg.priceColumnWidthMm)
            let colGap: CGFloat = 8

            let qtyX = tX
            let descX = tX + (showQty ? qtyW + colGap : 0)
            let priceX = tX + tW - priceW
            let unitX = priceX - (showUnit ? unitW + colGap : 0)
            let descW = max(40, (showUnit ? unitX - colGap : priceX - colGap) - descX)

            func drawTableRule(topY: CGFloat, lineWidth: CGFloat = 0.65, color: CGColor? = nil) {
                ctx.saveGState()
                ctx.setStrokeColor(color ?? ruleColor)
                ctx.setLineWidth(lineWidth)
                let y = cgY(topY)
                ctx.move(to: CGPoint(x: tX, y: y))
                ctx.addLine(to: CGPoint(x: tX + tW, y: y))
                ctx.strokePath()
                ctx.restoreGState()
            }

            func drawTableHeader(atTopY startY: CGFloat) -> CGFloat {
                var y = startY
                let serviceTitle = tCfg.headerUppercase
                    ? tCfg.serviceColumnTitle(for: input.document.language).uppercased()
                    : tCfg.serviceColumnTitle(for: input.document.language)
                let qtyTitle = tCfg.headerUppercase ? strings.quantityHeader.uppercased() : strings.quantityHeader
                let unitTitle = tCfg.headerUppercase ? strings.unitPriceHeader.uppercased() : strings.unitPriceHeader
                let priceTitle = tCfg.headerUppercase ? strings.priceHeader.uppercased() : strings.priceHeader

                let headerColor = tCfg.headerTextHex.map { PlatformGraphics.color(hex: $0) } ?? textColor
                let headerFont = tCfg.headerStyle == .tintedBand ? boldFont : bodyFont

                switch tCfg.headerStyle {
                case .tintedBand:
                    let bandH: CGFloat = 20
                    ctx.saveGState()
                    ctx.setFillColor(PlatformGraphics.color(hex: tCfg.headerFillHex).cgColor)
                    ctx.fill(CGRect(x: tX, y: cgY(y + bandH), width: tW, height: bandH))
                    ctx.restoreGState()
                    let textY = y + 5
                    if showQty { _ = drawLine(qtyTitle, font: headerFont, color: headerColor, x: qtyX + 4, topY: textY, width: qtyW - 4, align: .left, in: ctx, pageH: pageH) }
                    _ = drawLine(serviceTitle, font: headerFont, color: headerColor, x: descX + (showQty ? 0 : 4), topY: textY, width: descW - 4, align: .left, in: ctx, pageH: pageH)
                    if showUnit { _ = drawLine(unitTitle, font: headerFont, color: headerColor, x: unitX, topY: textY, width: unitW, align: .right, in: ctx, pageH: pageH) }
                    _ = drawLine(priceTitle, font: headerFont, color: headerColor, x: priceX, topY: textY, width: priceW - 4, align: .right, in: ctx, pageH: pageH)
                    return y + bandH + 10

                case .hairline:
                    if showQty {
                        drawTableRule(topY: y)
                        y += 6
                    }
                    let h = drawLine(priceTitle, font: headerFont, color: headerColor, x: priceX, topY: y, width: priceW, align: .right, in: ctx, pageH: pageH)
                    if showQty { _ = drawLine(qtyTitle, font: headerFont, color: headerColor, x: qtyX, topY: y, width: qtyW, align: .left, in: ctx, pageH: pageH) }
                    _ = drawLine(serviceTitle, font: headerFont, color: headerColor, x: descX, topY: y, width: descW, align: .left, in: ctx, pageH: pageH)
                    if showUnit { _ = drawLine(unitTitle, font: headerFont, color: headerColor, x: unitX, topY: y, width: unitW, align: .right, in: ctx, pageH: pageH) }
                    y += h + 6
                    drawTableRule(topY: y)
                    return y + 12

                case .minimal:
                    let h = drawLine(priceTitle, font: headerFont, color: mutedColor, x: priceX, topY: y, width: priceW, align: .right, in: ctx, pageH: pageH)
                    if showQty { _ = drawLine(qtyTitle, font: headerFont, color: mutedColor, x: qtyX, topY: y, width: qtyW, align: .left, in: ctx, pageH: pageH) }
                    _ = drawLine(serviceTitle, font: headerFont, color: mutedColor, x: descX, topY: y, width: descW, align: .left, in: ctx, pageH: pageH)
                    if showUnit { _ = drawLine(unitTitle, font: headerFont, color: mutedColor, x: unitX, topY: y, width: unitW, align: .right, in: ctx, pageH: pageH) }
                    return y + h + 10
                }
            }

            var cursorY = drawTableHeader(atTopY: tStartY)
            let itemGap = CGFloat(max(6, tCfg.itemSpacingPt))
            let sepColor = PlatformGraphics.color(hex: tCfg.rowSeparatorHex).cgColor
            let zebraColor = PlatformGraphics.color(hex: tCfg.zebraFillHex).cgColor
            var rowIndex = 0

            func breakPageForTable() {
                endCurrentPage()
                beginNewPage()
                cursorY = drawTableHeader(atTopY: mTop)
            }

            for line in calc.topLevelLines {
                switch line.item.kind {
                case .pageBreak:
                    breakPageForTable()

                case .title:
                    let h = measureText(line.item.title, font: boldFont, width: tW) + 14
                    if cursorY + h > maxBottomY { breakPageForTable() }
                    cursorY += 4
                    cursorY += drawMultiline(line.item.title, font: boldFont, color: textColor, x: tX, topY: cursorY, width: tW, in: ctx, pageH: pageH) + 10

                case .note:
                    let body = [line.item.title, line.item.notes].filter { !$0.isEmpty }.joined(separator: "\n")
                    let h = measureRich(body, family: notesFamily, size: notesSize, width: descW) + 12
                    if cursorY + h > maxBottomY { breakPageForTable() }
                    cursorY += drawRich(body, family: notesFamily, size: notesSize, color: mutedColor, x: descX, topY: cursorY, width: descW, in: ctx, pageH: pageH) + 12

                case .subtotal:
                    let label = line.item.title.isEmpty ? strings.subtotalLabel : line.item.title
                    let h = measureText(label, font: bodyFont, width: descW) + 22
                    if cursorY + h > maxBottomY { breakPageForTable() }
                    drawTableRule(topY: cursorY)
                    cursorY += 7
                    let drawnH = drawMultiline(label, font: bodyFont, color: textColor, x: descX, topY: cursorY, width: descW, in: ctx, pageH: pageH)
                    _ = drawLine(SwissFormat.amount(line.amount), font: bodyFont, color: textColor, x: priceX, topY: cursorY, width: priceW, align: .right, in: ctx, pageH: pageH)
                    cursorY += drawnH + itemGap

                case .dynamicCost:
                    let titleH = measureText(line.item.title, font: boldFont, width: descW)
                    let notesH = line.item.notes.isEmpty ? 0 : measureRich(line.item.notes, family: notesFamily, size: notesSize, width: descW) + 2
                    let blockH = titleH + notesH + itemGap
                    if cursorY + blockH > maxBottomY { breakPageForTable() }
                    let drawn = drawMultiline(line.item.title, font: boldFont, color: textColor, x: descX, topY: cursorY, width: descW, in: ctx, pageH: pageH)
                    _ = drawLine(SwissFormat.amount(line.amount), font: bodyFont, color: textColor, x: priceX, topY: cursorY, width: priceW, align: .right, in: ctx, pageH: pageH)
                    cursorY += drawn
                    if !line.item.notes.isEmpty {
                        cursorY += 2 + drawRich(line.item.notes, family: notesFamily, size: notesSize, color: textColor, x: descX, topY: cursorY + 2, width: descW, in: ctx, pageH: pageH)
                    }
                    cursorY += itemGap

                case .cost, .group:
                    let titleText = line.item.title
                    let bodyNotes: String
                    if line.item.kind == .group {
                        let extra = line.item.notes.trimmingCharacters(in: .whitespacesAndNewlines)
                        let childBullets = line.children.compactMap { child -> String? in
                            let raw = child.item.notes.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !raw.isEmpty { return normalizeBullets(raw) }
                            guard extra.isEmpty else { return nil }
                            let fallback = child.item.title.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !fallback.isEmpty, fallback.lowercased() != "general" else { return nil }
                            return normalizeBullets(fallback)
                        }
                        bodyNotes = ([extra.isEmpty ? nil : normalizeBullets(extra)].compactMap { $0 } + childBullets).joined(separator: "\n")
                    } else {
                        bodyNotes = normalizeBullets(line.item.notes)
                    }

                    let titleH = titleText.isEmpty ? 0 : measureText(titleText, font: boldFont, width: descW)
                    let notesH = bodyNotes.isEmpty ? 0 : measureRich(bodyNotes, family: notesFamily, size: notesSize, width: descW) + (titleH > 0 ? 2 : 0)
                    let contentH = max(titleH + notesH, 14)
                    let rowH = contentH + itemGap

                    if cursorY + rowH > maxBottomY { breakPageForTable() }

                    let rowTop = cursorY
                    if tCfg.zebraStriping && rowIndex % 2 == 1 {
                        ctx.saveGState()
                        ctx.setFillColor(zebraColor)
                        ctx.fill(CGRect(x: tX, y: cgY(rowTop + contentH + 6), width: tW, height: contentH + 10))
                        ctx.restoreGState()
                    }

                    if showQty {
                        let qtyStr = SwissFormat.quantity(line.effectiveQuantity, unit: line.effectiveUnit, durationSeconds: line.effectiveDurationSeconds)
                        _ = drawLine(qtyStr, font: bodyFont, color: textColor, x: qtyX, topY: rowTop, width: qtyW, align: .left, in: ctx, pageH: pageH)
                    }
                    if showUnit && line.effectiveUnitPrice > 0 {
                        _ = drawLine(SwissFormat.amount(line.effectiveUnitPrice), font: bodyFont, color: textColor, x: unitX, topY: rowTop, width: unitW, align: .right, in: ctx, pageH: pageH)
                    }
                    _ = drawLine(SwissFormat.amount(line.amount), font: bodyFont, color: textColor, x: priceX, topY: rowTop, width: priceW, align: .right, in: ctx, pageH: pageH)

                    var yOffset = rowTop
                    if !titleText.isEmpty {
                        yOffset += drawMultiline(titleText, font: boldFont, color: textColor, x: descX, topY: yOffset, width: descW, in: ctx, pageH: pageH)
                    }
                    if !bodyNotes.isEmpty {
                        if !titleText.isEmpty { yOffset += 2 }
                        yOffset += drawRich(bodyNotes, family: notesFamily, size: notesSize, color: textColor, x: descX, topY: yOffset, width: descW, in: ctx, pageH: pageH)
                    }
                    cursorY = max(yOffset, rowTop + 14) + itemGap
                    if tCfg.showRowSeparators {
                        drawTableRule(topY: cursorY - itemGap / 2, lineWidth: 0.45, color: sepColor)
                    }
                    rowIndex += 1
                }
            }
            tableBottomTopY = cursorY
        }

        // Render Payment / Totals / QR Footer
        if let pBlock = paymentBlock {
            let pCfg = pBlock.paymentConfig ?? PaymentFooterBlockConfig()
            let regularFont = CanvasPDFEngine.resolvedFont(typography: pBlock.typography, canvas: canvas)
            let boldFont = CanvasPDFEngine.resolvedFont(typography: pBlock.typography, canvas: canvas, overrideWeight: .bold)
            let textColor = CanvasPDFEngine.resolvedTextColor(typography: pBlock.typography, canvas: canvas, opacity: pBlock.boxStyle.opacity)
            let ruleColor = PlatformGraphics.color(hex: canvas.defaultRuleColorHex).cgColor
            let termsNote = pCfg.resolvedTermsNote(for: input.document.language, tokens: baseTokens)

            if pCfg.footerMode == .fullSwissQRBill {
                // Totals sit cleanly above the 105 mm SIX Swiss QR-Bill slip with generous breathing room
                let totalsH = estimateTotalsHeight(input: input, calc: calc, cfg: pCfg, termsNote: termsNote, regularFont: regularFont, width: contentW)
                let slipH = mm(105)
                let gapAboveSlip: CGFloat = 20
                let gapBelowTable: CGFloat = 24
                let neededTopY = pageH - slipH - totalsH - gapAboveSlip
                if tableBottomTopY + gapBelowTable > neededTopY {
                    endCurrentPage()
                    beginNewPage()
                }
                let totalsTopY = min(max(tableBottomTopY + gapBelowTable, mTop), pageH - slipH - totalsH - gapAboveSlip)
                drawTotalsSummary(
                    topY: totalsTopY,
                    x: mLeft,
                    width: contentW,
                    input: input,
                    calc: calc,
                    cfg: pCfg,
                    termsNote: termsNote,
                    strings: strings,
                    regularFont: regularFont,
                    boldFont: boldFont,
                    textColor: textColor,
                    ruleColor: ruleColor,
                    pageH: pageH,
                    in: ctx
                )
                SwissQRBillSlipRenderer.draw(in: ctx, pageW: pageW, slipBottomY: 0, input: input, calc: calc, strings: strings)
            } else {
                let blockX = mm(pBlock.xMm)
                let blockW = max(60, mm(pBlock.widthMm))
                let estH = estimateCompactFooterHeight(input: input, calc: calc, cfg: pCfg, termsNote: termsNote, regularFont: regularFont, contentW: blockW)

                let footerTopY: CGFloat
                switch pBlock.flowAnchor {
                case .afterTable:
                    if tableBottomTopY + 22 + estH > pageH - mBottom {
                        endCurrentPage()
                        beginNewPage()
                        footerTopY = mTop
                    } else {
                        footerTopY = tableBottomTopY + 22
                    }
                case .bottomOfLastPage, .absolute:
                    let targetTop = pBlock.flowAnchor == .absolute ? mm(pBlock.yMm) : (pageH - mBottom - estH)
                    if tableBottomTopY + 22 > targetTop {
                        endCurrentPage()
                        beginNewPage()
                    }
                    footerTopY = targetTop
                }

                let rect = CGRect(x: blockX, y: cgY(footerTopY + estH), width: blockW, height: estH)
                CanvasPDFEngine.drawBoxStyle(pBlock.boxStyle, in: rect, ctx: ctx)

                let afterTotalsY = drawTotalsSummary(
                    topY: footerTopY,
                    x: blockX,
                    width: blockW,
                    input: input,
                    calc: calc,
                    cfg: pCfg,
                    termsNote: termsNote,
                    strings: strings,
                    regularFont: regularFont,
                    boldFont: boldFont,
                    textColor: textColor,
                    ruleColor: ruleColor,
                    pageH: pageH,
                    in: ctx
                )
                drawFooterBody(
                    topY: afterTotalsY,
                    x: blockX,
                    width: blockW,
                    input: input,
                    calc: calc,
                    cfg: pCfg,
                    strings: strings,
                    regularFont: regularFont,
                    textColor: textColor,
                    ruleColor: ruleColor,
                    pageH: pageH,
                    in: ctx
                )
            }
        }

        // Draw Last-Page-Only static blocks
        let lastTokens = tokensForPage(currentPage)
        for block in lastPageBlocks {
            var resolvedBlock = block
            if block.flowAnchor == .afterTable {
                resolvedBlock.yMm = Double(tableBottomTopY / ptPerMm) + 6
            }
            drawStaticBlock(resolvedBlock, canvas: canvas, input: input, strings: strings, tokens: lastTokens, pageH: pageH, in: ctx)
        }

        endCurrentPage()

        // Optional CGV Annex pages
        if writeOutput && input.layout.showCGVAnnex && !input.layout.cgvArticles.isEmpty {
            let smallFont = PlatformGraphics.font(family: canvas.defaultFontFamily, size: CGFloat(input.layout.smallFontSizePt), weight: .regular, italic: false)
            DocumentPDFRenderer.renderCGVAnnexExternal(
                ctx: ctx,
                layout: input.layout,
                pageW: pageW,
                pageH: pageH,
                textColor: PlatformGraphics.color(hex: canvas.defaultTextColorHex),
                smallFont: smallFont
            )
        }

        ctx.closePDF()
        return PassResult(data: pdfData as Data, pageCount: currentPage)
    }

    // MARK: - Static Block Drawing

    private static func drawStaticBlock(
        _ block: CanvasBlock,
        canvas: LayoutCanvas,
        input: DocumentRenderContext,
        strings: DocumentPDFStrings,
        tokens: [String: String],
        pageH: CGFloat,
        in ctx: CGContext
    ) {
        let rect = CanvasPDFEngine.cgRect(for: block, pageHeightPt: pageH)
        let inner = CanvasPDFEngine.innerRect(for: rect, style: block.boxStyle)

        if block.kind != .shapeRect && block.kind != .dividerLine {
            CanvasPDFEngine.drawBoxStyle(block.boxStyle, in: rect, ctx: ctx)
        }

        switch block.kind {
        case .logo:
            let cfg = block.logoConfig ?? LogoBlockConfig()
            let data: Data?
            if let rel = cfg.assetRelPath, let loader = input.assetLoader, let loaded = loader(rel) {
                data = loaded
            } else {
                data = input.logoData
            }
            let tint = cfg.renderInLightColor ? PlatformGraphics.color(hex: canvas.defaultTextColorHex) : nil
            CanvasPDFEngine.drawGraphic(
                data: data,
                tintColor: tint,
                contentMode: cfg.contentMode,
                opacity: block.boxStyle.opacity,
                fallbackLetter: String(input.profile.firstName.prefix(1)).uppercased(),
                in: ctx,
                rect: inner
            )

        case .senderAddress:
            let cfg = block.senderConfig ?? SenderBlockConfig()
            var lines = [
                input.profile.displayName,
                input.profile.address,
                [input.profile.zip, input.profile.city].filter { !$0.isEmpty }.joined(separator: " "),
                input.profile.countryDisplayName
            ].filter { !$0.isEmpty }
            if cfg.showEmail && !input.profile.email.isEmpty { lines.append(input.profile.email) }
            if cfg.showPhone && !input.profile.phone.isEmpty { lines.append(input.profile.phone) }
            if cfg.showWebsite && !input.profile.website.isEmpty { lines.append(input.profile.website) }
            CanvasPDFEngine.drawStyledText(lines.joined(separator: "\n"), typography: block.typography, canvas: canvas, in: inner, ctx: ctx, opacity: block.boxStyle.opacity)

        case .dateBlock:
            let cfg = block.dateConfig ?? DateBlockConfig()
            let dateCity = input.profile.city.isEmpty ? "Fribourg" : input.profile.city
            var lines: [String] = []
            if cfg.showCity {
                lines.append(String(format: strings.datePrefixFormat, dateCity, SwissFormat.date(input.document.issueDate)))
            } else {
                lines.append(SwissFormat.date(input.document.issueDate))
            }
            if cfg.showDueDate, let due = Calendar.current.date(byAdding: .day, value: input.document.paymentDays, to: input.document.issueDate) {
                lines.append(SwissFormat.date(due))
            }
            CanvasPDFEngine.drawStyledText(lines.joined(separator: "\n"), typography: block.typography, canvas: canvas, in: inner, ctx: ctx, opacity: block.boxStyle.opacity)

        case .recipientAddress:
            if let client = input.client {
                let text = client.formattedAddressLines.joined(separator: "\n")
                CanvasPDFEngine.drawStyledText(text, typography: block.typography, canvas: canvas, in: inner, ctx: ctx, opacity: block.boxStyle.opacity)
            }

        case .documentTitle:
            let cfg = block.titleConfig ?? DocumentTitleBlockConfig()
            var lines: [String] = []
            if input.document.kind == .estimate {
                lines.append("\(strings.estimateTitle) \(input.document.number)".trimmingCharacters(in: .whitespaces))
            } else if cfg.stackedNumber {
                lines.append(strings.invoiceTitle)
                if !input.document.number.isEmpty { lines.append(input.document.number) }
            } else {
                lines.append("\(strings.invoiceTitle) \(input.document.number)".trimmingCharacters(in: .whitespaces))
            }
            if cfg.showProjectLead {
                let leadParts = [input.project?.name, input.document.title].compactMap { $0 }.filter { !$0.isEmpty }
                if !leadParts.isEmpty {
                    lines.append("")
                    lines.append(leadParts.joined(separator: " - "))
                }
            }
            CanvasPDFEngine.drawStyledText(lines.joined(separator: "\n"), typography: block.typography, canvas: canvas, in: inner, ctx: ctx, opacity: block.boxStyle.opacity)

        case .customText:
            let cfg = block.textConfig ?? CustomTextBlockConfig()
            let runs = cfg.resolvedRuns(for: input.document.language)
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

    // MARK: - Totals & Compact Footer Helpers

    private static func estimateTotalsHeight(
        input: DocumentRenderContext,
        calc: DocumentCalculation,
        cfg: PaymentFooterBlockConfig,
        termsNote: String,
        regularFont: PlatformFont,
        width: CGFloat
    ) -> CGFloat {
        var h: CGFloat = 26
        if calc.documentDiscountAmount != 0 { h += 16 }
        if input.document.vatEnabled && calc.vatAmount > 0 { h += 16 }
        if !input.document.vatEnabled && cfg.showVatExemptionNotice { h += 18 }
        if cfg.showDueDate { h += 18 }
        if !termsNote.isEmpty {
            h += measureText(termsNote, font: regularFont, width: width) + 8
        }
        return h
    }

    private static func estimateCompactFooterHeight(
        input: DocumentRenderContext,
        calc: DocumentCalculation,
        cfg: PaymentFooterBlockConfig,
        termsNote: String,
        regularFont: PlatformFont,
        contentW: CGFloat
    ) -> CGFloat {
        var h = estimateTotalsHeight(input: input, calc: calc, cfg: cfg, termsNote: termsNote, regularFont: regularFont, width: contentW)
        switch cfg.footerMode {
        case .swissQRAndBank: h += 12 + mm(24.5) + 6
        case .bankOnly: h += 84
        case .estimateSignature:
            let approval = cfg.signatureApprovalText(for: input.document.language, number: input.document.number)
            let appH = measureText(approval, font: regularFont, width: contentW)
            h += 12 + appH + 136
        case .fullSwissQRBill: h += mm(105)
        case .none: break
        }
        return h
    }

    @discardableResult
    private static func drawTotalsSummary(
        topY startY: CGFloat,
        x: CGFloat,
        width: CGFloat,
        input: DocumentRenderContext,
        calc: DocumentCalculation,
        cfg: PaymentFooterBlockConfig,
        termsNote: String,
        strings: DocumentPDFStrings,
        regularFont: PlatformFont,
        boldFont: PlatformFont,
        textColor: PlatformColor,
        ruleColor: CGColor,
        pageH: CGFloat,
        in ctx: CGContext
    ) -> CGFloat {
        var y = startY
        ctx.saveGState()
        ctx.setStrokeColor(ruleColor)
        ctx.setLineWidth(0.7)
        ctx.move(to: CGPoint(x: x, y: pageH - y))
        ctx.addLine(to: CGPoint(x: x + width, y: pageH - y))
        ctx.strokePath()
        ctx.restoreGState()
        y += 8

        if calc.documentDiscountAmount != 0 {
            let discTitle = "\(strings.discountLabel) (\(input.document.documentDiscountPercentDecimal.exactString)%)"
            _ = drawLine(discTitle, font: regularFont, color: textColor, x: x, topY: y, width: width * 0.65, align: .left, in: ctx, pageH: pageH)
            y += drawLine(SwissFormat.amount(calc.documentDiscountAmount), font: regularFont, color: textColor, x: x, topY: y, width: width, align: .right, in: ctx, pageH: pageH) + 5
        }

        if input.document.vatEnabled && calc.vatAmount > 0 {
            let vatTitle = "\(strings.vatLabel) (\(input.document.vatRateDecimal.exactString)%)"
            _ = drawLine(vatTitle, font: regularFont, color: textColor, x: x, topY: y, width: width * 0.65, align: .left, in: ctx, pageH: pageH)
            y += drawLine(SwissFormat.amount(calc.vatAmount), font: regularFont, color: textColor, x: x, topY: y, width: width, align: .right, in: ctx, pageH: pageH) + 5
        }

        let totalFont = input.document.kind == .invoice ? boldFont : regularFont
        _ = drawLine(strings.totalLabel, font: totalFont, color: textColor, x: x, topY: y, width: width * 0.5, align: .left, in: ctx, pageH: pageH)
        let totalText = SwissFormat.amount(calc.grandTotal, currency: input.document.currencyCode)
        y += drawLine(totalText, font: totalFont, color: textColor, x: x, topY: y, width: width, align: .right, in: ctx, pageH: pageH) + 8

        if !input.document.vatEnabled && cfg.showVatExemptionNotice {
            y += drawMultiline(strings.vatExemptNotice, font: regularFont, color: textColor, x: x, topY: y, width: width * 0.55, in: ctx, pageH: pageH) + 8
        }

        if cfg.showDueDate, let due = Calendar.current.date(byAdding: .day, value: input.document.paymentDays, to: input.document.issueDate) {
            let dueLine = String(format: strings.dueDateFormat, SwissFormat.date(due))
            y += drawLine(dueLine, font: regularFont, color: textColor, x: x, topY: y, width: width, align: .left, in: ctx, pageH: pageH) + 6
        }

        if !termsNote.isEmpty {
            y += drawMultiline(termsNote, font: regularFont, color: textColor, x: x, topY: y, width: width, in: ctx, pageH: pageH) + 8
        }
        return y
    }

    private static func drawFooterBody(
        topY startY: CGFloat,
        x: CGFloat,
        width: CGFloat,
        input: DocumentRenderContext,
        calc: DocumentCalculation,
        cfg: PaymentFooterBlockConfig,
        strings: DocumentPDFStrings,
        regularFont: PlatformFont,
        textColor: PlatformColor,
        ruleColor: CGColor,
        pageH: CGFloat,
        in ctx: CGContext
    ) {
        var footerY = startY
        func drawRule() {
            ctx.saveGState()
            ctx.setStrokeColor(ruleColor)
            ctx.setLineWidth(0.65)
            ctx.move(to: CGPoint(x: x, y: pageH - footerY))
            ctx.addLine(to: CGPoint(x: x + width, y: pageH - footerY))
            ctx.strokePath()
            ctx.restoreGState()
        }

        let iban = (input.paymentMethod?.iban.isEmpty == false ? input.paymentMethod!.iban : input.profile.iban)
        let bic = (input.paymentMethod?.bic.isEmpty == false ? input.paymentMethod!.bic : input.profile.bic)
        let bank = (input.paymentMethod?.bankName.isEmpty == false ? input.paymentMethod!.bankName : input.profile.bankName)

        switch cfg.footerMode {
        case .swissQRAndBank:
            drawRule()
            footerY += 12
            let qrSize = mm(24.5)
            let qrRect = CGRect(x: x, y: pageH - (footerY + qrSize), width: qrSize, height: qrSize)
            let qrPayload = SwissQRGenerator.buildPayload(.init(
                iban: iban,
                creditorName: input.profile.displayName,
                creditorAddress: input.profile.address,
                creditorZip: input.profile.zip,
                creditorCity: input.profile.city,
                creditorCountry: input.profile.countryCode,
                amount: calc.grandTotal,
                currency: input.document.currencyCode,
                debtorName: input.client?.displayName ?? "",
                debtorAddress: input.client?.address ?? "",
                debtorZip: input.client?.zip ?? "",
                debtorCity: input.client?.city ?? "",
                debtorCountry: input.client?.countryCode ?? "CH",
                unstructuredMessage: "\(strings.invoiceTitle) \(input.document.number)".trimmingCharacters(in: .whitespaces)
            ))
            SwissQRGenerator.draw(payload: qrPayload, in: ctx, rect: qrRect)

            let infoX = x + qrSize + 14
            let valX = infoX + 86
            var bankY = footerY + 2
            let payableLine = String(format: strings.payableFormat, input.document.paymentDays)
            bankY += drawLine(payableLine, font: regularFont, color: textColor, x: infoX, topY: bankY, width: x + width - infoX, align: .left, in: ctx, pageH: pageH) + 16
            if !bank.isEmpty {
                _ = drawLine(strings.bankLabel, font: regularFont, color: textColor, x: infoX, topY: bankY, width: 82, align: .left, in: ctx, pageH: pageH)
                bankY += drawLine(bank, font: regularFont, color: textColor, x: valX, topY: bankY, width: x + width - valX, align: .left, in: ctx, pageH: pageH) + 3
            }
            if !iban.isEmpty {
                _ = drawLine(strings.ibanLabel, font: regularFont, color: textColor, x: infoX, topY: bankY, width: 82, align: .left, in: ctx, pageH: pageH)
                bankY += drawLine(iban, font: regularFont, color: textColor, x: valX, topY: bankY, width: x + width - valX, align: .left, in: ctx, pageH: pageH) + 3
            }
            if !bic.isEmpty {
                _ = drawLine(strings.bicLabel, font: regularFont, color: textColor, x: infoX, topY: bankY, width: 82, align: .left, in: ctx, pageH: pageH)
                _ = drawLine(bic, font: regularFont, color: textColor, x: valX, topY: bankY, width: x + width - valX, align: .left, in: ctx, pageH: pageH)
            }

        case .bankOnly:
            drawRule()
            footerY += 12
            let payableLine = String(format: strings.payableFormat, input.document.paymentDays)
            footerY += drawLine(payableLine, font: regularFont, color: textColor, x: x, topY: footerY, width: width, align: .left, in: ctx, pageH: pageH) + 10
            let valX = x + 86
            if !bank.isEmpty {
                _ = drawLine(strings.bankLabel, font: regularFont, color: textColor, x: x, topY: footerY, width: 82, align: .left, in: ctx, pageH: pageH)
                footerY += drawLine(bank, font: regularFont, color: textColor, x: valX, topY: footerY, width: width - 86, align: .left, in: ctx, pageH: pageH) + 3
            }
            if !iban.isEmpty {
                _ = drawLine(strings.ibanLabel, font: regularFont, color: textColor, x: x, topY: footerY, width: 82, align: .left, in: ctx, pageH: pageH)
                footerY += drawLine(iban, font: regularFont, color: textColor, x: valX, topY: footerY, width: width - 86, align: .left, in: ctx, pageH: pageH) + 3
            }
            if !bic.isEmpty {
                _ = drawLine(strings.bicLabel, font: regularFont, color: textColor, x: x, topY: footerY, width: 82, align: .left, in: ctx, pageH: pageH)
                _ = drawLine(bic, font: regularFont, color: textColor, x: valX, topY: footerY, width: width - 86, align: .left, in: ctx, pageH: pageH)
            }

        case .estimateSignature:
            drawRule()
            footerY += 10
            let approval = cfg.signatureApprovalText(for: input.document.language, number: input.document.number)
            footerY += drawMultiline(approval, font: regularFont, color: textColor, x: x, topY: footerY, width: width, in: ctx, pageH: pageH) + 16

            let col2X = x + width * 0.46
            let lineW: CGFloat = min(175, width * 0.44)
            let dateCity = input.profile.city.isEmpty ? "Fribourg" : input.profile.city
            let providerSigLabel = [input.profile.lastName, input.profile.firstName].filter { !$0.isEmpty }.joined(separator: " ")

            _ = drawLine(strings.placeDateLabel, font: regularFont, color: textColor, x: x, topY: footerY, width: 160, align: .left, in: ctx, pageH: pageH)
            _ = drawLine(providerSigLabel.isEmpty ? input.profile.displayName : providerSigLabel, font: regularFont, color: textColor, x: col2X, topY: footerY, width: 200, align: .left, in: ctx, pageH: pageH)

            let sigLineY = footerY + 46
            _ = drawLine("\(dateCity), \(SwissFormat.date(input.document.issueDate))", font: regularFont, color: textColor, x: x, topY: sigLineY - 14, width: lineW, align: .left, in: ctx, pageH: pageH)

            ctx.saveGState()
            ctx.setStrokeColor(ruleColor)
            ctx.setLineWidth(0.55)
            ctx.move(to: CGPoint(x: col2X, y: pageH - sigLineY))
            ctx.addLine(to: CGPoint(x: col2X + lineW, y: pageH - sigLineY))
            ctx.strokePath()
            ctx.restoreGState()

            let sigData = cfg.signatureAssetRelPath.flatMap { input.assetLoader?($0) } ?? input.signatureData
            if let sigData {
                let sigW = mm(cfg.signatureWidthMm)
                let sigH = sigW * 0.44
                let sigRect = CGRect(x: col2X - 2, y: pageH - (sigLineY + 14), width: sigW, height: sigH)
                CanvasPDFEngine.drawGraphic(data: sigData, tintColor: nil, contentMode: .fit, opacity: 1.0, fallbackLetter: nil, in: ctx, rect: sigRect)
            }

            let row2Top = sigLineY + 26
            _ = drawLine(strings.placeDateLabel, font: regularFont, color: textColor, x: x, topY: row2Top, width: 180, align: .left, in: ctx, pageH: pageH)
            _ = drawLine(strings.clientSignatureLabel, font: regularFont, color: textColor, x: col2X, topY: row2Top, width: 220, align: .left, in: ctx, pageH: pageH)

            let row2LineY = row2Top + 42
            ctx.saveGState()
            ctx.setStrokeColor(ruleColor)
            ctx.setLineWidth(0.55)
            ctx.move(to: CGPoint(x: x, y: pageH - row2LineY))
            ctx.addLine(to: CGPoint(x: x + lineW, y: pageH - row2LineY))
            ctx.move(to: CGPoint(x: col2X, y: pageH - row2LineY))
            ctx.addLine(to: CGPoint(x: col2X + lineW, y: pageH - row2LineY))
            ctx.strokePath()
            ctx.restoreGState()

        case .fullSwissQRBill, .none:
            break
        }
    }

    // MARK: - Tokens & Low-Level Text Helpers

    private static func buildBaseTokens(input: DocumentRenderContext, calc: DocumentCalculation, strings: DocumentPDFStrings) -> [String: String] {
        let due = Calendar.current.date(byAdding: .day, value: input.document.paymentDays, to: input.document.issueDate) ?? input.document.issueDate
        let dateCity = input.profile.city.isEmpty ? "Fribourg" : input.profile.city
        let cityDate = String(format: strings.datePrefixFormat, dateCity, SwissFormat.date(input.document.issueDate))
        let leadParts = [input.project?.name, input.document.title].compactMap { $0 }.filter { !$0.isEmpty }
        let clientCountry: String = {
            guard let code = input.client?.countryCode, !code.isEmpty else { return "" }
            if code.uppercased() == "CH" { return input.document.language == .en ? "Switzerland" : (input.document.language == .de ? "Schweiz" : "Suisse") }
            return code
        }()
        return [
            "document.number": input.document.number,
            "document.title": input.document.title,
            "document.date": SwissFormat.date(input.document.issueDate),
            "document.cityDate": cityDate,
            "document.dueDate": SwissFormat.date(due),
            "document.paymentDays": "\(input.document.paymentDays)",
            "document.kind": input.document.kind == .estimate ? strings.estimateTitle : strings.invoiceTitle,
            "client.organization": input.client?.organization ?? "",
            "client.contact": input.client?.contactFullName ?? "",
            "client.name": input.client?.displayName ?? "",
            "client.street": input.client?.address ?? "",
            "client.zip": input.client?.zip ?? "",
            "client.city": input.client?.city ?? "",
            "client.country": clientCountry,
            "client.address": input.client?.formattedAddressLines.joined(separator: ", ") ?? "",
            "client.fullAddress": input.client?.formattedAddressLines.joined(separator: "\n") ?? "",
            "sender.name": input.profile.displayName,
            "sender.street": input.profile.address,
            "sender.zip": input.profile.zip,
            "sender.city": input.profile.city,
            "sender.country": input.profile.countryDisplayName,
            "sender.email": input.profile.email,
            "sender.phone": input.profile.phone,
            "sender.website": input.profile.website,
            "project.name": input.project?.name ?? "",
            "project.lead": leadParts.joined(separator: " - "),
            "profile.name": input.profile.displayName,
            "profile.email": input.profile.email,
            "profile.phone": input.profile.phone,
            "profile.website": input.profile.website,
            "total": SwissFormat.amount(calc.grandTotal, currency: input.document.currencyCode)
        ]
    }

    private static func normalizeBullets(_ raw: String) -> String {
        raw.replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { line in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("- ") { return "• " + trimmed.dropFirst(2) }
                if trimmed.hasPrefix("– ") { return "• " + trimmed.dropFirst(2) }
                return String(line)
            }
            .joined(separator: "\n")
    }

    private static func drawLine(_ text: String, font: PlatformFont, color: PlatformColor, x: CGFloat, topY: CGFloat, width: CGFloat, align: NSTextAlignment, in ctx: CGContext, pageH: CGFloat) -> CGFloat {
        let pStyle = NSMutableParagraphStyle()
        pStyle.alignment = align
        let attr = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: pStyle])
        let fs = CTFramesetterCreateWithAttributedString(attr)
        let fit = CTFramesetterSuggestFrameSizeWithConstraints(fs, CFRange(location: 0, length: attr.length), nil, CGSize(width: max(width, 1), height: 200), nil)
        let h = ceil(fit.height)
        let rect = CGRect(x: x, y: pageH - topY - h - 2, width: max(width, 1), height: h + 4)
        let frame = CTFramesetterCreateFrame(fs, CFRange(location: 0, length: attr.length), CGPath(rect: rect, transform: nil), nil)
        ctx.saveGState(); ctx.textMatrix = .identity; CTFrameDraw(frame, ctx); ctx.restoreGState()
        return h
    }

    private static func drawMultiline(_ text: String, font: PlatformFont, color: PlatformColor, x: CGFloat, topY: CGFloat, width: CGFloat, in ctx: CGContext, pageH: CGFloat) -> CGFloat {
        let pStyle = NSMutableParagraphStyle()
        pStyle.lineSpacing = 2
        let attr = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: pStyle])
        let fs = CTFramesetterCreateWithAttributedString(attr)
        let fit = CTFramesetterSuggestFrameSizeWithConstraints(fs, CFRange(location: 0, length: attr.length), nil, CGSize(width: max(width, 1), height: 4000), nil)
        let h = ceil(fit.height)
        let rect = CGRect(x: x, y: pageH - topY - h - 2, width: max(width, 1), height: h + 4)
        let frame = CTFramesetterCreateFrame(fs, CFRange(location: 0, length: attr.length), CGPath(rect: rect, transform: nil), nil)
        ctx.saveGState(); ctx.textMatrix = .identity; CTFrameDraw(frame, ctx); ctx.restoreGState()
        return h
    }

    private static func measureRich(_ text: String, family: String, size: CGFloat, width: CGFloat) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        let attr = CanvasPDFEngine.inlineMarkupAttributedString(text, family: family, size: size, color: .black, lineSpacing: 2)
        guard attr.length > 0 else { return 0 }
        let fs = CTFramesetterCreateWithAttributedString(attr)
        let fit = CTFramesetterSuggestFrameSizeWithConstraints(fs, CFRange(location: 0, length: attr.length), nil, CGSize(width: max(width, 1), height: 4000), nil)
        return ceil(fit.height)
    }

    @discardableResult
    private static func drawRich(_ text: String, family: String, size: CGFloat, color: PlatformColor, x: CGFloat, topY: CGFloat, width: CGFloat, in ctx: CGContext, pageH: CGFloat) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        let result = CanvasPDFEngine.inlineMarkupAttributedString(text, family: family, size: size, color: color, lineSpacing: 2)
        guard result.length > 0 else { return 0 }
        let fs = CTFramesetterCreateWithAttributedString(result)
        let fit = CTFramesetterSuggestFrameSizeWithConstraints(fs, CFRange(location: 0, length: result.length), nil, CGSize(width: max(width, 1), height: 4000), nil)
        let h = ceil(fit.height)
        let rect = CGRect(x: x, y: pageH - topY - h - 2, width: max(width, 1), height: h + 4)
        let frame = CTFramesetterCreateFrame(fs, CFRange(location: 0, length: result.length), CGPath(rect: rect, transform: nil), nil)
        ctx.saveGState(); ctx.textMatrix = .identity; CTFrameDraw(frame, ctx); ctx.restoreGState()
        return h
    }

    private static func measureText(_ text: String, font: PlatformFont, width: CGFloat) -> CGFloat {
        let pStyle = NSMutableParagraphStyle()
        pStyle.lineSpacing = 2
        let clean = text.replacingOccurrences(of: "<b>", with: "").replacingOccurrences(of: "</b>", with: "")
        let attr = NSAttributedString(string: clean, attributes: [.font: font, .paragraphStyle: pStyle])
        let fs = CTFramesetterCreateWithAttributedString(attr)
        let fit = CTFramesetterSuggestFrameSizeWithConstraints(fs, CFRange(location: 0, length: attr.length), nil, CGSize(width: max(width, 1), height: 4000), nil)
        return ceil(fit.height)
    }
}

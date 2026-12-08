import Foundation
import CoreGraphics
import CoreText
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif
import PDFKit
import ChiffresCore

public struct DocumentRenderContext: Sendable {
    public let document: Document
    public let items: [DocumentItem]
    public let profile: BusinessProfile
    public let client: Client?
    public let project: Project?
    public let paymentMethod: PaymentMethod?
    public let layout: LayoutConfig
    public let logoData: Data?
    public let signatureData: Data?
    public let assetLoader: (@Sendable (String) -> Data?)?

    public init(
        document: Document,
        items: [DocumentItem],
        profile: BusinessProfile,
        client: Client?,
        project: Project?,
        paymentMethod: PaymentMethod?,
        layout: LayoutConfig,
        logoData: Data? = nil,
        signatureData: Data? = nil,
        assetLoader: (@Sendable (String) -> Data?)? = nil
    ) {
        self.document = document
        self.items = items
        self.profile = profile
        self.client = client
        self.project = project
        self.paymentMethod = paymentMethod
        self.layout = layout
        self.logoData = logoData
        self.signatureData = signatureData
        self.assetLoader = assetLoader
    }
}

/// Native CoreGraphics + CoreText A4 vector PDF renderer matching Julien's Swiss minimalist GrandTotal aesthetic.
public enum DocumentPDFRenderer {
    private static let ptPerMm: CGFloat = 72.0 / 25.4

    private static func mm(_ value: Double) -> CGFloat {
        CGFloat(value) * ptPerMm
    }

    public static func renderPDFData(context input: DocumentRenderContext) -> Data {
        if let canvas = input.layout.canvas {
            return DocumentCanvasRenderer.renderPDFData(context: input, canvas: canvas)
        }
        if input.layout.footerMode == .fullSwissQRBill {
            let synthesized = input.layout.resolvedCanvas(kind: input.document.kind)
            return DocumentCanvasRenderer.renderPDFData(context: input, canvas: synthesized)
        }
        let layout = input.layout
        let pageW = CGFloat(layout.pageWidthPt)
        let pageH = CGFloat(layout.pageHeightPt)
        var mediaBox = CGRect(x: 0, y: 0, width: pageW, height: pageH)

        let pdfData = NSMutableData()
        guard let consumer = CGDataConsumer(data: pdfData as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil)
        else { return Data() }

        let strings = DocumentPDFStrings.forLanguage(input.document.language)
        let calc = PricingEngine.calculate(
            items: input.items,
            documentDiscountPercent: input.document.documentDiscountPercentDecimal,
            vatEnabled: input.document.vatEnabled,
            vatRate: input.document.vatRateDecimal,
            roundToFiveCentimes: PricingEngine.shouldRoundToFiveCentimes(currencyCode: input.document.currencyCode)
        )

        let mLeft = mm(layout.marginLeftMm)
        let mRight = mm(layout.marginRightMm)
        let mTop = mm(layout.marginTopMm)
        let mBottom = mm(layout.marginBottomMm)
        let contentW = pageW - mLeft - mRight

        let textColor = nsColor(hex: layout.textColorHex)
        let mutedColor = nsColor(hex: layout.mutedColorHex)
        let ruleColor = nsColor(hex: layout.ruleColorHex).cgColor

        let regularFont = makeFont(family: layout.fontFamily, size: CGFloat(layout.baseFontSizePt), bold: false)
        let boldFont = makeFont(family: layout.fontFamily, size: CGFloat(layout.baseFontSizePt), bold: true)
        let notesFont = makeFont(family: layout.fontFamily, size: CGFloat(layout.notesFontSizePt), bold: false)
        let notesBoldFont = makeFont(family: layout.fontFamily, size: CGFloat(layout.notesFontSizePt), bold: true)
        let smallFont = makeFont(family: layout.fontFamily, size: CGFloat(layout.smallFontSizePt), bold: false)

        // Column X & Width geometry
        let showQty = layout.showQuantityColumn
        let showUnit = layout.showUnitPriceColumn
        let qtyW: CGFloat = showQty ? mm(layout.quantityColumnWidthMm) : 0
        let priceW: CGFloat = mm(layout.priceColumnWidthMm)
        let unitW: CGFloat = showUnit ? mm(layout.unitPriceColumnWidthMm) : 0
        let colGap: CGFloat = 8

        let qtyX = mLeft
        let descX = mLeft + (showQty ? qtyW + colGap : 0)
        let priceX = pageW - mRight - priceW
        let unitX = priceX - (showUnit ? unitW + colGap : 0)
        let descW = (showUnit ? unitX - colGap : priceX - colGap) - descX

        // Helper: convert top-down Y (from top edge) to CoreGraphics bottom-up Y
        func cgY(_ topOffset: CGFloat) -> CGFloat { pageH - topOffset }

        // Start Page 1
        func beginPage() {
            ctx.beginPDFPage(nil)
        }

        func endPage() {
            ctx.endPDFPage()
        }

        func drawRule(topY: CGFloat, lineWidth: CGFloat = 0.65) {
            ctx.saveGState()
            ctx.setStrokeColor(ruleColor)
            ctx.setLineWidth(lineWidth)
            let y = cgY(topY)
            ctx.move(to: CGPoint(x: mLeft, y: y))
            ctx.addLine(to: CGPoint(x: pageW - mRight, y: y))
            ctx.strokePath()
            ctx.restoreGState()
        }

        func drawTableHeader(atTopY startY: CGFloat) -> CGFloat {
            let serviceTitle = layout.serviceColumnTitle(for: input.document.language)
            var y = startY
            if showQty {
                drawRule(topY: y)
                y += 6
            }
            let h = drawSingleLine(strings.priceHeader, font: regularFont, color: textColor, x: priceX, topY: y, width: priceW, align: .right, in: ctx, pageH: pageH)
            if showQty {
                _ = drawSingleLine(strings.quantityHeader, font: regularFont, color: textColor, x: qtyX, topY: y, width: qtyW, align: .left, in: ctx, pageH: pageH)
            }
            _ = drawSingleLine(serviceTitle, font: regularFont, color: textColor, x: descX, topY: y, width: descW, align: .left, in: ctx, pageH: pageH)
            if showUnit {
                _ = drawSingleLine(strings.unitPriceHeader, font: regularFont, color: textColor, x: unitX, topY: y, width: unitW, align: .right, in: ctx, pageH: pageH)
            }
            y += h + 6
            drawRule(topY: y)
            return y + 12
        }

        // Page 1 Header
        beginPage()
        var cursorY = mTop

        // Logo + Sender block (top left)
        let logoSize = layout.showLogo ? mm(layout.logoSizeMm) : 0
        if layout.showLogo {
            let logoRect = CGRect(x: mLeft, y: cgY(cursorY + logoSize), width: logoSize, height: logoSize)
            drawGraphic(data: input.logoData, fallbackLetter: String(input.profile.firstName.prefix(1)).uppercased(), in: ctx, rect: logoRect)
        }

        let senderX = mLeft + (layout.showLogo ? logoSize + 10 : 0)
        let senderLines = [
            input.profile.displayName,
            input.profile.address,
            [input.profile.zip, input.profile.city].filter { !$0.isEmpty }.joined(separator: " "),
            input.profile.countryDisplayName
        ].filter { !$0.isEmpty }
        _ = drawMultiline(senderLines.joined(separator: "\n"), font: regularFont, color: textColor, x: senderX, topY: cursorY, width: mm(layout.dateBlockXMm) - senderX - 8, lineSpacing: 1.5, in: ctx, pageH: pageH)

        // Date (top right)
        let dateCity = input.profile.city.isEmpty ? "Fribourg" : input.profile.city
        let dateLine = String(format: strings.datePrefixFormat, dateCity, SwissFormat.date(input.document.issueDate))
        _ = drawSingleLine(dateLine, font: regularFont, color: textColor, x: mm(layout.dateBlockXMm), topY: cursorY, width: pageW - mRight - mm(layout.dateBlockXMm), align: .left, in: ctx, pageH: pageH)

        // Recipient block
        if let client = input.client {
            let recText = client.formattedAddressLines.joined(separator: "\n")
            _ = drawMultiline(recText, font: regularFont, color: textColor, x: mm(layout.recipientXMm), topY: mm(layout.recipientYMm), width: pageW - mRight - mm(layout.recipientXMm), lineSpacing: 1.5, in: ctx, pageH: pageH)
        }

        // Document Header ("Offre 00080" or "Facture\n00338") + optional Project/Title lead
        cursorY = mm(layout.documentHeaderYMm)
        if input.document.kind == .estimate {
            let titleStr = "\(strings.estimateTitle) \(input.document.number)".trimmingCharacters(in: .whitespaces)
            cursorY += drawSingleLine(titleStr, font: regularFont, color: textColor, x: mLeft, topY: cursorY, width: contentW, align: .left, in: ctx, pageH: pageH) + 8
        } else {
            cursorY += drawSingleLine(strings.invoiceTitle, font: regularFont, color: textColor, x: mLeft, topY: cursorY, width: contentW, align: .left, in: ctx, pageH: pageH) + 2
            if !input.document.number.isEmpty {
                cursorY += drawSingleLine(input.document.number, font: regularFont, color: textColor, x: mLeft, topY: cursorY, width: contentW, align: .left, in: ctx, pageH: pageH) + 12
            }
        }

        // Optional Project + Lead line
        let leadParts = [input.project?.name, input.document.title].compactMap { $0 }.filter { !$0.isEmpty }
        if !leadParts.isEmpty {
            let leadText = leadParts.joined(separator: " - ")
            cursorY += drawMultiline(leadText, font: regularFont, color: textColor, x: mLeft, topY: cursorY, width: contentW, lineSpacing: 2, in: ctx, pageH: pageH) + 14
        } else {
            cursorY += 8
        }

        cursorY = drawTableHeader(atTopY: cursorY)

        // Printable bottom limit for flowing items
        let maxContentBottomY = pageH - mBottom - 10

        func breakToNextPage() {
            endPage()
            beginPage()
            cursorY = drawTableHeader(atTopY: mTop)
        }

        // Render flowing line items
        for line in calc.topLevelLines {
            switch line.item.kind {
            case .pageBreak:
                breakToNextPage()

            case .title:
                let h = measureMultiline(line.item.title, font: regularFont, width: descW, lineSpacing: 2) + 14
                if cursorY + h > maxContentBottomY { breakToNextPage() }
                cursorY += 4
                cursorY += drawMultiline(line.item.title, font: regularFont, color: textColor, x: mLeft, topY: cursorY, width: contentW, lineSpacing: 2, in: ctx, pageH: pageH) + 12

            case .note:
                let noteBody = [line.item.title, line.item.notes].filter { !$0.isEmpty }.joined(separator: "\n")
                let h = measureRichText(noteBody, font: notesFont, boldFont: notesBoldFont, width: descW, lineSpacing: 2) + 12
                if cursorY + h > maxContentBottomY { breakToNextPage() }
                cursorY += drawRichText(noteBody, font: notesFont, boldFont: notesBoldFont, color: mutedColor, x: descX, topY: cursorY, width: descW, lineSpacing: 2, in: ctx, pageH: pageH) + 12

            case .subtotal:
                let label = line.item.title.isEmpty ? strings.subtotalLabel : line.item.title
                let labelH = measureMultiline(label, font: regularFont, width: descW, lineSpacing: 2)
                let blockH = labelH + 22
                if cursorY + blockH > maxContentBottomY { breakToNextPage() }
                drawRule(topY: cursorY, lineWidth: 0.65)
                cursorY += 7
                let drawnH = drawMultiline(label, font: regularFont, color: textColor, x: descX, topY: cursorY, width: descW, lineSpacing: 2, in: ctx, pageH: pageH)
                _ = drawSingleLine(SwissFormat.amount(line.amount), font: regularFont, color: textColor, x: priceX, topY: cursorY, width: priceW, align: .right, in: ctx, pageH: pageH)
                cursorY += drawnH + 18

            case .dynamicCost:
                let titleH = measureMultiline(line.item.title, font: boldFont, width: descW, lineSpacing: 2)
                let notesH = line.item.notes.isEmpty ? 0 : measureMultiline(line.item.notes, font: notesFont, width: descW, lineSpacing: 2) + 2
                let blockH = titleH + notesH + 16
                if cursorY + blockH > maxContentBottomY { breakToNextPage() }
                let tDrawn = drawMultiline(line.item.title, font: boldFont, color: textColor, x: descX, topY: cursorY, width: descW, lineSpacing: 2, in: ctx, pageH: pageH)
                _ = drawSingleLine(SwissFormat.amount(line.amount), font: regularFont, color: textColor, x: priceX, topY: cursorY, width: priceW, align: .right, in: ctx, pageH: pageH)
                cursorY += tDrawn
                if !line.item.notes.isEmpty {
                    cursorY += 2 + drawMultiline(line.item.notes, font: notesFont, color: textColor, x: descX, topY: cursorY + 2, width: descW, lineSpacing: 2, in: ctx, pageH: pageH)
                }
                cursorY += 16

            case .cost, .group:
                let titleText = line.item.title
                let bodyNotes: String
                if line.item.kind == .group {
                    let extra = line.item.notes.trimmingCharacters(in: .whitespacesAndNewlines)
                    let childBullets = line.children.compactMap { child -> String? in
                        let raw = child.item.notes.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !raw.isEmpty {
                            return normalizeBullets(raw)
                        }
                        // Only fall back to child title if the group itself has no notes and title is descriptive
                        guard extra.isEmpty else { return nil }
                        let fallback = child.item.title.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !fallback.isEmpty, fallback.lowercased() != "general" else { return nil }
                        return normalizeBullets(fallback)
                    }
                    bodyNotes = ([extra.isEmpty ? nil : normalizeBullets(extra)].compactMap { $0 } + childBullets).joined(separator: "\n")
                } else {
                    bodyNotes = normalizeBullets(line.item.notes)
                }

                let titleH = titleText.isEmpty ? 0 : measureMultiline(titleText, font: boldFont, width: descW, lineSpacing: 2)
                let notesH = bodyNotes.isEmpty ? 0 : measureRichText(bodyNotes, font: notesFont, boldFont: notesBoldFont, width: descW, lineSpacing: 2) + (titleH > 0 ? 2 : 0)
                let rowH = max(titleH + notesH, 14) + 16

                if cursorY + rowH > maxContentBottomY { breakToNextPage() }

                let rowTop = cursorY
                if showQty {
                    let qtyStr = SwissFormat.quantity(line.effectiveQuantity, unit: line.effectiveUnit, durationSeconds: line.effectiveDurationSeconds)
                    _ = drawSingleLine(qtyStr, font: regularFont, color: textColor, x: qtyX, topY: rowTop, width: qtyW, align: .left, in: ctx, pageH: pageH)
                }
                if showUnit && line.effectiveUnitPrice > 0 {
                    _ = drawSingleLine(SwissFormat.amount(line.effectiveUnitPrice), font: regularFont, color: textColor, x: unitX, topY: rowTop, width: unitW, align: .right, in: ctx, pageH: pageH)
                }
                _ = drawSingleLine(SwissFormat.amount(line.amount), font: regularFont, color: textColor, x: priceX, topY: rowTop, width: priceW, align: .right, in: ctx, pageH: pageH)

                var yOffset = rowTop
                if !titleText.isEmpty {
                    yOffset += drawMultiline(titleText, font: boldFont, color: textColor, x: descX, topY: yOffset, width: descW, lineSpacing: 2, in: ctx, pageH: pageH)
                }
                if !bodyNotes.isEmpty {
                    if !titleText.isEmpty { yOffset += 2 }
                    yOffset += drawRichText(bodyNotes, font: notesFont, boldFont: notesBoldFont, color: textColor, x: descX, topY: yOffset, width: descW, lineSpacing: 2, in: ctx, pageH: pageH)
                }
                cursorY = max(yOffset, rowTop + 14) + 16
            }
        }

        // Bottom-anchored Totals + Footer block (Swiss QR / Signature)
        let footerBlockHeight = estimateFooterHeight(input: input, calc: calc, layout: layout, strings: strings, regularFont: regularFont, contentW: contentW)
        let idealFooterTop = pageH - mBottom - footerBlockHeight

        if cursorY + 18 > idealFooterTop {
            // Not enough space on current page -> move footer cleanly to a new page
            endPage()
            beginPage()
        }

        var footerY = pageH - mBottom - footerBlockHeight
        drawRule(topY: footerY, lineWidth: 0.7)
        footerY += 8

        // Optional document-level discount
        if calc.documentDiscountAmount != 0 {
            let discTitle = "\(strings.discountLabel) (\(input.document.documentDiscountPercentDecimal.exactString)%)"
            _ = drawSingleLine(discTitle, font: regularFont, color: textColor, x: mLeft, topY: footerY, width: contentW * 0.65, align: .left, in: ctx, pageH: pageH)
            footerY += drawSingleLine(SwissFormat.amount(calc.documentDiscountAmount), font: regularFont, color: textColor, x: mLeft, topY: footerY, width: contentW, align: .right, in: ctx, pageH: pageH) + 5
        }

        // Optional Swiss VAT line
        if input.document.vatEnabled && calc.vatAmount > 0 {
            let vatTitle = "\(strings.vatLabel) (\(input.document.vatRateDecimal.exactString)%)"
            _ = drawSingleLine(vatTitle, font: regularFont, color: textColor, x: mLeft, topY: footerY, width: contentW * 0.65, align: .left, in: ctx, pageH: pageH)
            footerY += drawSingleLine(SwissFormat.amount(calc.vatAmount), font: regularFont, color: textColor, x: mLeft, topY: footerY, width: contentW, align: .right, in: ctx, pageH: pageH) + 5
        }

        // Grand Total row
        let totalFont = input.document.kind == .invoice ? boldFont : regularFont
        _ = drawSingleLine(strings.totalLabel, font: totalFont, color: textColor, x: mLeft, topY: footerY, width: contentW * 0.5, align: .left, in: ctx, pageH: pageH)
        let totalText = SwissFormat.amount(calc.grandTotal, currency: input.document.currencyCode)
        footerY += drawSingleLine(totalText, font: totalFont, color: textColor, x: mLeft, topY: footerY, width: contentW, align: .right, in: ctx, pageH: pageH) + 8

        // VAT Exemption notice (only when VAT is off & enabled in layout)
        if !input.document.vatEnabled && layout.showVatExemptionNotice {
            footerY += drawMultiline(strings.vatExemptNotice, font: regularFont, color: textColor, x: mLeft, topY: footerY, width: contentW * 0.55, lineSpacing: 2, in: ctx, pageH: pageH) + 8
        }

        // Footer separator & Mode rendering
        switch layout.footerMode {
        case .swissQRAndBank:
            drawRule(topY: footerY, lineWidth: 0.65)
            footerY += 12

            let qrSize = mm(24.5)
            let qrRect = CGRect(x: mLeft, y: cgY(footerY + qrSize), width: qrSize, height: qrSize)
            let iban = (input.paymentMethod?.iban.isEmpty == false ? input.paymentMethod!.iban : input.profile.iban)
            let bic = (input.paymentMethod?.bic.isEmpty == false ? input.paymentMethod!.bic : input.profile.bic)
            let bank = (input.paymentMethod?.bankName.isEmpty == false ? input.paymentMethod!.bankName : input.profile.bankName)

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

            let infoX = mLeft + qrSize + 14
            let valX = infoX + 86
            var bankY = footerY + 2
            let payableLine = String(format: strings.payableFormat, input.document.paymentDays)
            bankY += drawSingleLine(payableLine, font: regularFont, color: textColor, x: infoX, topY: bankY, width: pageW - mRight - infoX, align: .left, in: ctx, pageH: pageH) + 16

            if !bank.isEmpty {
                _ = drawSingleLine(strings.bankLabel, font: regularFont, color: textColor, x: infoX, topY: bankY, width: 82, align: .left, in: ctx, pageH: pageH)
                bankY += drawSingleLine(bank, font: regularFont, color: textColor, x: valX, topY: bankY, width: pageW - mRight - valX, align: .left, in: ctx, pageH: pageH) + 3
            }
            if !iban.isEmpty {
                _ = drawSingleLine(strings.ibanLabel, font: regularFont, color: textColor, x: infoX, topY: bankY, width: 82, align: .left, in: ctx, pageH: pageH)
                bankY += drawSingleLine(iban, font: regularFont, color: textColor, x: valX, topY: bankY, width: pageW - mRight - valX, align: .left, in: ctx, pageH: pageH) + 3
            }
            if !bic.isEmpty {
                _ = drawSingleLine(strings.bicLabel, font: regularFont, color: textColor, x: infoX, topY: bankY, width: 82, align: .left, in: ctx, pageH: pageH)
                _ = drawSingleLine(bic, font: regularFont, color: textColor, x: valX, topY: bankY, width: pageW - mRight - valX, align: .left, in: ctx, pageH: pageH)
            }

        case .bankOnly:
            drawRule(topY: footerY, lineWidth: 0.65)
            footerY += 12
            let iban = (input.paymentMethod?.iban.isEmpty == false ? input.paymentMethod!.iban : input.profile.iban)
            let bic = (input.paymentMethod?.bic.isEmpty == false ? input.paymentMethod!.bic : input.profile.bic)
            let bank = (input.paymentMethod?.bankName.isEmpty == false ? input.paymentMethod!.bankName : input.profile.bankName)
            let payableLine = String(format: strings.payableFormat, input.document.paymentDays)
            footerY += drawSingleLine(payableLine, font: regularFont, color: textColor, x: mLeft, topY: footerY, width: contentW, align: .left, in: ctx, pageH: pageH) + 10
            let valX = mLeft + 86
            if !bank.isEmpty {
                _ = drawSingleLine(strings.bankLabel, font: regularFont, color: textColor, x: mLeft, topY: footerY, width: 82, align: .left, in: ctx, pageH: pageH)
                footerY += drawSingleLine(bank, font: regularFont, color: textColor, x: valX, topY: footerY, width: contentW - 86, align: .left, in: ctx, pageH: pageH) + 3
            }
            if !iban.isEmpty {
                _ = drawSingleLine(strings.ibanLabel, font: regularFont, color: textColor, x: mLeft, topY: footerY, width: 82, align: .left, in: ctx, pageH: pageH)
                footerY += drawSingleLine(iban, font: regularFont, color: textColor, x: valX, topY: footerY, width: contentW - 86, align: .left, in: ctx, pageH: pageH) + 3
            }
            if !bic.isEmpty {
                _ = drawSingleLine(strings.bicLabel, font: regularFont, color: textColor, x: mLeft, topY: footerY, width: 82, align: .left, in: ctx, pageH: pageH)
                _ = drawSingleLine(bic, font: regularFont, color: textColor, x: valX, topY: footerY, width: contentW - 86, align: .left, in: ctx, pageH: pageH)
            }

        case .estimateSignature:
            drawRule(topY: footerY, lineWidth: 0.65)
            footerY += 10
            let approval = layout.signatureApprovalText(for: input.document.language, number: input.document.number)
            footerY += drawMultiline(approval, font: regularFont, color: textColor, x: mLeft, topY: footerY, width: contentW, lineSpacing: 2.5, in: ctx, pageH: pageH) + 16

            let col2X = mLeft + contentW * 0.46
            let lineW: CGFloat = 175
            let providerSigLabel = [input.profile.lastName, input.profile.firstName].filter { !$0.isEmpty }.joined(separator: " ")

            // Row 1: Provider Place/Date + Provider Handwritten Signature
            _ = drawSingleLine(strings.placeDateLabel, font: regularFont, color: textColor, x: mLeft, topY: footerY, width: 160, align: .left, in: ctx, pageH: pageH)
            _ = drawSingleLine(providerSigLabel.isEmpty ? input.profile.displayName : providerSigLabel, font: regularFont, color: textColor, x: col2X, topY: footerY, width: 200, align: .left, in: ctx, pageH: pageH)

            let sigLineY = footerY + 46
            let placeDateVal = "\(dateCity), \(SwissFormat.date(input.document.issueDate))"
            _ = drawSingleLine(placeDateVal, font: regularFont, color: textColor, x: mLeft, topY: sigLineY - 14, width: lineW, align: .left, in: ctx, pageH: pageH)

            // Signature line + vector handwritten signature overlay
            ctx.saveGState()
            ctx.setStrokeColor(ruleColor)
            ctx.setLineWidth(0.55)
            ctx.move(to: CGPoint(x: col2X, y: cgY(sigLineY)))
            ctx.addLine(to: CGPoint(x: col2X + lineW, y: cgY(sigLineY)))
            ctx.strokePath()
            ctx.restoreGState()

            if let sigData = input.signatureData {
                let sigW = mm(layout.signatureWidthMm)
                let sigH = sigW * 0.44
                let sigRect = CGRect(x: col2X - 2, y: cgY(sigLineY + 14), width: sigW, height: sigH)
                drawGraphic(data: sigData, fallbackLetter: nil, in: ctx, rect: sigRect)
            }

            // Row 2: Client Place/Date + Client Signature lines
            let row2Top = sigLineY + 26
            _ = drawSingleLine(strings.placeDateLabel, font: regularFont, color: textColor, x: mLeft, topY: row2Top, width: 180, align: .left, in: ctx, pageH: pageH)
            _ = drawSingleLine(strings.clientSignatureLabel, font: regularFont, color: textColor, x: col2X, topY: row2Top, width: 220, align: .left, in: ctx, pageH: pageH)

            let row2LineY = row2Top + 42
            ctx.saveGState()
            ctx.setStrokeColor(ruleColor)
            ctx.setLineWidth(0.55)
            ctx.move(to: CGPoint(x: mLeft, y: cgY(row2LineY)))
            ctx.addLine(to: CGPoint(x: mLeft + lineW, y: cgY(row2LineY)))
            ctx.move(to: CGPoint(x: col2X, y: cgY(row2LineY)))
            ctx.addLine(to: CGPoint(x: col2X + lineW, y: cgY(row2LineY)))
            ctx.strokePath()
            ctx.restoreGState()

        case .fullSwissQRBill:
            break

        case .none:
            break
        }

        endPage()

        // Optional 2-Column CGV Annex Pages
        if layout.showCGVAnnex && !layout.cgvArticles.isEmpty {
            renderCGVAnnex(
                ctx: ctx,
                layout: layout,
                pageW: pageW,
                pageH: pageH,
                textColor: textColor,
                smallFont: smallFont
            )
        }

        ctx.closePDF()
        return pdfData as Data
    }

    public static func renderPDFDocument(context: DocumentRenderContext) -> PDFDocument? {
        PDFDocument(data: renderPDFData(context: context))
    }

    /// Renders only Page 1's static header & graphic blocks (omitting the line-items table and footer)
    /// so the WYSIWYG document editor can display a pixel-identical CoreGraphics/CoreText backdrop.
    public static func renderHeaderBackdropPDFData(context input: DocumentRenderContext) -> Data {
        let canvas = input.layout
            .resolvedCanvas(kind: input.document.kind)
            .upgradingLegacyTextBlocks(documentKind: input.document.kind)
        return DocumentCanvasRenderer.renderHeaderBackdropPDFData(context: input, canvas: canvas)
    }

    // MARK: - CGV 2-Column Annex

    internal static func renderCGVAnnexExternal(
        ctx: CGContext,
        layout: LayoutConfig,
        pageW: CGFloat,
        pageH: CGFloat,
        textColor: PlatformColor,
        smallFont: PlatformFont
    ) {
        renderCGVAnnex(ctx: ctx, layout: layout, pageW: pageW, pageH: pageH, textColor: textColor, smallFont: smallFont)
    }

    private static func renderCGVAnnex(
        ctx: CGContext,
        layout: LayoutConfig,
        pageW: CGFloat,
        pageH: CGFloat,
        textColor: PlatformColor,
        smallFont: PlatformFont
    ) {
        let mLeft = mm(layout.marginLeftMm - 4)
        let mRight = mm(layout.marginRightMm - 4)
        let mTop = mm(14)
        let mBottom = mm(14)
        let contentW = pageW - mLeft - mRight
        let cols = max(1, min(2, layout.cgvColumns))
        let colGap: CGFloat = cols == 2 ? 16 : 0
        let colW = (contentW - colGap * CGFloat(cols - 1)) / CGFloat(cols)

        let titleFont = makeFont(family: layout.fontFamily, size: 13.0, bold: true)
        let headingFont = makeFont(family: layout.fontFamily, size: CGFloat(layout.cgvFontSizePt + 0.2), bold: true)
        let bodyFont = makeFont(family: layout.fontFamily, size: CGFloat(layout.cgvFontSizePt), bold: false)

        // Build atomic attributed blocks per CGV article so headings never orphan at the bottom of a column
        let pStyleHeading = NSMutableParagraphStyle()
        pStyleHeading.paragraphSpacing = 1.5

        let pStyleBody = NSMutableParagraphStyle()
        pStyleBody.lineSpacing = 1.05
        pStyleBody.paragraphSpacing = 2.0

        let articleBlocks: [(astr: NSAttributedString, height: CGFloat)] = layout.cgvArticles.map { article in
            let block = NSMutableAttributedString()
            let hAttr: [NSAttributedString.Key: Any] = [
                .font: headingFont,
                .foregroundColor: textColor,
                .underlineStyle: NSUnderlineStyle.single.rawValue,
                .paragraphStyle: pStyleHeading
            ]
            block.append(NSAttributedString(string: article.heading + "\n", attributes: hAttr))

            let bAttr: [NSAttributedString.Key: Any] = [
                .font: bodyFont,
                .foregroundColor: textColor,
                .paragraphStyle: pStyleBody
            ]
            block.append(NSAttributedString(string: article.body, attributes: bAttr))

            let fs = CTFramesetterCreateWithAttributedString(block)
            let fit = CTFramesetterSuggestFrameSizeWithConstraints(
                fs,
                CFRange(location: 0, length: block.length),
                nil,
                CGSize(width: max(colW, 1), height: 4000),
                nil
            )
            return (block, ceil(fit.height))
        }

        let articleSpacing: CGFloat = 6
        var idx = 0
        var isFirstAnnexPage = true

        while idx < articleBlocks.count {
            ctx.beginPDFPage(nil)
            var topY = mTop

            if isFirstAnnexPage {
                let titleH = drawSingleLine(layout.cgvTitle, font: titleFont, color: textColor, x: mLeft, topY: topY, width: contentW, align: .left, in: ctx, pageH: pageH)
                topY += titleH + 10
                isFirstAnnexPage = false
            }

            let colMaxY = pageH - mBottom

            for col in 0..<cols {
                guard idx < articleBlocks.count else { break }
                let colX = mLeft + CGFloat(col) * (colW + colGap)
                var curY = topY
                var drawnInCol = 0

                while idx < articleBlocks.count {
                    let block = articleBlocks[idx]
                    let neededH = block.height + (drawnInCol > 0 ? articleSpacing : 0)
                    if curY + neededH > colMaxY && drawnInCol > 0 {
                        break
                    }
                    if drawnInCol > 0 { curY += articleSpacing }

                    let availH = max(colMaxY - curY, 10)
                    let drawH = min(block.height + 2, availH)
                    let rect = CGRect(x: colX, y: pageH - curY - drawH, width: max(colW, 1), height: drawH)
                    let fs = CTFramesetterCreateWithAttributedString(block.astr)
                    let path = CGPath(rect: rect, transform: nil)
                    let frame = CTFramesetterCreateFrame(fs, CFRange(location: 0, length: 0), path, nil)
                    CTFrameDraw(frame, ctx)

                    curY += block.height
                    drawnInCol += 1
                    idx += 1
                }
            }

            ctx.endPDFPage()
        }
    }

    // MARK: - Footer Height Estimator

    private static func estimateFooterHeight(
        input: DocumentRenderContext,
        calc: DocumentCalculation,
        layout: LayoutConfig,
        strings: DocumentPDFStrings,
        regularFont: PlatformFont,
        contentW: CGFloat
    ) -> CGFloat {
        var h: CGFloat = 28 // top rule + Total row
        if calc.documentDiscountAmount != 0 { h += 18 }
        if input.document.vatEnabled && calc.vatAmount > 0 { h += 18 }
        if !input.document.vatEnabled && layout.showVatExemptionNotice {
            h += measureMultiline(strings.vatExemptNotice, font: regularFont, width: contentW * 0.55, lineSpacing: 2) + 10
        }

        switch layout.footerMode {
        case .swissQRAndBank:
            h += 14 + mm(25.5)
        case .bankOnly:
            h += 76
        case .estimateSignature:
            let approval = layout.signatureApprovalText(for: input.document.language, number: input.document.number)
            let appH = measureMultiline(approval, font: regularFont, width: contentW, lineSpacing: 2.5)
            h += 12 + appH + 16 + 116
        case .fullSwissQRBill:
            h += mm(105)
        case .none:
            h += 8
        }
        return h
    }

    // MARK: - Graphics & Text Primitives

    private static func drawGraphic(data: Data?, fallbackLetter: String?, in ctx: CGContext, rect: CGRect) {
        if let data {
            // Try vector PDF first
            if data.starts(with: Data("%PDF".utf8)),
               let provider = CGDataProvider(data: data as CFData),
               let pdfDoc = CGPDFDocument(provider),
               let page = pdfDoc.page(at: 1) {
                let box = page.getBoxRect(.mediaBox)
                let scale = min(rect.width / max(box.width, 1), rect.height / max(box.height, 1))
                let drawW = box.width * scale
                let drawH = box.height * scale
                let dx = rect.minX + (rect.width - drawW) / 2
                let dy = rect.minY + (rect.height - drawH) / 2

                ctx.saveGState()
                ctx.translateBy(x: dx, y: dy)
                ctx.scaleBy(x: scale, y: scale)
                ctx.translateBy(x: -box.minX, y: -box.minY)
                ctx.drawPDFPage(page)
                ctx.restoreGState()
                return
            }

            // Fallback to raster image (PNG / JPEG)
            if let cgImg = PlatformGraphics.cgImage(from: data) {
                let scale = min(rect.width / CGFloat(cgImg.width), rect.height / CGFloat(cgImg.height))
                let drawW = CGFloat(cgImg.width) * scale
                let drawH = CGFloat(cgImg.height) * scale
                let dest = CGRect(x: rect.minX, y: rect.minY + (rect.height - drawH) / 2, width: drawW, height: drawH)
                ctx.draw(cgImg, in: dest)
                return
            }
        }

        // Clean minimalist monogram fallback if no logo asset uploaded yet
        if let letter = fallbackLetter, !letter.isEmpty {
            ctx.saveGState()
            ctx.setFillColor(CGColor(gray: 0.05, alpha: 1.0))
            ctx.fill(rect)
            let font = PlatformFont.boldSystemFont(ofSize: rect.height * 0.52)
            let attr: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: PlatformColor.white]
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: letter, attributes: attr))
            let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            ctx.textPosition = CGPoint(
                x: rect.midX - bounds.width / 2 - bounds.minX,
                y: rect.midY - bounds.height / 2 - bounds.minY
            )
            CTLineDraw(line, ctx)
            ctx.restoreGState()
        }
    }

    @discardableResult
    private static func drawSingleLine(
        _ text: String,
        font: PlatformFont,
        color: PlatformColor,
        x: CGFloat,
        topY: CGFloat,
        width: CGFloat,
        align: NSTextAlignment,
        in ctx: CGContext,
        pageH: CGFloat
    ) -> CGFloat {
        let pStyle = NSMutableParagraphStyle()
        pStyle.alignment = align
        let attr: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: pStyle
        ]
        let astr = NSAttributedString(string: text, attributes: attr)
        let framesetter = CTFramesetterCreateWithAttributedString(astr)
        let fit = CTFramesetterSuggestFrameSizeWithConstraints(framesetter, CFRange(location: 0, length: astr.length), nil, CGSize(width: max(width, 1), height: 200), nil)
        let h = max(ceil(fit.height), ceil(font.pointSize * 1.25))
        let frameRect = CGRect(x: x, y: pageH - topY - h, width: max(width, 1), height: h + 2)
        let path = CGPath(rect: frameRect, transform: nil)
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0), path, nil)
        CTFrameDraw(frame, ctx)
        return h
    }

    private static func measureMultiline(_ text: String, font: PlatformFont, width: CGFloat, lineSpacing: CGFloat) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        let pStyle = NSMutableParagraphStyle()
        pStyle.lineSpacing = lineSpacing
        let attr: [NSAttributedString.Key: Any] = [.font: font, .paragraphStyle: pStyle]
        let astr = NSAttributedString(string: text, attributes: attr)
        let fs = CTFramesetterCreateWithAttributedString(astr)
        let fit = CTFramesetterSuggestFrameSizeWithConstraints(fs, CFRange(location: 0, length: astr.length), nil, CGSize(width: max(width, 1), height: 4000), nil)
        return ceil(fit.height)
    }

    @discardableResult
    private static func drawMultiline(
        _ text: String,
        font: PlatformFont,
        color: PlatformColor,
        x: CGFloat,
        topY: CGFloat,
        width: CGFloat,
        lineSpacing: CGFloat,
        in ctx: CGContext,
        pageH: CGFloat
    ) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        let pStyle = NSMutableParagraphStyle()
        pStyle.lineSpacing = lineSpacing
        let attr: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: pStyle
        ]
        let astr = NSAttributedString(string: text, attributes: attr)
        let fs = CTFramesetterCreateWithAttributedString(astr)
        let fit = CTFramesetterSuggestFrameSizeWithConstraints(fs, CFRange(location: 0, length: astr.length), nil, CGSize(width: max(width, 1), height: 4000), nil)
        let h = ceil(fit.height)
        let rect = CGRect(x: x, y: pageH - topY - h, width: max(width, 1), height: h + 2)
        let path = CGPath(rect: rect, transform: nil)
        let frame = CTFramesetterCreateFrame(fs, CFRange(location: 0, length: 0), path, nil)
        CTFrameDraw(frame, ctx)
        return h
    }

    /// Builds an NSAttributedString supporting lightweight inline GrandTotal markup (`<br>`, `<b>...</b>`, `<strong>...</strong>`).
    private static func buildRichAttributedString(
        _ raw: String,
        font: PlatformFont,
        boldFont: PlatformFont,
        color: PlatformColor,
        lineSpacing: CGFloat
    ) -> NSAttributedString {
        // Normalize `<br>` / `<br/>` tags cleanly without doubling existing newlines
        var text = raw
            .replacingOccurrences(of: "<br\\s*/?>\\r?\\n", with: "\n", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "<strong>", with: "<b>", options: .caseInsensitive)
            .replacingOccurrences(of: "</strong>", with: "</b>", options: .caseInsensitive)
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&nbsp;", with: " ")

        // Strip any stray unsupported HTML tags except <b> / </b>
        text = text.replacingOccurrences(of: "<(?!/?b>)[^>]+>", with: "", options: [.regularExpression, .caseInsensitive])

        let pStyle = NSMutableParagraphStyle()
        pStyle.lineSpacing = lineSpacing
        let regularAttrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: pStyle]
        let boldAttrs: [NSAttributedString.Key: Any] = [.font: boldFont, .foregroundColor: color, .paragraphStyle: pStyle]

        let result = NSMutableAttributedString()
        let parts = text.components(separatedBy: "<b>")
        for (idx, part) in parts.enumerated() {
            if idx == 0 {
                if !part.isEmpty { result.append(NSAttributedString(string: part, attributes: regularAttrs)) }
            } else {
                let splitClose = part.components(separatedBy: "</b>")
                if splitClose.count >= 2 {
                    result.append(NSAttributedString(string: splitClose[0], attributes: boldAttrs))
                    let remainder = splitClose.dropFirst().joined(separator: "")
                    if !remainder.isEmpty {
                        result.append(NSAttributedString(string: remainder, attributes: regularAttrs))
                    }
                } else {
                    result.append(NSAttributedString(string: part, attributes: boldAttrs))
                }
            }
        }
        return result
    }

    private static func measureRichText(_ text: String, font: PlatformFont, boldFont: PlatformFont, width: CGFloat, lineSpacing: CGFloat) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        let astr = buildRichAttributedString(text, font: font, boldFont: boldFont, color: .black, lineSpacing: lineSpacing)
        let fs = CTFramesetterCreateWithAttributedString(astr)
        let fit = CTFramesetterSuggestFrameSizeWithConstraints(fs, CFRange(location: 0, length: astr.length), nil, CGSize(width: max(width, 1), height: 4000), nil)
        return ceil(fit.height)
    }

    @discardableResult
    private static func drawRichText(
        _ text: String,
        font: PlatformFont,
        boldFont: PlatformFont,
        color: PlatformColor,
        x: CGFloat,
        topY: CGFloat,
        width: CGFloat,
        lineSpacing: CGFloat,
        in ctx: CGContext,
        pageH: CGFloat
    ) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        let astr = buildRichAttributedString(text, font: font, boldFont: boldFont, color: color, lineSpacing: lineSpacing)
        let fs = CTFramesetterCreateWithAttributedString(astr)
        let fit = CTFramesetterSuggestFrameSizeWithConstraints(fs, CFRange(location: 0, length: astr.length), nil, CGSize(width: max(width, 1), height: 4000), nil)
        let h = ceil(fit.height)
        let rect = CGRect(x: x, y: pageH - topY - h, width: max(width, 1), height: h + 2)
        let path = CGPath(rect: rect, transform: nil)
        let frame = CTFramesetterCreateFrame(fs, CFRange(location: 0, length: 0), path, nil)
        CTFrameDraw(frame, ctx)
        return h
    }

    private static func normalizeBullets(_ raw: String) -> String {
        raw.components(separatedBy: .newlines).map { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("- ") {
                return "• " + trimmed.dropFirst(2)
            }
            return line
        }.joined(separator: "\n")
    }

    private static func makeFont(family: String, size: CGFloat, bold: Bool) -> PlatformFont {
        PlatformGraphics.font(family: family, size: size, bold: bold)
    }

    private static func nsColor(hex: String) -> PlatformColor {
        PlatformGraphics.color(hex: hex)
    }
}

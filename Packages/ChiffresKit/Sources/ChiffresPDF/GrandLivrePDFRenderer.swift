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

/// Renders the annual Swiss cash-basis "Grand Livre & Compte de Résultat" PDF for tax declarations.
public enum GrandLivrePDFRenderer {
    public static func renderPDFData(report: GrandLivreReport, profile: BusinessProfile) -> Data {
        let pageW: CGFloat = 595.28
        let pageH: CGFloat = 841.89
        let mLeft: CGFloat = 42
        let mRight: CGFloat = 42
        let mTop: CGFloat = 46
        let mBottom: CGFloat = 46
        let contentW = pageW - mLeft - mRight

        var mediaBox = CGRect(x: 0, y: 0, width: pageW, height: pageH)
        let pdfData = NSMutableData()
        guard let consumer = CGDataConsumer(data: pdfData as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil)
        else { return Data() }

        let titleFont = PlatformGraphics.namedFont("HelveticaNeue-Bold", size: 15, boldFallback: true)
        let sectionFont = PlatformGraphics.namedFont("HelveticaNeue-Bold", size: 10.5, boldFallback: true)
        let boldFont = PlatformGraphics.namedFont("HelveticaNeue-Bold", size: 8.5, boldFallback: true)
        let regularFont = PlatformGraphics.namedFont("HelveticaNeue", size: 8.5, boldFallback: false)
        let smallFont = PlatformGraphics.namedFont("HelveticaNeue", size: 7.5, boldFallback: false)
        let textColor = PlatformGraphics.color(white: 0.1, alpha: 1.0)
        let mutedColor = PlatformGraphics.color(white: 0.42, alpha: 1.0)
        let incomeColor = PlatformGraphics.color(red: 0.07, green: 0.45, blue: 0.24, alpha: 1.0)
        let expenseColor = PlatformGraphics.color(red: 0.68, green: 0.14, blue: 0.14, alpha: 1.0)
        let ruleColor = CGColor(gray: 0.78, alpha: 1.0)
        let darkRule = CGColor(gray: 0.18, alpha: 1.0)

        var pageNum = 0

        func cgY(_ topY: CGFloat) -> CGFloat { pageH - topY }

        func drawLine(_ text: String, font: PlatformFont, color: PlatformColor, x: CGFloat, topY: CGFloat, w: CGFloat, align: NSTextAlignment = .left) {
            let ps = NSMutableParagraphStyle()
            ps.alignment = align
            ps.lineBreakMode = .byTruncatingTail
            let astr = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: ps])
            let fs = CTFramesetterCreateWithAttributedString(astr)
            let h = ceil(font.pointSize * 1.4)
            let path = CGPath(rect: CGRect(x: x, y: cgY(topY + h), width: max(w, 1), height: h + 2), transform: nil)
            CTFrameDraw(CTFramesetterCreateFrame(fs, CFRange(location: 0, length: 0), path, nil), ctx)
        }

        func drawRule(topY: CGFloat, color: CGColor = ruleColor, width: CGFloat = 0.5) {
            ctx.saveGState()
            ctx.setStrokeColor(color)
            ctx.setLineWidth(width)
            ctx.move(to: CGPoint(x: mLeft, y: cgY(topY)))
            ctx.addLine(to: CGPoint(x: pageW - mRight, y: cgY(topY)))
            ctx.strokePath()
            ctx.restoreGState()
        }

        func drawFooter() {
            drawRule(topY: pageH - mBottom + 8, color: ruleColor, width: 0.4)
            let footLeft = "\(profile.displayName) — Grand Livre \(report.year) (Comptabilité simplifiée)"
            drawLine(footLeft, font: smallFont, color: mutedColor, x: mLeft, topY: pageH - mBottom + 14, w: contentW * 0.75, align: .left)
            drawLine("Page \(pageNum)", font: smallFont, color: mutedColor, x: mLeft, topY: pageH - mBottom + 14, w: contentW, align: .right)
        }

        // Column X positions
        let cDateX = mLeft
        let cRefX = cDateX + 54
        let cDescX = cRefX + 46
        let cCatX = cDescX + 162
        let cIncX = cCatX + 86
        let cExpX = cIncX + 54
        let cBalX = cExpX + 54

        func drawLedgerHeader(atY y: CGFloat) -> CGFloat {
            drawRule(topY: y, color: darkRule, width: 0.75)
            let hy = y + 5
            drawLine("Date", font: boldFont, color: textColor, x: cDateX, topY: hy, w: 50)
            drawLine("Réf.", font: boldFont, color: textColor, x: cRefX, topY: hy, w: 44)
            drawLine("Description", font: boldFont, color: textColor, x: cDescX, topY: hy, w: 158)
            drawLine("Catégorie", font: boldFont, color: textColor, x: cCatX, topY: hy, w: 82)
            drawLine("Recette", font: boldFont, color: textColor, x: cIncX, topY: hy, w: 52, align: .right)
            drawLine("Dépense", font: boldFont, color: textColor, x: cExpX, topY: hy, w: 52, align: .right)
            drawLine("Solde", font: boldFont, color: textColor, x: cBalX, topY: hy, w: pageW - mRight - cBalX, align: .right)
            drawRule(topY: hy + 15, color: darkRule, width: 0.75)
            return hy + 20
        }

        // Start Page 1 — Header & Profit & Loss Summary
        ctx.beginPDFPage(nil)
        pageNum += 1
        var y = mTop

        drawLine("Grand Livre — Exercice \(report.year)", font: titleFont, color: textColor, x: mLeft, topY: y, w: contentW * 0.65)
        drawLine("Établi le \(SwissFormat.date(report.generatedAt))", font: smallFont, color: mutedColor, x: mLeft, topY: y + 4, w: contentW, align: .right)
        y += 22

        let profileLine = [profile.displayName, profile.address, "\(profile.zip) \(profile.city)"].filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.joined(separator: " • ")
        drawLine(profileLine, font: regularFont, color: mutedColor, x: mLeft, topY: y, w: contentW)
        y += 20

        // Profit & Loss Summary Box
        let boxH: CGFloat = 54
        ctx.saveGState()
        ctx.setFillColor(CGColor(gray: 0.96, alpha: 1.0))
        ctx.fill(CGRect(x: mLeft, y: cgY(y + boxH), width: contentW, height: boxH))
        ctx.setStrokeColor(ruleColor)
        ctx.setLineWidth(0.5)
        ctx.stroke(CGRect(x: mLeft, y: cgY(y + boxH), width: contentW, height: boxH))
        ctx.restoreGState()

        let third = contentW / 3.0
        drawLine("TOTAL RECETTES (\(report.incomeCount))", font: smallFont, color: mutedColor, x: mLeft + 12, topY: y + 10, w: third - 16)
        drawLine(SwissFormat.amount(report.totalIncomeCHF, currency: "CHF"), font: sectionFont, color: incomeColor, x: mLeft + 12, topY: y + 26, w: third - 16)

        drawLine("TOTAL DÉPENSES (\(report.expenseCount))", font: smallFont, color: mutedColor, x: mLeft + third + 12, topY: y + 10, w: third - 16)
        drawLine(SwissFormat.amount(report.totalExpensesCHF, currency: "CHF"), font: sectionFont, color: expenseColor, x: mLeft + third + 12, topY: y + 26, w: third - 16)

        drawLine("BÉNÉFICE NET (COMPTE DE RÉSULTAT)", font: smallFont, color: mutedColor, x: mLeft + third * 2 + 12, topY: y + 10, w: third - 16)
        drawLine(SwissFormat.amount(report.netProfitCHF, currency: "CHF"), font: sectionFont, color: textColor, x: mLeft + third * 2 + 12, topY: y + 26, w: third - 16)

        y += boxH + 18

        // Category breakdown (if expenses exist)
        if !report.categorySummaries.isEmpty {
            drawLine("Répartition des dépenses par catégorie", font: sectionFont, color: textColor, x: mLeft, topY: y, w: contentW)
            y += 16
            for cat in report.categorySummaries {
                drawLine(cat.categoryName, font: regularFont, color: textColor, x: mLeft + 6, topY: y, w: 220)
                drawLine("\(cat.count) écriture(s)", font: smallFont, color: mutedColor, x: mLeft + 240, topY: y + 1, w: 80)
                drawLine(String(format: "%.1f%%", cat.sharePercent), font: smallFont, color: mutedColor, x: mLeft + 340, topY: y + 1, w: 50, align: .right)
                drawLine(SwissFormat.amount(cat.totalCHF, currency: "CHF"), font: regularFont, color: textColor, x: mLeft, topY: y, w: contentW - 6, align: .right)
                y += 14
            }
            y += 12
        }

        // Chronological Journal
        drawLine("Journal des écritures (Recettes & Dépenses)", font: sectionFont, color: textColor, x: mLeft, topY: y, w: contentW)
        y += 16
        y = drawLedgerHeader(atY: y)

        let rowH: CGFloat = 14.5
        let maxY = pageH - mBottom - 20

        for (idx, entry) in report.entries.enumerated() {
            if y + rowH > maxY {
                drawFooter()
                ctx.endPDFPage()
                ctx.beginPDFPage(nil)
                pageNum += 1
                y = drawLedgerHeader(atY: mTop)
            }

            if idx % 2 == 1 {
                ctx.saveGState()
                ctx.setFillColor(CGColor(gray: 0.98, alpha: 1.0))
                ctx.fill(CGRect(x: mLeft, y: cgY(y + rowH - 2), width: contentW, height: rowH))
                ctx.restoreGState()
            }

            drawLine(SwissFormat.date(entry.date), font: regularFont, color: textColor, x: cDateX, topY: y, w: 52)
            drawLine(entry.reference, font: smallFont, color: mutedColor, x: cRefX, topY: y + 0.5, w: 44)
            drawLine(entry.description, font: regularFont, color: textColor, x: cDescX, topY: y, w: 158)
            drawLine(entry.categoryName, font: smallFont, color: mutedColor, x: cCatX, topY: y + 0.5, w: 82)
            if entry.incomeCHF > 0 {
                drawLine(SwissFormat.amount(entry.incomeCHF), font: regularFont, color: incomeColor, x: cIncX, topY: y, w: 52, align: .right)
            }
            if entry.expenseCHF > 0 {
                drawLine(SwissFormat.amount(entry.expenseCHF), font: regularFont, color: expenseColor, x: cExpX, topY: y, w: 52, align: .right)
            }
            drawLine(SwissFormat.amount(entry.runningBalanceCHF), font: regularFont, color: textColor, x: cBalX, topY: y, w: pageW - mRight - cBalX, align: .right)
            y += rowH
        }

        // Totals footer row
        if y + 24 > maxY {
            drawFooter()
            ctx.endPDFPage()
            ctx.beginPDFPage(nil)
            pageNum += 1
            y = mTop
        }
        drawRule(topY: y + 2, color: darkRule, width: 0.8)
        y += 8
        drawLine("TOTAL EXERCICE \(report.year)", font: boldFont, color: textColor, x: cDateX, topY: y, w: 240)
        drawLine(SwissFormat.amount(report.totalIncomeCHF), font: boldFont, color: incomeColor, x: cIncX, topY: y, w: 52, align: .right)
        drawLine(SwissFormat.amount(report.totalExpensesCHF), font: boldFont, color: expenseColor, x: cExpX, topY: y, w: 52, align: .right)
        drawLine(SwissFormat.amount(report.netProfitCHF), font: boldFont, color: textColor, x: cBalX, topY: y, w: pageW - mRight - cBalX, align: .right)

        drawFooter()
        ctx.endPDFPage()
        ctx.closePDF()
        return pdfData as Data
    }

    public static func renderPDFDocument(report: GrandLivreReport, profile: BusinessProfile) -> PDFDocument? {
        PDFDocument(data: renderPDFData(report: report, profile: profile))
    }
}

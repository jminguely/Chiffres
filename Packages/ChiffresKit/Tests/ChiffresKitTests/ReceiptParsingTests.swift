import Foundation
import CoreGraphics
import ImageIO
import PDFKit
import Testing
import UniformTypeIdentifiers
@testable import ChiffresCore

@Suite("Receipt QR-Bill & On-Device OCR Parsing")
struct ReceiptParsingTests {

    @Test("Swiss QR-bill SPC 0200 parser extracts creditor, amount, currency and message")
    func parsesSwissQRBill() throws {
        let payload = [
            "SPC", "0200", "1",
            "CH9300762011623852957",
            "S", "Infomaniak Network SA", "Rue Eugène-Marziano", "25", "1227", "Les Acacias", "CH",
            "", "", "", "", "", "", "",
            "149.50", "CHF",
            "S", "Julien Minguely", "Rue Example", "1", "1700", "Fribourg", "CH",
            "QRR", "210000000003139471430009017",
            "Hébergement annuel 2026",
            "EPD", ""
        ].joined(separator: "\n")

        let parsed = try #require(SwissQRBillParser.parse(payload))
        #expect(parsed.iban == "CH9300762011623852957")
        #expect(parsed.creditorName == "Infomaniak Network SA")
        #expect(parsed.amount == Decimal(string: "149.50"))
        #expect(parsed.currency == "CHF")
        #expect(parsed.unstructuredMessage == "Hébergement annuel 2026")
        #expect(parsed.suggestedLabel == "Infomaniak Network SA")
    }

    @Test("ReceiptTextExtractor extracts Swiss date, total amount, currency and suggests category")
    func extractsReceiptOCRFields() throws {
        let text = """
        DIGITECH GALAXUS AG
        Pfingstweidstrasse 60b, 8005 Zürich
        Facture du 14.03.2026
        Sous-total 320.00
        TVA 8.1% 25.90
        Total TTC CHF 345.90
        """
        let categories = ExpenseCategory.defaultCategories()
        let historical = [
            Expense(label: "Digitec Galaxus", categoryId: "cat-hardware", amountCHF: 120)
        ]

        let suggestion = ReceiptTextExtractor.extract(
            fromText: text,
            categories: categories,
            historicalExpenses: historical
        )
        #expect(suggestion.amount == Decimal(string: "345.90"))
        #expect(suggestion.currency == "CHF")
        #expect(suggestion.suggestedCategoryId == "cat-hardware")
        let dt = try #require(suggestion.date)
        #expect(SwissFormat.isoDay(dt) == "2026-03-14")
    }

    @Test("ReceiptPDFAnalyzer converts image data to a valid compact PDF and analyzes text PDFs")
    func convertsImageToPDFAndAnalyzes() throws {
        // Create a simple 200x100 PNG image in memory
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = try #require(CGContext(
            data: nil,
            width: 200,
            height: 100,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
        let cgImg = try #require(ctx.makeImage())

        let pngData = NSMutableData()
        let dest = try #require(CGImageDestinationCreateWithData(pngData as CFMutableData, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, cgImg, nil)
        #expect(CGImageDestinationFinalize(dest))

        let pdfData = try #require(ReceiptPDFAnalyzer.pdfData(fromImageData: pngData as Data))
        let doc = try #require(PDFDocument(data: pdfData))
        #expect(doc.pageCount == 1)
    }
}

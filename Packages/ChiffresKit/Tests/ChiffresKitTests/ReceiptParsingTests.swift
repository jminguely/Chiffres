import Foundation
import Testing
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
}

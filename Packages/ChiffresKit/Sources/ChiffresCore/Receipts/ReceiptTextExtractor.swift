import Foundation

/// On-device extracted suggestions from a scanned receipt or imported supplier PDF.
public struct ReceiptExtractionSuggestion: Sendable, Hashable {
    public var supplierLabel: String?
    public var date: Date?
    public var amount: Decimal?
    public var currency: String?
    public var notes: String?
    public var suggestedCategoryId: String?
    public var fromSwissQR: Bool

    public init(
        supplierLabel: String? = nil,
        date: Date? = nil,
        amount: Decimal? = nil,
        currency: String? = nil,
        notes: String? = nil,
        suggestedCategoryId: String? = nil,
        fromSwissQR: Bool = false
    ) {
        self.supplierLabel = supplierLabel
        self.date = date
        self.amount = amount
        self.currency = currency
        self.notes = notes
        self.suggestedCategoryId = suggestedCategoryId
        self.fromSwissQR = fromSwissQR
    }
}

/// Swiss-aware heuristics for extracting supplier, date, total amount, currency, and category from OCR text or QR data.
public enum ReceiptTextExtractor {
    public static func extract(
        fromText rawText: String,
        qrData: SwissQRBillData? = nil,
        categories: [ExpenseCategory] = [],
        historicalExpenses: [Expense] = []
    ) -> ReceiptExtractionSuggestion {
        var result = ReceiptExtractionSuggestion()
        let textDate = extractDate(from: rawText)
        let textAmountAndCurrency = extractAmountAndCurrency(from: rawText)
        let textSupplier = extractSupplierName(from: rawText)

        if let qr = qrData {
            result.fromSwissQR = true
            result.supplierLabel = qr.suggestedLabel
            result.amount = qr.amount ?? textAmountAndCurrency?.amount
            result.currency = qr.currency
            result.date = textDate
            let notes = qr.suggestedNotes
            result.notes = notes.isEmpty ? nil : notes
        } else {
            result.fromSwissQR = false
            result.supplierLabel = textSupplier
            result.date = textDate
            result.amount = textAmountAndCurrency?.amount
            result.currency = textAmountAndCurrency?.currency
        }

        let searchHint = [result.supplierLabel, result.notes, String(rawText.prefix(400))]
            .compactMap { $0 }.joined(separator: " ")

        result.suggestedCategoryId = ReceiptCategorySuggester.suggestCategory(
            supplierHint: searchHint,
            categories: categories,
            historicalExpenses: historicalExpenses
        )
        return result
    }

    public static func extractSupplierName(from rawText: String) -> String? {
        let lines = rawText.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let skipPrefixes = [
            "facture", "invoice", "rechnung", "quittance", "reçu", "receipt",
            "ticket", "beleg", "date", "datum", "page", "tva", "mwst", "uid",
            "che-", "iban", "www.", "http", "tel", "tél", "+41", "0041"
        ]
        for line in lines.prefix(8) {
            let lower = line.lowercased()
            if line.count < 2 || line.count > 64 { continue }
            if skipPrefixes.contains(where: { lower.hasPrefix($0) }) { continue }
            let letters = line.unicodeScalars.filter { CharacterSet.letters.contains($0) }.count
            if letters < 2 { continue }
            return line
        }
        return nil
    }

    public static func extractDate(from rawText: String) -> Date? {
        let cal = Calendar(identifier: .gregorian)
        let minYear = 2015, maxYear = cal.component(.year, from: Date()) + 1

        if let regex = try? NSRegularExpression(pattern: #"\b(\d{1,2})[./-](\d{1,2})[./-](20\d{2}|\d{2})\b"#) {
            let ns = rawText as NSString
            for m in regex.matches(in: rawText, range: NSRange(location: 0, length: ns.length)) where m.numberOfRanges == 4 {
                let d = Int(ns.substring(with: m.range(at: 1))) ?? 0
                let mo = Int(ns.substring(with: m.range(at: 2))) ?? 0
                var yr = Int(ns.substring(with: m.range(at: 3))) ?? 0
                if yr < 100 { yr += 2000 }
                if (1...31).contains(d), (1...12).contains(mo), (minYear...maxYear).contains(yr) {
                    if let dt = cal.date(from: DateComponents(year: yr, month: mo, day: d, hour: 12)) { return dt }
                }
            }
        }
        if let regex = try? NSRegularExpression(pattern: #"\b(20\d{2})-(\d{2})-(\d{2})\b"#) {
            let ns = rawText as NSString
            if let m = regex.firstMatch(in: rawText, range: NSRange(location: 0, length: ns.length)), m.numberOfRanges == 4 {
                let yr = Int(ns.substring(with: m.range(at: 1))) ?? 0
                let mo = Int(ns.substring(with: m.range(at: 2))) ?? 0
                let d = Int(ns.substring(with: m.range(at: 3))) ?? 0
                if (1...31).contains(d), (1...12).contains(mo), (minYear...maxYear).contains(yr) {
                    if let dt = cal.date(from: DateComponents(year: yr, month: mo, day: d, hour: 12)) { return dt }
                }
            }
        }
        return nil
    }
}

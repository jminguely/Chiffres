import Foundation

public extension ReceiptTextExtractor {
    static func extractAmountAndCurrency(from rawText: String) -> (amount: Decimal, currency: String)? {
        let lines = rawText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let detectedCurrency = detectCurrency(in: rawText)
        let totalKeywords = [
            "total ttc", "total à payer", "montant à payer", "à payer", "net à payer",
            "amount due", "total due", "grand total", "gesamttotal", "gesamtbetrag",
            "zu zahlen", "endbetrag", "total chf", "total eur", "total"
        ]

        var bestTotal: (amount: Decimal, currency: String, priority: Int)?

        for line in lines {
            let lower = line.lowercased()
            if lower.contains("sous-total") || lower.contains("subtotal") || lower.contains("zwischensumme") {
                continue
            }
            for (idx, kw) in totalKeywords.enumerated() where lower.contains(kw) {
                if let lastAmt = extractNumericAmounts(in: line).last, lastAmt > 0 {
                    let lineCurrency = detectCurrency(in: line) ?? detectedCurrency ?? "CHF"
                    let priority = totalKeywords.count - idx
                    if bestTotal == nil || priority > bestTotal!.priority || (priority == bestTotal!.priority && lastAmt > bestTotal!.amount) {
                        bestTotal = (lastAmt, lineCurrency, priority)
                    }
                }
                break
            }
        }
        if let best = bestTotal { return (best.amount, best.currency) }

        let currPattern = #"(?:(CHF|EUR|USD|Fr\.?|SFr\.?|€|\$)\s*([0-9][0-9'’\s.,]*[.,]\d{2})|([0-9][0-9'’\s.,]*[.,]\d{2})\s*(CHF|EUR|USD|Fr\.?|SFr\.?|€|\$))"#
        if let regex = try? NSRegularExpression(pattern: currPattern, options: [.caseInsensitive]) {
            let ns = rawText as NSString
            var maxCandidate: (Decimal, String)?
            for m in regex.matches(in: rawText, range: NSRange(location: 0, length: ns.length)) {
                let rawCurr = m.range(at: 1).location != NSNotFound
                    ? ns.substring(with: m.range(at: 1))
                    : (m.range(at: 4).location != NSNotFound ? ns.substring(with: m.range(at: 4)) : "")
                let rawNum = m.range(at: 2).location != NSNotFound
                    ? ns.substring(with: m.range(at: 2))
                    : (m.range(at: 3).location != NSNotFound ? ns.substring(with: m.range(at: 3)) : "")
                let val = parseReceiptNumber(rawNum)
                guard val > 0 && val < 1_000_000 else { continue }
                let curr = normalizeCurrencyToken(rawCurr) ?? detectedCurrency ?? "CHF"
                if maxCandidate == nil || val > maxCandidate!.0 { maxCandidate = (val, curr) }
            }
            if let found = maxCandidate { return found }
        }
        return nil
    }

    private static func extractNumericAmounts(in line: String) -> [Decimal] {
        let pattern = #"\b\d{1,3}(?:['’\s]\d{3})*[.,]\d{2}\b|\b\d+[.,]\d{2}\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = line as NSString
        return regex.matches(in: line, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            let val = parseReceiptNumber(ns.substring(with: m.range))
            return val > 0 && val < 1_000_000 ? val : nil
        }
    }

    private static func parseReceiptNumber(_ raw: String) -> Decimal {
        var cleaned = raw
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "’", with: "")
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\u{00A0}", with: "")
        if cleaned.contains(",") && cleaned.contains(".") {
            if let c = cleaned.lastIndex(of: ","), let d = cleaned.lastIndex(of: "."), c > d {
                cleaned = cleaned.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
            } else {
                cleaned = cleaned.replacingOccurrences(of: ",", with: "")
            }
        } else if cleaned.contains(",") {
            cleaned = cleaned.replacingOccurrences(of: ",", with: ".")
        }
        return Decimal(string: cleaned) ?? 0
    }

    private static func detectCurrency(in text: String) -> String? {
        let upper = text.uppercased()
        if upper.contains("CHF") || upper.contains("SFR") || text.contains("Fr.") { return "CHF" }
        if upper.contains("EUR") || text.contains("€") { return "EUR" }
        if upper.contains("USD") || text.contains("$") { return "USD" }
        return nil
    }

    private static func normalizeCurrencyToken(_ raw: String) -> String? {
        let u = raw.trimmingCharacters(in: .whitespaces).uppercased()
        if u.hasPrefix("CHF") || u.hasPrefix("FR") || u.hasPrefix("SFR") { return "CHF" }
        if u.hasPrefix("EUR") || u == "€" { return "EUR" }
        if u.hasPrefix("USD") || u == "$" { return "USD" }
        return nil
    }
}

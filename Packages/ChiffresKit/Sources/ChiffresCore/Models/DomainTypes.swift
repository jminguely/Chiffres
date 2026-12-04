import Foundation

// MARK: - Core Enums

public enum DocumentKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case estimate
    case invoice

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .estimate: return "Estimate"
        case .invoice: return "Invoice"
        }
    }
}

public enum DocumentStatus: String, Codable, CaseIterable, Sendable, Identifiable {
    case draft
    case sent
    case validated
    case declined
    case expired
    case partiallyPaid = "partially_paid"
    case paid
    case cancelled

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .draft: return "Draft"
        case .sent: return "Sent"
        case .validated: return "Validated"
        case .declined: return "Declined"
        case .expired: return "Expired"
        case .partiallyPaid: return "Partially Paid"
        case .paid: return "Paid"
        case .cancelled: return "Cancelled"
        }
    }
}

public enum DocumentLanguage: String, Codable, CaseIterable, Sendable, Identifiable {
    case fr
    case en
    case de

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .fr: return "Français"
        case .en: return "English"
        case .de: return "Deutsch"
        }
    }
}

public enum LineItemKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case cost
    case group
    case title
    case subtotal
    case dynamicCost = "dynamic_cost"
    case note
    case pageBreak = "page_break"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .cost: return "Line Item"
        case .group: return "Group"
        case .title: return "Section Title"
        case .subtotal: return "Subtotal"
        case .dynamicCost: return "Percentage Adjustment"
        case .note: return "Note"
        case .pageBreak: return "Page Break"
        }
    }
}

public enum DynamicPercentageMode: String, Codable, CaseIterable, Sendable {
    case add
    case subtract
}

public enum DynamicPercentageScope: String, Codable, CaseIterable, Sendable {
    case precedingSection = "preceding_section"
    case documentSoFar = "document_so_far"
}

public enum RecurringInterval: String, Codable, CaseIterable, Sendable, Identifiable {
    case monthly
    case quarterly
    case yearly

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .monthly: return "Monthly"
        case .quarterly: return "Quarterly"
        case .yearly: return "Yearly"
        }
    }

    public func nextDate(from date: Date, calendar: Calendar = .current) -> Date {
        switch self {
        case .monthly:
            return calendar.date(byAdding: .month, value: 1, to: date) ?? date
        case .quarterly:
            return calendar.date(byAdding: .month, value: 3, to: date) ?? date
        case .yearly:
            return calendar.date(byAdding: .year, value: 1, to: date) ?? date
        }
    }
}

// MARK: - Swiss Formatting & Decimal Helpers

public enum SwissFormat {
    /// Formats a Decimal using Swiss apostrophe thousands separator and 2 decimals, e.g. `1'200.00`.
    public static func amount(_ value: Decimal, currency: String? = nil) -> String {
        let rounded = value.rounded(scale: 2)
        let isNegative = rounded < 0
        let absVal = isNegative ? -rounded : rounded

        let number = NSDecimalNumber(decimal: absVal)
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = "'"
        formatter.decimalSeparator = "."
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        formatter.usesGroupingSeparator = true

        let body = formatter.string(from: number) ?? String(format: "%.2f", number.doubleValue)
        let signed = isNegative ? "-\(body)" : body
        if let currency, !currency.isEmpty {
            return "\(currency) \(signed)"
        }
        return signed
    }

    /// Formats a quantity cleanly: e.g. `05:00 h` for hourly durations, `1` for whole numbers, `1.5` for decimals.
    public static func quantity(_ qty: Decimal, unit: String?, durationSeconds: Int? = nil) -> String {
        let trimmedUnit = unit?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmedUnit == "h" || durationSeconds != nil {
            let totalSeconds: Int
            if let durationSeconds {
                totalSeconds = durationSeconds
            } else {
                totalSeconds = Int((NSDecimalNumber(decimal: qty).doubleValue * 3600.0).rounded())
            }
            let hours = totalSeconds / 3600
            let minutes = (abs(totalSeconds) % 3600) / 60
            return String(format: "%02d:%02d h", hours, minutes)
        }
        let d = NSDecimalNumber(decimal: qty).doubleValue
        let qtyStr: String
        if abs(d - d.rounded()) < 0.0001 {
            qtyStr = String(Int(d.rounded()))
        } else {
            let formatter = NumberFormatter()
            formatter.numberStyle = .decimal
            formatter.decimalSeparator = "."
            formatter.minimumFractionDigits = 0
            formatter.maximumFractionDigits = 3
            qtyStr = formatter.string(from: NSDecimalNumber(decimal: qty)) ?? "\(qty)"
        }
        if trimmedUnit.isEmpty || trimmedUnit == "1" {
            return qtyStr
        }
        return "\(qtyStr) \(trimmedUnit)"
    }

    /// Formats a date as Swiss `DD.MM.YYYY`.
    public static func date(_ date: Date) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "fr_CH")
        df.dateFormat = "dd.MM.yyyy"
        return df.string(from: date)
    }

    /// Formats a date as short `DD.MM.YY` for bulleted time logs.
    public static func shortDate(_ date: Date) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "fr_CH")
        df.dateFormat = "dd.MM.yy"
        return df.string(from: date)
    }

    /// Formats a duration in seconds as `HH:MM h` (e.g. `05:00 h`).
    public static func duration(_ seconds: Int) -> String {
        let hours = seconds / 3600
        let minutes = (abs(seconds) % 3600) / 60
        return String(format: "%02d:%02d h", hours, minutes)
    }

    /// Formats a duration in seconds as compact editable `H:MM` (e.g. `1:30`, `0:45`).
    public static func durationInput(_ seconds: Int) -> String {
        let clamped = max(0, seconds)
        let hours = clamped / 3600
        let minutes = (clamped % 3600) / 60
        return String(format: "%d:%02d", hours, minutes)
    }

    /// Parses flexible duration inputs into positive seconds: `1:30`, `01:30`, `1h30`, `1h 30m`, `45m`, `1.5`, `1,5`, `2`.
    /// Returns `nil` if the input is invalid or resolves to `<= 0` seconds.
    public static func parseDurationSeconds(_ input: String) -> Int? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return nil }

        let totalSeconds: Int
        if trimmed.contains(":") {
            let parts = trimmed.split(separator: ":", omittingEmptySubsequences: false)
            guard parts.count == 2 else { return nil }
            let hStr = parts[0].trimmingCharacters(in: .whitespaces)
            let mStr = parts[1].trimmingCharacters(in: .whitespaces)
            guard !(hStr.isEmpty && mStr.isEmpty) else { return nil }
            guard hStr.allSatisfy(\.isNumber), mStr.allSatisfy(\.isNumber) else { return nil }
            let h = hStr.isEmpty ? 0 : (Int(hStr) ?? -1)
            let m = mStr.isEmpty ? 0 : (Int(mStr) ?? -1)
            guard h >= 0, m >= 0 else { return nil }
            totalSeconds = (h * 60 + m) * 60
        } else if trimmed.contains("h") {
            let parts = trimmed.split(separator: "h", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { return nil }
            let hStr = parts[0].trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
            guard !hStr.isEmpty, let h = Double(hStr), h.isFinite, h >= 0 else { return nil }

            var mPart = parts[1].trimmingCharacters(in: .whitespaces)
            for suffix in ["mins", "min", "m"] {
                if mPart.hasSuffix(suffix) {
                    mPart = String(mPart.dropLast(suffix.count)).trimmingCharacters(in: .whitespaces)
                    break
                }
            }
            let m: Double
            if mPart.isEmpty {
                m = 0
            } else {
                let normalizedM = mPart.replacingOccurrences(of: ",", with: ".")
                guard let parsedM = Double(normalizedM), parsedM.isFinite, parsedM >= 0 else { return nil }
                m = parsedM
            }
            totalSeconds = Int((h * 3600.0 + m * 60.0).rounded())
        } else if trimmed.hasSuffix("mins") || trimmed.hasSuffix("min") || trimmed.hasSuffix("m") {
            var numStr = trimmed
            for suffix in ["mins", "min", "m"] {
                if numStr.hasSuffix(suffix) {
                    numStr = String(numStr.dropLast(suffix.count)).trimmingCharacters(in: .whitespaces)
                    break
                }
            }
            let normalized = numStr.replacingOccurrences(of: ",", with: ".")
            guard !normalized.isEmpty, let mins = Double(normalized), mins.isFinite, mins >= 0 else { return nil }
            totalSeconds = Int((mins * 60.0).rounded())
        } else {
            let normalized = trimmed.replacingOccurrences(of: ",", with: ".")
            guard let hours = Double(normalized), hours.isFinite, hours >= 0 else { return nil }
            totalSeconds = Int((hours * 3600.0).rounded())
        }

        return totalSeconds > 0 ? totalSeconds : nil
    }

    /// Formats a date as ISO `YYYY-MM-DD` for deterministic SQLite storage.
    public static func isoDay(_ date: Date) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone.current
        df.dateFormat = "yyyy-MM-dd"
        return df.string(from: date)
    }

    public static func parseISODay(_ str: String) -> Date? {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone.current
        df.dateFormat = "yyyy-MM-dd"
        return df.date(from: str)
    }

    /// Formats a sequence number with zero-padding (e.g. `81` -> `00081`).
    public static func documentNumber(_ number: Int, padding: Int = 5) -> String {
        String(format: "%0\(max(1, padding))d", number)
    }
}

public extension Decimal {
    func rounded(scale: Int = 2, mode: NSDecimalNumber.RoundingMode = .plain) -> Decimal {
        var input = self
        var result = Decimal()
        NSDecimalRound(&result, &input, scale, mode)
        return result
    }

    /// Rounds to the nearest 0.05 CHF (Swiss Rappen rounding).
    func roundedToFiveCentimes() -> Decimal {
        let twenty = Decimal(20)
        return (self * twenty).rounded(scale: 0) / twenty
    }

    var doubleValue: Double {
        NSDecimalNumber(decimal: self).doubleValue
    }

    var exactString: String {
        NSDecimalNumber(decimal: self).stringValue
    }

    static func parse(_ string: String?) -> Decimal {
        guard let raw = string?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return .zero
        }
        let normalized = raw.replacingOccurrences(of: "'", with: "").replacingOccurrences(of: ",", with: ".")
        return Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")) ?? .zero
    }
}

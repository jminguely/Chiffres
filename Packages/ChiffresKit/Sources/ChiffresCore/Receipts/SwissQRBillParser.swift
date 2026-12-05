import Foundation

/// Parsed representation of a SIX Swiss QR-bill payload (SPC 0200).
public struct SwissQRBillData: Sendable, Hashable {
    public let iban: String
    public let creditorName: String
    public let creditorAddress: String
    public let creditorPostalCode: String
    public let creditorCity: String
    public let creditorCountry: String
    public let amount: Decimal?
    public let currency: String
    public let referenceType: String
    public let reference: String
    public let unstructuredMessage: String
    public let billingInformation: String

    /// Suggested human-readable expense label (creditor name + optional short message).
    public var suggestedLabel: String {
        let name = creditorName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "Swiss QR Invoice" : name
    }

    /// Suggested notes combining unstructured message and reference number.
    public var suggestedNotes: String {
        var parts: [String] = []
        let msg = unstructuredMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        if !msg.isEmpty { parts.append(msg) }
        let ref = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        if !ref.isEmpty { parts.append("Ref: \(ref)") }
        return parts.joined(separator: " • ")
    }
}

/// Parses standard Swiss Payment Code (SPC 0200) QR-bill payloads on-device.
public enum SwissQRBillParser {
    public static func parse(_ rawPayload: String) -> SwissQRBillData? {
        let normalized = rawPayload
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        guard lines.count >= 28 else { return nil }

        // Header: SPC / 0200 / 1
        guard lines[0].trimmingCharacters(in: .whitespaces) == "SPC",
              lines[1].trimmingCharacters(in: .whitespaces).hasPrefix("02"),
              lines[2].trimmingCharacters(in: .whitespaces) == "1" else {
            return nil
        }

        func field(_ index: Int) -> String {
            guard index < lines.count else { return "" }
            return lines[index].trimmingCharacters(in: .whitespaces)
        }

        let iban = field(3)
        guard !iban.isEmpty else { return nil }

        // Creditor block (lines 4..10)
        let addrType = field(4) // S (structured) or K (combined)
        let creditorName = field(5)
        let line1 = field(6)
        let line2 = field(7)
        let postal = field(8)
        let city = field(9)
        let country = field(10)

        let creditorAddress: String
        if addrType == "S" {
            creditorAddress = [line1, line2].filter { !$0.isEmpty }.joined(separator: " ")
        } else {
            creditorAddress = [line1, line2].filter { !$0.isEmpty }.joined(separator: ", ")
        }

        // Amount & Currency (lines 18..19)
        let amountStr = field(18)
        let amount: Decimal? = amountStr.isEmpty ? nil : {
            let parsed = Decimal.parse(amountStr)
            return parsed > 0 ? parsed : nil
        }()
        let currency = field(19).isEmpty ? "CHF" : field(19).uppercased()

        // Reference (lines 27..28) & Additional info (lines 29..31)
        let refType = field(27)
        let ref = field(28)
        let message = field(29)
        let billingInfo = lines.count > 31 ? field(31) : ""

        return SwissQRBillData(
            iban: iban,
            creditorName: creditorName,
            creditorAddress: creditorAddress,
            creditorPostalCode: postal,
            creditorCity: city,
            creditorCountry: country,
            amount: amount,
            currency: currency,
            referenceType: refType,
            reference: ref,
            unstructuredMessage: message,
            billingInformation: billingInfo
        )
    }
}

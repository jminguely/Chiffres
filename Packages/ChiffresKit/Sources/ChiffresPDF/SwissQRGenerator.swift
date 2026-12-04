import Foundation
import CoreGraphics
import CoreImage
import ChiffresCore

/// Generates official SIX Swiss QR-bill (SPC 0200) payloads and renders crisp vector-scaled QR codes with the Swiss Cross overlay.
public enum SwissQRGenerator {
    public struct PayloadInput: Sendable {
        public var iban: String
        public var creditorName: String
        public var creditorAddress: String
        public var creditorZip: String
        public var creditorCity: String
        public var creditorCountry: String
        public var amount: Decimal?
        public var currency: String // "CHF" or "EUR"
        public var debtorName: String
        public var debtorAddress: String
        public var debtorZip: String
        public var debtorCity: String
        public var debtorCountry: String
        public var unstructuredMessage: String

        public init(
            iban: String,
            creditorName: String,
            creditorAddress: String,
            creditorZip: String,
            creditorCity: String,
            creditorCountry: String = "CH",
            amount: Decimal?,
            currency: String = "CHF",
            debtorName: String = "",
            debtorAddress: String = "",
            debtorZip: String = "",
            debtorCity: String = "",
            debtorCountry: String = "CH",
            unstructuredMessage: String = ""
        ) {
            self.iban = iban
            self.creditorName = creditorName
            self.creditorAddress = creditorAddress
            self.creditorZip = creditorZip
            self.creditorCity = creditorCity
            self.creditorCountry = creditorCountry
            self.amount = amount
            self.currency = currency
            self.debtorName = debtorName
            self.debtorAddress = debtorAddress
            self.debtorZip = debtorZip
            self.debtorCity = debtorCity
            self.debtorCountry = debtorCountry
            self.unstructuredMessage = unstructuredMessage
        }
    }

    /// Builds a spec-compliant SIX Swiss Payment Standards (SPC 0200 v2.x) QR payload string.
    public static func buildPayload(_ input: PayloadInput) -> String {
        let cleanIBAN = input.iban.replacingOccurrences(of: " ", with: "").uppercased()
        let cur = (input.currency.uppercased() == "EUR") ? "EUR" : "CHF"
        let amountStr: String
        if let amt = input.amount, amt > 0 {
            amountStr = String(format: "%.2f", amt.rounded(scale: 2).doubleValue)
        } else {
            amountStr = ""
        }

        let cleanCredCountry = input.creditorCountry.isEmpty ? "CH" : String(input.creditorCountry.prefix(2)).uppercased()
        let hasDebtor = !input.debtorName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let cleanDebCountry = input.debtorCountry.isEmpty ? "CH" : String(input.debtorCountry.prefix(2)).uppercased()

        let creditorLine2 = [input.creditorZip, input.creditorCity].filter { !$0.isEmpty }.joined(separator: " ")
        let debtorLine2 = [input.debtorZip, input.debtorCity].filter { !$0.isEmpty }.joined(separator: " ")

        let lines: [String] = [
            "SPC",                                  // 1. QRType
            "0200",                                 // 2. Version
            "1",                                    // 3. Coding (UTF-8)
            cleanIBAN,                              // 4. IBAN
            "K",                                    // 5. Creditor Address Type (Combined)
            sanitize(input.creditorName, max: 70),  // 6. Creditor Name
            sanitize(input.creditorAddress, max: 70), // 7. Creditor Address Line 1
            sanitize(creditorLine2, max: 70),       // 8. Creditor Address Line 2 (ZIP + City)
            "",                                     // 9. Unused for K
            "",                                     // 10. Unused for K
            cleanCredCountry,                       // 11. Creditor Country
            "", "", "", "", "", "", "",             // 12-18. Ultimate Creditor (unused)
            amountStr,                              // 19. Amount
            cur,                                    // 20. Currency
            hasDebtor ? "K" : "",                   // 21. Debtor Address Type
            hasDebtor ? sanitize(input.debtorName, max: 70) : "",
            hasDebtor ? sanitize(input.debtorAddress, max: 70) : "",
            hasDebtor ? sanitize(debtorLine2, max: 70) : "",
            "",
            "",
            hasDebtor ? cleanDebCountry : "",
            "NON",                                  // 28. Reference Type (Non-structured for regular IBAN)
            "",                                     // 29. Reference
            sanitize(input.unstructuredMessage, max: 140), // 30. Unstructured Message
            "EPD"                                   // 31. Trailer
        ]
        return lines.joined(separator: "\r\n")
    }

    /// Draws the Swiss QR code with crisp un-blurred modules and centered Swiss Cross directly into a CoreGraphics context.
    public static func draw(payload: String, in context: CGContext, rect: CGRect) {
        guard let data = payload.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator")
        else { return }

        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")

        guard let ciImage = filter.outputImage else { return }

        // Render QR at crisp integer scale via CIContext
        let extent = ciImage.extent.integral
        let scale = max(8.0, ceil(rect.width * 4.0 / max(extent.width, 1.0)))
        let transformed = ciImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))

        let ciContext = CIContext(options: [.useSoftwareRenderer: false])
        guard let cgImage = ciContext.createCGImage(transformed, from: transformed.extent) else { return }

        context.saveGState()
        context.interpolationQuality = .none
        context.draw(cgImage, in: rect)

        // Draw Swiss Cross emblem in exact center (~15.2% of QR width, matching SIX 7mm/46mm ratio)
        let emblemSize = rect.width * (7.0 / 46.0)
        let cx = rect.midX
        let cy = rect.midY
        let outerRect = CGRect(x: cx - emblemSize / 2, y: cy - emblemSize / 2, width: emblemSize, height: emblemSize)

        // White quiet frame around emblem
        let borderPad = emblemSize * 0.12
        context.setFillColor(CGColor(gray: 1.0, alpha: 1.0))
        context.fill(outerRect.insetBy(dx: -borderPad, dy: -borderPad))

        // Black Swiss badge square
        context.setFillColor(CGColor(gray: 0.0, alpha: 1.0))
        context.fill(outerRect)

        // Centered white Swiss cross (proportions: arm length 60%, arm thickness 20%)
        let armLength = emblemSize * 0.62
        let armThickness = emblemSize * 0.21
        context.setFillColor(CGColor(gray: 1.0, alpha: 1.0))
        context.fill(CGRect(x: cx - armLength / 2, y: cy - armThickness / 2, width: armLength, height: armThickness))
        context.fill(CGRect(x: cx - armThickness / 2, y: cy - armLength / 2, width: armThickness, height: armLength))

        context.restoreGState()
    }

    private static func sanitize(_ text: String, max: Int) -> String {
        let singleLine = text
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return String(singleLine.prefix(max))
    }
}

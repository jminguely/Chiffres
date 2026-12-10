import Foundation

// MARK: - Rich Text Spans (Inline Bold / Italic / Underline / Size / Color + Dynamic Tags)

/// A styled text span inside a Rich Text canvas block. Supports inline formatting (e.g. bold client name)
/// and `{tag}` placeholders resolved dynamically at render time.
public struct RichTextRun: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var text: String
    public var isBold: Bool
    public var isItalic: Bool
    public var isUnderline: Bool
    public var fontSizePt: Double?
    public var colorHex: String?

    public init(
        id: String = UUID().uuidString,
        text: String,
        isBold: Bool = false,
        isItalic: Bool = false,
        isUnderline: Bool = false,
        fontSizePt: Double? = nil,
        colorHex: String? = nil
    ) {
        self.id = id
        self.text = text
        self.isBold = isBold
        self.isItalic = isItalic
        self.isUnderline = isUnderline
        self.fontSizePt = fontSizePt
        self.colorHex = colorHex
    }
}

// MARK: - Dynamic Tag Catalog

public struct LayoutTagItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let label: String
    public let token: String
    public let category: LayoutTagCategory

    public init(label: String, token: String, category: LayoutTagCategory) {
        self.id = token
        self.label = label
        self.token = token
        self.category = category
    }
}

public enum LayoutTagCategory: String, CaseIterable, Identifiable, Sendable {
    case client = "Client / Recipient"
    case sender = "Sender / Studio"
    case document = "Document"
    case voucher = "Voucher"

    public var id: String { rawValue }
}

public enum LayoutTagCatalog {
    public static let documentTags: [LayoutTagItem] = [
        // Client
        LayoutTagItem(label: "Company / Organization", token: "{client.organization}", category: .client),
        LayoutTagItem(label: "Contact Person", token: "{client.contact}", category: .client),
        LayoutTagItem(label: "Client Display Name", token: "{client.name}", category: .client),
        LayoutTagItem(label: "Street Address", token: "{client.street}", category: .client),
        LayoutTagItem(label: "ZIP Code", token: "{client.zip}", category: .client),
        LayoutTagItem(label: "City", token: "{client.city}", category: .client),
        LayoutTagItem(label: "Country", token: "{client.country}", category: .client),
        LayoutTagItem(label: "Full Address Block", token: "{client.fullAddress}", category: .client),

        // Sender
        LayoutTagItem(label: "Business / Sender Name", token: "{sender.name}", category: .sender),
        LayoutTagItem(label: "Sender Street", token: "{sender.street}", category: .sender),
        LayoutTagItem(label: "Sender ZIP", token: "{sender.zip}", category: .sender),
        LayoutTagItem(label: "Sender City", token: "{sender.city}", category: .sender),
        LayoutTagItem(label: "Sender Country", token: "{sender.country}", category: .sender),
        LayoutTagItem(label: "Sender Email", token: "{sender.email}", category: .sender),
        LayoutTagItem(label: "Sender Phone", token: "{sender.phone}", category: .sender),
        LayoutTagItem(label: "Sender Website", token: "{sender.website}", category: .sender),

        // Document
        LayoutTagItem(label: "Document Kind (Facture / Offre)", token: "{document.kind}", category: .document),
        LayoutTagItem(label: "Document Number", token: "{document.number}", category: .document),
        LayoutTagItem(label: "Document Title", token: "{document.title}", category: .document),
        LayoutTagItem(label: "Project Name", token: "{project.name}", category: .document),
        LayoutTagItem(label: "Project & Title Lead", token: "{project.lead}", category: .document),
        LayoutTagItem(label: "City & Date (Fribourg, le ...)", token: "{document.cityDate}", category: .document),
        LayoutTagItem(label: "Issue Date", token: "{document.date}", category: .document),
        LayoutTagItem(label: "Due Date", token: "{document.dueDate}", category: .document),
        LayoutTagItem(label: "Payment Terms (Days)", token: "{document.paymentDays}", category: .document),
        LayoutTagItem(label: "Grand Total", token: "{total}", category: .document),
        LayoutTagItem(label: "Current Page", token: "{page}", category: .document),
        LayoutTagItem(label: "Total Pages", token: "{pages}", category: .document)
    ]

    public static let voucherTags: [LayoutTagItem] = [
        // Voucher
        LayoutTagItem(label: "Eyebrow (BON CADEAU)", token: "{voucher.eyebrow}", category: .voucher),
        LayoutTagItem(label: "Hero Headline (Service or CHF)", token: "{voucher.headline}", category: .voucher),
        LayoutTagItem(label: "Service Name", token: "{voucher.service}", category: .voucher),
        LayoutTagItem(label: "Voucher Amount (CHF)", token: "{voucher.amount}", category: .voucher),
        LayoutTagItem(label: "Recipient Name", token: "{voucher.recipient}", category: .voucher),
        LayoutTagItem(label: "Buyer Name", token: "{voucher.buyer}", category: .voucher),
        LayoutTagItem(label: "Voucher Code", token: "{voucher.code}", category: .voucher),
        LayoutTagItem(label: "Valid Until Date", token: "{voucher.validUntil}", category: .voucher),
        LayoutTagItem(label: "Studio Contact Line", token: "{voucher.contact}", category: .voucher),

        // Sender
        LayoutTagItem(label: "Studio / Business Name", token: "{sender.name}", category: .sender),
        LayoutTagItem(label: "Sender Email", token: "{sender.email}", category: .sender),
        LayoutTagItem(label: "Sender Phone", token: "{sender.phone}", category: .sender),
        LayoutTagItem(label: "Sender Website", token: "{sender.website}", category: .sender)
    ]
}

// MARK: - Smart Rich Text Tag Resolver with Empty-Line Collapsing

public enum RichTextTagResolver {
    private static let tagRegex = try! NSRegularExpression(pattern: "\\{[a-zA-Z0-9_.]+\\}")

    /// Resolves `{tag}` tokens inside `[RichTextRun]` while optionally collapsing lines whose tags all resolved to empty.
    public static func resolve(
        runs: [RichTextRun],
        tokens: [String: String],
        collapseEmptyTagLines: Bool = true
    ) -> [RichTextRun] {
        // Split runs into logical lines preserving per-run styling
        var lines: [[RichTextRun]] = [[]]
        for run in runs {
            let parts = run.text.components(separatedBy: "\n")
            for (idx, part) in parts.enumerated() {
                if idx > 0 {
                    lines.append([])
                }
                if !part.isEmpty {
                    var copy = run
                    copy.text = part
                    lines[lines.count - 1].append(copy)
                }
            }
        }

        var outputRuns: [RichTextRun] = []
        for line in lines {
            let rawLineText = line.map(\.text).joined()
            let nsRaw = rawLineText as NSString
            let matches = tagRegex.matches(in: rawLineText, range: NSRange(location: 0, length: nsRaw.length))
            let hadTags = !matches.isEmpty

            var resolvedLine: [RichTextRun] = []
            var anyTagNonEmpty = false

            for run in line {
                var r = run
                var text = r.text
                let nsText = text as NSString
                let runMatches = tagRegex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
                for m in runMatches.reversed() {
                    let fullToken = nsText.substring(with: m.range)
                    let key = String(fullToken.dropFirst().dropLast())
                    let replacement = tokens[key] ?? ""
                    if !replacement.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        anyTagNonEmpty = true
                    }
                    if let swiftRange = Range(m.range, in: text) {
                        text.replaceSubrange(swiftRange, with: replacement)
                    }
                }
                r.text = text
                if !r.text.isEmpty {
                    resolvedLine.append(r)
                }
            }

            // Smart empty-line collapsing: if this line had tags and ALL of them resolved empty, drop the line
            if collapseEmptyTagLines && hadTags && !anyTagNonEmpty {
                continue
            }

            if !outputRuns.isEmpty {
                // Append newline inheriting style of last run
                var nl = outputRuns.last ?? RichTextRun(text: "\n")
                nl.id = UUID().uuidString
                nl.text = "\n"
                outputRuns.append(nl)
            }
            outputRuns.append(contentsOf: resolvedLine)
        }

        return outputRuns
    }

    public static func plainText(from runs: [RichTextRun]) -> String {
        runs.map(\.text).joined()
    }
}

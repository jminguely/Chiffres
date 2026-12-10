import Foundation

// MARK: - Canvas Enums

public enum CanvasPageVisibility: String, Codable, CaseIterable, Sendable, Identifiable {
    case firstPageOnly = "first_page"
    case allPages = "all_pages"
    case lastPageOnly = "last_page"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .firstPageOnly: return "Page 1 Only"
        case .allPages: return "Every Page"
        case .lastPageOnly: return "Last Page Only"
        }
    }
}

public enum CanvasFlowAnchor: String, Codable, CaseIterable, Sendable, Identifiable {
    case absolute = "absolute"
    case afterTable = "after_table"
    case bottomOfLastPage = "bottom_last_page"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .absolute: return "Fixed Position"
        case .afterTable: return "After Table"
        case .bottomOfLastPage: return "Bottom of Last Page"
        }
    }
}

public enum CanvasTextWeight: String, Codable, CaseIterable, Sendable, Identifiable {
    case light
    case regular
    case medium
    case semibold
    case bold

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .light: return "Light"
        case .regular: return "Regular"
        case .medium: return "Medium"
        case .semibold: return "Semibold"
        case .bold: return "Bold"
        }
    }
}

public enum CanvasTextAlignment: String, Codable, CaseIterable, Sendable, Identifiable {
    case leading
    case center
    case trailing

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .leading: return "Left"
        case .center: return "Center"
        case .trailing: return "Right"
        }
    }
}

public enum CanvasTextTransform: String, Codable, CaseIterable, Sendable, Identifiable {
    case none
    case uppercase
    case lowercase

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: return "Normal"
        case .uppercase: return "UPPERCASE"
        case .lowercase: return "lowercase"
        }
    }
}

public enum CanvasBorderStyle: String, Codable, CaseIterable, Sendable, Identifiable {
    case solid
    case dashed

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .solid: return "Solid"
        case .dashed: return "Dashed"
        }
    }
}

public enum CanvasImageContentMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case fit
    case fill

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .fit: return "Fit"
        case .fill: return "Fill"
        }
    }
}

public enum CanvasLineOrientation: String, Codable, CaseIterable, Sendable, Identifiable {
    case horizontal
    case vertical

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .horizontal: return "Horizontal"
        case .vertical: return "Vertical"
        }
    }
}

public enum CanvasShapeKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case rectangle
    case pill
    case ellipse

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .rectangle: return "Rectangle"
        case .pill: return "Pill"
        case .ellipse: return "Circle / Oval"
        }
    }
}

public enum TableHeaderStyle: String, Codable, CaseIterable, Sendable, Identifiable {
    case hairline
    case tintedBand = "tinted_band"
    case minimal

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .hairline: return "Hairline Rules"
        case .tintedBand: return "Tinted Header Band"
        case .minimal: return "Minimal"
        }
    }
}

public enum CanvasPagePreset: String, CaseIterable, Identifiable, Sendable {
    case a4Portrait
    case a5Landscape
    case a6Landscape
    case dlLandscape
    case custom

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .a4Portrait: return "A4 Portrait (210 × 297 mm)"
        case .a5Landscape: return "A5 Landscape (210 × 148 mm)"
        case .a6Landscape: return "A6 Landscape (148 × 105 mm)"
        case .dlLandscape: return "DL Card (210 × 99 mm)"
        case .custom: return "Custom Size"
        }
    }

    public var sizeMm: (width: Double, height: Double)? {
        switch self {
        case .a4Portrait: return (210, 297)
        case .a5Landscape: return (210, 148)
        case .a6Landscape: return (148, 105)
        case .dlLandscape: return (210, 99)
        case .custom: return nil
        }
    }

    public static func matching(widthMm: Double, heightMm: Double) -> CanvasPagePreset {
        for preset in [CanvasPagePreset.a4Portrait, .a5Landscape, .a6Landscape, .dlLandscape] {
            if let s = preset.sizeMm, abs(s.width - widthMm) < 0.6 && abs(s.height - heightMm) < 0.6 {
                return preset
            }
        }
        return .custom
    }
}

// MARK: - Block Styling Structs

public struct CanvasBorderEdges: Codable, Hashable, Sendable {
    public var top: Bool
    public var bottom: Bool
    public var left: Bool
    public var right: Bool

    public init(top: Bool = true, bottom: Bool = true, left: Bool = true, right: Bool = true) {
        self.top = top
        self.bottom = bottom
        self.left = left
        self.right = right
    }

    public var allEdges: Bool { top && bottom && left && right }
    public var anyEdge: Bool { top || bottom || left || right }
}

public struct BlockTypography: Codable, Hashable, Sendable {
    public var fontFamily: String?
    public var fontSizePt: Double?
    public var fontWeight: CanvasTextWeight?
    public var isItalic: Bool
    public var textTransform: CanvasTextTransform
    public var letterSpacingPt: Double
    public var lineHeightMultiple: Double
    public var alignment: CanvasTextAlignment
    public var textColorHex: String?

    public init(
        fontFamily: String? = nil,
        fontSizePt: Double? = nil,
        fontWeight: CanvasTextWeight? = nil,
        isItalic: Bool = false,
        textTransform: CanvasTextTransform = .none,
        letterSpacingPt: Double = 0,
        lineHeightMultiple: Double = 1.25,
        alignment: CanvasTextAlignment = .leading,
        textColorHex: String? = nil
    ) {
        self.fontFamily = fontFamily
        self.fontSizePt = fontSizePt
        self.fontWeight = fontWeight
        self.isItalic = isItalic
        self.textTransform = textTransform
        self.letterSpacingPt = letterSpacingPt
        self.lineHeightMultiple = lineHeightMultiple
        self.alignment = alignment
        self.textColorHex = textColorHex
    }
}

public struct BlockBoxStyle: Codable, Hashable, Sendable {
    public var fillColorHex: String?
    public var fillOpacity: Double
    public var borderColorHex: String?
    public var borderWidthPt: Double
    public var borderStyle: CanvasBorderStyle
    public var borderEdges: CanvasBorderEdges
    public var cornerRadiusMm: Double
    public var paddingTopMm: Double
    public var paddingBottomMm: Double
    public var paddingLeftMm: Double
    public var paddingRightMm: Double
    public var opacity: Double

    public init(
        fillColorHex: String? = nil,
        fillOpacity: Double = 1.0,
        borderColorHex: String? = nil,
        borderWidthPt: Double = 0,
        borderStyle: CanvasBorderStyle = .solid,
        borderEdges: CanvasBorderEdges = CanvasBorderEdges(),
        cornerRadiusMm: Double = 0,
        paddingTopMm: Double = 0,
        paddingBottomMm: Double = 0,
        paddingLeftMm: Double = 0,
        paddingRightMm: Double = 0,
        opacity: Double = 1.0
    ) {
        self.fillColorHex = fillColorHex
        self.fillOpacity = fillOpacity
        self.borderColorHex = borderColorHex
        self.borderWidthPt = borderWidthPt
        self.borderStyle = borderStyle
        self.borderEdges = borderEdges
        self.cornerRadiusMm = cornerRadiusMm
        self.paddingTopMm = paddingTopMm
        self.paddingBottomMm = paddingBottomMm
        self.paddingLeftMm = paddingLeftMm
        self.paddingRightMm = paddingRightMm
        self.opacity = opacity
    }
}

// MARK: - Block Kind & Payloads

public enum CanvasBlockKind: String, Codable, CaseIterable, Sendable, Identifiable {
    // Shared & Custom
    case logo
    case customText = "custom_text"
    case customImage = "custom_image"
    case dividerLine = "divider_line"
    case shapeRect = "shape_rect"

    // Invoice / Estimate Semantic Blocks
    case senderAddress = "sender_address"
    case dateBlock = "date_block"
    case recipientAddress = "recipient_address"
    case documentTitle = "document_title"
    case lineItemsTable = "line_items_table"
    case paymentFooter = "payment_footer"

    // Voucher Semantic Blocks
    case voucherBrandTitle = "voucher_brand_title"
    case voucherHero = "voucher_hero"
    case voucherRecipient = "voucher_recipient"
    case voucherCode = "voucher_code"
    case voucherInstructions = "voucher_instructions"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .logo: return "Brand Logo"
        case .customText: return "Text Block"
        case .customImage: return "Image"
        case .dividerLine: return "Divider Line"
        case .shapeRect: return "Shape"
        case .senderAddress: return "Sender Address"
        case .dateBlock: return "Date & Location"
        case .recipientAddress: return "Recipient Address"
        case .documentTitle: return "Document Title"
        case .lineItemsTable: return "Line Items Table"
        case .paymentFooter: return "Totals & Payment / QR"
        case .voucherBrandTitle: return "Studio Brand Title"
        case .voucherHero: return "Voucher Hero Value"
        case .voucherRecipient: return "Recipient & Buyer"
        case .voucherCode: return "Code & Validity"
        case .voucherInstructions: return "Booking & Contact"
        }
    }

    public var systemImage: String {
        switch self {
        case .logo: return "photo.badge.checkmark"
        case .customText: return "textformat"
        case .customImage: return "photo"
        case .dividerLine: return "minus"
        case .shapeRect: return "rectangle"
        case .senderAddress: return "building.2"
        case .dateBlock: return "calendar"
        case .recipientAddress: return "person.text.rectangle"
        case .documentTitle: return "doc.plaintext"
        case .lineItemsTable: return "tablecells"
        case .paymentFooter: return "qrcode"
        case .voucherBrandTitle: return "sparkles"
        case .voucherHero: return "giftcard"
        case .voucherRecipient: return "person.2"
        case .voucherCode: return "barcode"
        case .voucherInstructions: return "text.alignleft"
        }
    }

    public var isCustomBlock: Bool {
        switch self {
        case .customText, .customImage, .dividerLine, .shapeRect:
            return true
        default:
            return false
        }
    }

    public var supportsTypography: Bool {
        switch self {
        case .logo, .customImage, .dividerLine, .shapeRect:
            return false
        default:
            return true
        }
    }
}

public struct LogoBlockConfig: Codable, Hashable, Sendable {
    public var assetRelPath: String?
    public var renderInLightColor: Bool
    public var contentMode: CanvasImageContentMode

    public init(assetRelPath: String? = nil, renderInLightColor: Bool = false, contentMode: CanvasImageContentMode = .fit) {
        self.assetRelPath = assetRelPath
        self.renderInLightColor = renderInLightColor
        self.contentMode = contentMode
    }
}

public struct CustomTextBlockConfig: Codable, Hashable, Sendable {
    public var textFR: String
    public var textEN: String
    public var textDE: String
    public var useSingleText: Bool
    public var runsFR: [RichTextRun]?
    public var runsEN: [RichTextRun]?
    public var runsDE: [RichTextRun]?
    public var collapseEmptyTagLines: Bool

    public init(
        textFR: String = "Texte personnalisé",
        textEN: String = "Custom text",
        textDE: String = "Eigener Text",
        useSingleText: Bool = true,
        runsFR: [RichTextRun]? = nil,
        runsEN: [RichTextRun]? = nil,
        runsDE: [RichTextRun]? = nil,
        collapseEmptyTagLines: Bool = true
    ) {
        self.textFR = textFR
        self.textEN = textEN
        self.textDE = textDE
        self.useSingleText = useSingleText
        self.runsFR = runsFR
        self.runsEN = runsEN
        self.runsDE = runsDE
        self.collapseEmptyTagLines = collapseEmptyTagLines
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.textFR = try c.decodeIfPresent(String.self, forKey: .textFR) ?? ""
        self.textEN = try c.decodeIfPresent(String.self, forKey: .textEN) ?? ""
        self.textDE = try c.decodeIfPresent(String.self, forKey: .textDE) ?? ""
        self.useSingleText = try c.decodeIfPresent(Bool.self, forKey: .useSingleText) ?? true
        self.runsFR = try c.decodeIfPresent([RichTextRun].self, forKey: .runsFR)
        self.runsEN = try c.decodeIfPresent([RichTextRun].self, forKey: .runsEN)
        self.runsDE = try c.decodeIfPresent([RichTextRun].self, forKey: .runsDE)
        self.collapseEmptyTagLines = try c.decodeIfPresent(Bool.self, forKey: .collapseEmptyTagLines) ?? true
    }

    public func resolvedText(for language: DocumentLanguage) -> String {
        if useSingleText { return textFR }
        switch language {
        case .fr: return textFR
        case .en: return textEN.isEmpty ? textFR : textEN
        case .de: return textDE.isEmpty ? textFR : textDE
        }
    }

    public func resolvedRuns(for language: DocumentLanguage) -> [RichTextRun] {
        let langRuns: [RichTextRun]?
        if useSingleText {
            langRuns = runsFR
        } else {
            switch language {
            case .fr: langRuns = runsFR
            case .en: langRuns = (runsEN?.isEmpty == false) ? runsEN : runsFR
            case .de: langRuns = (runsDE?.isEmpty == false) ? runsDE : runsFR
            }
        }
        if let langRuns, !langRuns.isEmpty {
            return langRuns
        }
        return [RichTextRun(text: resolvedText(for: language))]
    }

    public mutating func setRuns(_ runs: [RichTextRun], for language: DocumentLanguage) {
        let plain = RichTextTagResolver.plainText(from: runs)
        if useSingleText {
            runsFR = runs
            textFR = plain
        } else {
            switch language {
            case .fr: runsFR = runs; textFR = plain
            case .en: runsEN = runs; textEN = plain
            case .de: runsDE = runs; textDE = plain
            }
        }
    }
}

public struct CustomImageBlockConfig: Codable, Hashable, Sendable {
    public var assetRelPath: String?
    public var contentMode: CanvasImageContentMode
    public var renderInLightColor: Bool

    public init(assetRelPath: String? = nil, contentMode: CanvasImageContentMode = .fit, renderInLightColor: Bool = false) {
        self.assetRelPath = assetRelPath
        self.contentMode = contentMode
        self.renderInLightColor = renderInLightColor
    }
}

public struct DividerLineBlockConfig: Codable, Hashable, Sendable {
    public var orientation: CanvasLineOrientation
    public var thicknessPt: Double
    public var lineStyle: CanvasBorderStyle
    public var colorHex: String?

    public init(
        orientation: CanvasLineOrientation = .horizontal,
        thicknessPt: Double = 0.75,
        lineStyle: CanvasBorderStyle = .solid,
        colorHex: String? = nil
    ) {
        self.orientation = orientation
        self.thicknessPt = thicknessPt
        self.lineStyle = lineStyle
        self.colorHex = colorHex
    }
}

public struct ShapeRectBlockConfig: Codable, Hashable, Sendable {
    public var shapeKind: CanvasShapeKind

    public init(shapeKind: CanvasShapeKind = .rectangle) {
        self.shapeKind = shapeKind
    }
}

public struct SenderBlockConfig: Codable, Hashable, Sendable {
    public var showEmail: Bool
    public var showPhone: Bool
    public var showWebsite: Bool

    public init(showEmail: Bool = false, showPhone: Bool = false, showWebsite: Bool = false) {
        self.showEmail = showEmail
        self.showPhone = showPhone
        self.showWebsite = showWebsite
    }
}

public struct DateBlockConfig: Codable, Hashable, Sendable {
    public var showCity: Bool
    public var showDueDate: Bool

    public init(showCity: Bool = true, showDueDate: Bool = false) {
        self.showCity = showCity
        self.showDueDate = showDueDate
    }
}

public struct DocumentTitleBlockConfig: Codable, Hashable, Sendable {
    public var showProjectLead: Bool
    public var stackedNumber: Bool

    public init(showProjectLead: Bool = true, stackedNumber: Bool = true) {
        self.showProjectLead = showProjectLead
        self.stackedNumber = stackedNumber
    }
}

public struct TableBlockConfig: Codable, Hashable, Sendable {
    public var showQuantityColumn: Bool
    public var showUnitPriceColumn: Bool
    public var quantityColumnWidthMm: Double
    public var unitPriceColumnWidthMm: Double
    public var priceColumnWidthMm: Double
    public var serviceColumnTitleFR: String
    public var serviceColumnTitleEN: String
    public var serviceColumnTitleDE: String

    // Visual styling
    public var headerStyle: TableHeaderStyle
    public var headerFillHex: String
    public var headerTextHex: String?
    public var headerUppercase: Bool
    public var showRowSeparators: Bool
    public var rowSeparatorHex: String
    public var zebraStriping: Bool
    public var zebraFillHex: String
    public var itemSpacingPt: Double
    public var notesFontSizePt: Double

    public init(
        showQuantityColumn: Bool = false,
        showUnitPriceColumn: Bool = false,
        quantityColumnWidthMm: Double = 20,
        unitPriceColumnWidthMm: Double = 24,
        priceColumnWidthMm: Double = 24,
        serviceColumnTitleFR: String = "Description",
        serviceColumnTitleEN: String = "Description",
        serviceColumnTitleDE: String = "Beschreibung",
        headerStyle: TableHeaderStyle = .hairline,
        headerFillHex: String = "#F4F4F6",
        headerTextHex: String? = nil,
        headerUppercase: Bool = false,
        showRowSeparators: Bool = false,
        rowSeparatorHex: String = "#E5E5EA",
        zebraStriping: Bool = false,
        zebraFillHex: String = "#FAFAFC",
        itemSpacingPt: Double = 16,
        notesFontSizePt: Double = 9.2
    ) {
        self.showQuantityColumn = showQuantityColumn
        self.showUnitPriceColumn = showUnitPriceColumn
        self.quantityColumnWidthMm = quantityColumnWidthMm
        self.unitPriceColumnWidthMm = unitPriceColumnWidthMm
        self.priceColumnWidthMm = priceColumnWidthMm
        self.serviceColumnTitleFR = serviceColumnTitleFR
        self.serviceColumnTitleEN = serviceColumnTitleEN
        self.serviceColumnTitleDE = serviceColumnTitleDE
        self.headerStyle = headerStyle
        self.headerFillHex = headerFillHex
        self.headerTextHex = headerTextHex
        self.headerUppercase = headerUppercase
        self.showRowSeparators = showRowSeparators
        self.rowSeparatorHex = rowSeparatorHex
        self.zebraStriping = zebraStriping
        self.zebraFillHex = zebraFillHex
        self.itemSpacingPt = itemSpacingPt
        self.notesFontSizePt = notesFontSizePt
    }

    public func serviceColumnTitle(for language: DocumentLanguage) -> String {
        switch language {
        case .fr: return serviceColumnTitleFR
        case .en: return serviceColumnTitleEN
        case .de: return serviceColumnTitleDE
        }
    }
}

public struct PaymentFooterBlockConfig: Codable, Hashable, Sendable {
    public var footerMode: LayoutFooterMode
    public var showVatExemptionNotice: Bool
    public var showDueDate: Bool
    public var termsNoteFR: String
    public var termsNoteEN: String
    public var termsNoteDE: String
    public var useSingleTermsNote: Bool
    public var signatureAssetRelPath: String?
    public var signatureWidthMm: Double
    public var signatureApprovalTextFR: String
    public var signatureApprovalTextEN: String
    public var signatureApprovalTextDE: String

    public init(
        footerMode: LayoutFooterMode = .swissQRAndBank,
        showVatExemptionNotice: Bool = true,
        showDueDate: Bool = false,
        termsNoteFR: String = "",
        termsNoteEN: String = "",
        termsNoteDE: String = "",
        useSingleTermsNote: Bool = true,
        signatureAssetRelPath: String? = "assets/signature.pdf",
        signatureWidthMm: Double = 46,
        signatureApprovalTextFR: String = "Par sa signature, le client approuve les tarifs de l’offre {number} et confirme avoir lu et accepté les conditions générales de prestation de services.",
        signatureApprovalTextEN: String = "By signing below, the client approves estimate {number} and confirms having read and accepted the general terms and conditions of service.",
        signatureApprovalTextDE: String = "Mit seiner Unterschrift genehmigt der Kunde die Offerte {number} und bestätigt, die allgemeinen Geschäftsbedingungen gelesen und akzeptiert zu haben."
    ) {
        self.footerMode = footerMode
        self.showVatExemptionNotice = showVatExemptionNotice
        self.showDueDate = showDueDate
        self.termsNoteFR = termsNoteFR
        self.termsNoteEN = termsNoteEN
        self.termsNoteDE = termsNoteDE
        self.useSingleTermsNote = useSingleTermsNote
        self.signatureAssetRelPath = signatureAssetRelPath
        self.signatureWidthMm = signatureWidthMm
        self.signatureApprovalTextFR = signatureApprovalTextFR
        self.signatureApprovalTextEN = signatureApprovalTextEN
        self.signatureApprovalTextDE = signatureApprovalTextDE
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = PaymentFooterBlockConfig()
        self.footerMode = try c.decodeIfPresent(LayoutFooterMode.self, forKey: .footerMode) ?? defaults.footerMode
        self.showVatExemptionNotice = try c.decodeIfPresent(Bool.self, forKey: .showVatExemptionNotice) ?? defaults.showVatExemptionNotice
        self.showDueDate = try c.decodeIfPresent(Bool.self, forKey: .showDueDate) ?? defaults.showDueDate
        self.termsNoteFR = try c.decodeIfPresent(String.self, forKey: .termsNoteFR) ?? defaults.termsNoteFR
        self.termsNoteEN = try c.decodeIfPresent(String.self, forKey: .termsNoteEN) ?? defaults.termsNoteEN
        self.termsNoteDE = try c.decodeIfPresent(String.self, forKey: .termsNoteDE) ?? defaults.termsNoteDE
        self.useSingleTermsNote = try c.decodeIfPresent(Bool.self, forKey: .useSingleTermsNote) ?? defaults.useSingleTermsNote
        self.signatureAssetRelPath = try c.decodeIfPresent(String.self, forKey: .signatureAssetRelPath) ?? defaults.signatureAssetRelPath
        self.signatureWidthMm = try c.decodeIfPresent(Double.self, forKey: .signatureWidthMm) ?? defaults.signatureWidthMm
        self.signatureApprovalTextFR = try c.decodeIfPresent(String.self, forKey: .signatureApprovalTextFR) ?? defaults.signatureApprovalTextFR
        self.signatureApprovalTextEN = try c.decodeIfPresent(String.self, forKey: .signatureApprovalTextEN) ?? defaults.signatureApprovalTextEN
        self.signatureApprovalTextDE = try c.decodeIfPresent(String.self, forKey: .signatureApprovalTextDE) ?? defaults.signatureApprovalTextDE
    }

    public func rawTermsNote(for language: DocumentLanguage) -> String {
        if useSingleTermsNote { return termsNoteFR }
        switch language {
        case .fr: return termsNoteFR
        case .en: return termsNoteEN.isEmpty ? termsNoteFR : termsNoteEN
        case .de: return termsNoteDE.isEmpty ? termsNoteFR : termsNoteDE
        }
    }

    public func resolvedTermsNote(for language: DocumentLanguage, tokens: [String: String]) -> String {
        let raw = rawTermsNote(for: language).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return "" }
        let resolvedRuns = RichTextTagResolver.resolve(
            runs: [RichTextRun(text: raw)],
            tokens: tokens,
            collapseEmptyTagLines: true
        )
        return RichTextTagResolver.plainText(from: resolvedRuns).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func signatureApprovalText(for language: DocumentLanguage, number: String) -> String {
        let template: String
        switch language {
        case .fr: template = signatureApprovalTextFR
        case .en: template = signatureApprovalTextEN
        case .de: template = signatureApprovalTextDE
        }
        return template.replacingOccurrences(of: "{number}", with: number)
    }
}

public struct VoucherBrandBlockConfig: Codable, Hashable, Sendable {
    public var brandTitle: String
    public var brandSubtitle: String

    public init(brandTitle: String = "", brandSubtitle: String = "") {
        self.brandTitle = brandTitle
        self.brandSubtitle = brandSubtitle
    }
}

public struct VoucherHeroBlockConfig: Codable, Hashable, Sendable {
    public var eyebrowFR: String
    public var eyebrowEN: String
    public var eyebrowDE: String
    public var showValueAmountOnService: Bool

    public init(
        eyebrowFR: String = "BON CADEAU",
        eyebrowEN: String = "GIFT VOUCHER",
        eyebrowDE: String = "GESCHENKGUTSCHEIN",
        showValueAmountOnService: Bool = true
    ) {
        self.eyebrowFR = eyebrowFR
        self.eyebrowEN = eyebrowEN
        self.eyebrowDE = eyebrowDE
        self.showValueAmountOnService = showValueAmountOnService
    }

    public func eyebrow(for language: DocumentLanguage) -> String {
        switch language {
        case .fr: return eyebrowFR
        case .en: return eyebrowEN
        case .de: return eyebrowDE
        }
    }
}

public struct VoucherRecipientBlockConfig: Codable, Hashable, Sendable {
    public var showRecipient: Bool
    public var showBuyer: Bool

    public init(showRecipient: Bool = true, showBuyer: Bool = false) {
        self.showRecipient = showRecipient
        self.showBuyer = showBuyer
    }
}

public struct VoucherCodeBlockConfig: Codable, Hashable, Sendable {
    public var showVoucherCode: Bool
    public var showValidityDate: Bool

    public init(showVoucherCode: Bool = true, showValidityDate: Bool = true) {
        self.showVoucherCode = showVoucherCode
        self.showValidityDate = showValidityDate
    }
}

public struct VoucherInstructionsBlockConfig: Codable, Hashable, Sendable {
    public var footerNoteFR: String
    public var footerNoteEN: String
    public var footerNoteDE: String
    public var footerContactOverride: String

    public init(
        footerNoteFR: String = "",
        footerNoteEN: String = "",
        footerNoteDE: String = "",
        footerContactOverride: String = ""
    ) {
        self.footerNoteFR = footerNoteFR
        self.footerNoteEN = footerNoteEN
        self.footerNoteDE = footerNoteDE
        self.footerContactOverride = footerContactOverride
    }

    public func footerNote(for language: DocumentLanguage) -> String {
        switch language {
        case .fr: return footerNoteFR
        case .en: return footerNoteEN
        case .de: return footerNoteDE
        }
    }
}

// MARK: - CanvasBlock

public struct CanvasBlock: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var kind: CanvasBlockKind
    public var name: String

    // Geometry in mm from top-left of page
    public var xMm: Double
    public var yMm: Double
    public var widthMm: Double
    public var heightMm: Double

    // Behavior
    public var isVisible: Bool
    public var isLocked: Bool
    public var pageVisibility: CanvasPageVisibility
    public var flowAnchor: CanvasFlowAnchor

    // Styling
    public var typography: BlockTypography
    public var boxStyle: BlockBoxStyle

    // Kind-specific optional payloads
    public var logoConfig: LogoBlockConfig?
    public var textConfig: CustomTextBlockConfig?
    public var imageConfig: CustomImageBlockConfig?
    public var dividerConfig: DividerLineBlockConfig?
    public var shapeConfig: ShapeRectBlockConfig?
    public var senderConfig: SenderBlockConfig?
    public var dateConfig: DateBlockConfig?
    public var titleConfig: DocumentTitleBlockConfig?
    public var tableConfig: TableBlockConfig?
    public var paymentConfig: PaymentFooterBlockConfig?
    public var voucherBrandConfig: VoucherBrandBlockConfig?
    public var voucherHeroConfig: VoucherHeroBlockConfig?
    public var voucherRecipientConfig: VoucherRecipientBlockConfig?
    public var voucherCodeConfig: VoucherCodeBlockConfig?
    public var voucherInstructionsConfig: VoucherInstructionsBlockConfig?

    public init(
        id: String = UUID().uuidString,
        kind: CanvasBlockKind,
        name: String? = nil,
        xMm: Double,
        yMm: Double,
        widthMm: Double,
        heightMm: Double,
        isVisible: Bool = true,
        isLocked: Bool = false,
        pageVisibility: CanvasPageVisibility = .firstPageOnly,
        flowAnchor: CanvasFlowAnchor = .absolute,
        typography: BlockTypography = BlockTypography(),
        boxStyle: BlockBoxStyle = BlockBoxStyle(),
        logoConfig: LogoBlockConfig? = nil,
        textConfig: CustomTextBlockConfig? = nil,
        imageConfig: CustomImageBlockConfig? = nil,
        dividerConfig: DividerLineBlockConfig? = nil,
        shapeConfig: ShapeRectBlockConfig? = nil,
        senderConfig: SenderBlockConfig? = nil,
        dateConfig: DateBlockConfig? = nil,
        titleConfig: DocumentTitleBlockConfig? = nil,
        tableConfig: TableBlockConfig? = nil,
        paymentConfig: PaymentFooterBlockConfig? = nil,
        voucherBrandConfig: VoucherBrandBlockConfig? = nil,
        voucherHeroConfig: VoucherHeroBlockConfig? = nil,
        voucherRecipientConfig: VoucherRecipientBlockConfig? = nil,
        voucherCodeConfig: VoucherCodeBlockConfig? = nil,
        voucherInstructionsConfig: VoucherInstructionsBlockConfig? = nil
    ) {
        self.id = id
        self.kind = kind
        self.name = name ?? kind.displayName
        self.xMm = xMm
        self.yMm = yMm
        self.widthMm = widthMm
        self.heightMm = heightMm
        self.isVisible = isVisible
        self.isLocked = isLocked
        self.pageVisibility = pageVisibility
        self.flowAnchor = flowAnchor
        self.typography = typography
        self.boxStyle = boxStyle
        self.logoConfig = logoConfig
        self.textConfig = textConfig
        self.imageConfig = imageConfig
        self.dividerConfig = dividerConfig
        self.shapeConfig = shapeConfig
        self.senderConfig = senderConfig
        self.dateConfig = dateConfig
        self.titleConfig = titleConfig
        self.tableConfig = tableConfig
        self.paymentConfig = paymentConfig
        self.voucherBrandConfig = voucherBrandConfig
        self.voucherHeroConfig = voucherHeroConfig
        self.voucherRecipientConfig = voucherRecipientConfig
        self.voucherCodeConfig = voucherCodeConfig
        self.voucherInstructionsConfig = voucherInstructionsConfig
    }

    public var maxXMm: Double { xMm + widthMm }
    public var maxYMm: Double { yMm + heightMm }
    public var midXMm: Double { xMm + widthMm / 2.0 }
    public var midYMm: Double { yMm + heightMm / 2.0 }
}

// MARK: - LayoutCanvas

public struct LayoutCanvas: Codable, Hashable, Sendable {
    public var version: Int
    public var pageWidthMm: Double
    public var pageHeightMm: Double
    public var marginTopMm: Double
    public var marginBottomMm: Double
    public var marginLeftMm: Double
    public var marginRightMm: Double

    // Global defaults inherited by blocks
    public var defaultFontFamily: String
    public var defaultFontSizePt: Double
    public var defaultTextColorHex: String
    public var defaultMutedColorHex: String
    public var defaultAccentColorHex: String
    public var defaultRuleColorHex: String
    public var pageBackgroundColorHex: String
    public var paletteSwatches: [String]

    // Card / Voucher surface properties (optional for documents)
    public var cardInsetMm: Double?
    public var cardCornerRadiusMm: Double?
    public var cardBackgroundColorHex: String?
    public var backgroundImageRelPath: String?
    public var backgroundImageOpacity: Double
    public var decorativeBorderStyle: VoucherBorderStyle?
    public var showAmbientCircles: Bool

    // Ordered layers (bottom to top z-order)
    public var blocks: [CanvasBlock]

    public init(
        version: Int = 1,
        pageWidthMm: Double = 210,
        pageHeightMm: Double = 297,
        marginTopMm: Double = 24,
        marginBottomMm: Double = 22,
        marginLeftMm: Double = 21,
        marginRightMm: Double = 21,
        defaultFontFamily: String = "Helvetica Neue",
        defaultFontSizePt: Double = 9.5,
        defaultTextColorHex: String = "#111111",
        defaultMutedColorHex: String = "#444444",
        defaultAccentColorHex: String = "#D63B22",
        defaultRuleColorHex: String = "#222222",
        pageBackgroundColorHex: String = "#FFFFFF",
        paletteSwatches: [String] = ["#111111", "#444444", "#D63B22", "#0A1926", "#5E7164", "#F4F4F6"],
        cardInsetMm: Double? = nil,
        cardCornerRadiusMm: Double? = nil,
        cardBackgroundColorHex: String? = nil,
        backgroundImageRelPath: String? = nil,
        backgroundImageOpacity: Double = 0.14,
        decorativeBorderStyle: VoucherBorderStyle? = nil,
        showAmbientCircles: Bool = false,
        blocks: [CanvasBlock] = []
    ) {
        self.version = version
        self.pageWidthMm = pageWidthMm
        self.pageHeightMm = pageHeightMm
        self.marginTopMm = marginTopMm
        self.marginBottomMm = marginBottomMm
        self.marginLeftMm = marginLeftMm
        self.marginRightMm = marginRightMm
        self.defaultFontFamily = defaultFontFamily
        self.defaultFontSizePt = defaultFontSizePt
        self.defaultTextColorHex = defaultTextColorHex
        self.defaultMutedColorHex = defaultMutedColorHex
        self.defaultAccentColorHex = defaultAccentColorHex
        self.defaultRuleColorHex = defaultRuleColorHex
        self.pageBackgroundColorHex = pageBackgroundColorHex
        self.paletteSwatches = paletteSwatches
        self.cardInsetMm = cardInsetMm
        self.cardCornerRadiusMm = cardCornerRadiusMm
        self.cardBackgroundColorHex = cardBackgroundColorHex
        self.backgroundImageRelPath = backgroundImageRelPath
        self.backgroundImageOpacity = backgroundImageOpacity
        self.decorativeBorderStyle = decorativeBorderStyle
        self.showAmbientCircles = showAmbientCircles
        self.blocks = blocks
    }

    public var pageWidthPt: Double { pageWidthMm * (72.0 / 25.4) }
    public var pageHeightPt: Double { pageHeightMm * (72.0 / 25.4) }
    public var contentWidthMm: Double { max(20, pageWidthMm - marginLeftMm - marginRightMm) }

    /// Upgrades any legacy fixed text blocks (`senderAddress`, `dateBlock`, `recipientAddress`, `documentTitle`,
    /// `voucherBrandTitle`, `voucherHero`, `voucherRecipient`, `voucherCode`, `voucherInstructions`)
    /// into fully editable Rich Text Blocks (`.customText`) pre-filled with dynamic `{tags}`,
    /// preserving exact geometry, typography, box styling, and visibility.
    public func upgradingLegacyTextBlocks(documentKind: DocumentKind? = nil) -> LayoutCanvas {
        var copy = self
        copy.blocks = copy.blocks.map { block in
            var b = block
            switch block.kind {
            case .senderAddress:
                let cfg = block.senderConfig ?? SenderBlockConfig()
                var lines = ["{sender.name}", "{sender.street}", "{sender.zip} {sender.city}", "{sender.country}"]
                if cfg.showEmail { lines.append("{sender.email}") }
                if cfg.showPhone { lines.append("{sender.phone}") }
                if cfg.showWebsite { lines.append("{sender.website}") }
                let text = lines.joined(separator: "\n")
                b.kind = .customText
                b.senderConfig = nil
                b.textConfig = CustomTextBlockConfig(textFR: text, useSingleText: true, runsFR: [RichTextRun(text: text)], collapseEmptyTagLines: true)
                return b

            case .dateBlock:
                let cfg = block.dateConfig ?? DateBlockConfig()
                var lines = [cfg.showCity ? "{document.cityDate}" : "{document.date}"]
                if cfg.showDueDate { lines.append("{document.dueDate}") }
                let text = lines.joined(separator: "\n")
                b.kind = .customText
                b.dateConfig = nil
                b.textConfig = CustomTextBlockConfig(textFR: text, useSingleText: true, runsFR: [RichTextRun(text: text)], collapseEmptyTagLines: true)
                return b

            case .recipientAddress:
                let runs: [RichTextRun] = [
                    RichTextRun(text: "{client.organization}\n"),
                    RichTextRun(text: "{client.contact}\n{client.street}\n{client.zip} {client.city}\n{client.country}")
                ]
                b.kind = .customText
                b.textConfig = CustomTextBlockConfig(textFR: RichTextTagResolver.plainText(from: runs), useSingleText: true, runsFR: runs, collapseEmptyTagLines: true)
                return b

            case .documentTitle:
                let cfg = block.titleConfig ?? DocumentTitleBlockConfig()
                let isEst = (documentKind == .estimate)
                var lines: [String] = []
                if isEst || !cfg.stackedNumber {
                    lines.append("{document.kind} {document.number}")
                } else {
                    lines.append("{document.kind}")
                    lines.append("{document.number}")
                }
                if cfg.showProjectLead {
                    lines.append("{project.lead}")
                }
                let text = lines.joined(separator: "\n")
                b.kind = .customText
                b.titleConfig = nil
                b.textConfig = CustomTextBlockConfig(textFR: text, useSingleText: true, runsFR: [RichTextRun(text: text)], collapseEmptyTagLines: true)
                return b

            case .voucherBrandTitle:
                let cfg = block.voucherBrandConfig ?? VoucherBrandBlockConfig()
                var runs = [RichTextRun(text: cfg.brandTitle.isEmpty ? "{sender.name}" : cfg.brandTitle)]
                if !cfg.brandSubtitle.isEmpty {
                    runs.append(RichTextRun(text: "\n\(cfg.brandSubtitle.uppercased())", fontSizePt: 8, colorHex: copy.defaultMutedColorHex))
                }
                b.kind = .customText
                b.voucherBrandConfig = nil
                b.textConfig = CustomTextBlockConfig(textFR: RichTextTagResolver.plainText(from: runs), useSingleText: true, runsFR: runs, collapseEmptyTagLines: true)
                return b

            case .voucherHero:
                let runs: [RichTextRun] = [
                    RichTextRun(text: "{voucher.eyebrow}\n", fontSizePt: 10, colorHex: copy.defaultMutedColorHex),
                    RichTextRun(text: "{voucher.headline}", isBold: true, fontSizePt: min(block.typography.fontSizePt ?? 24, 24))
                ]
                b.kind = .customText
                b.voucherHeroConfig = nil
                b.textConfig = CustomTextBlockConfig(textFR: RichTextTagResolver.plainText(from: runs), useSingleText: true, runsFR: runs, collapseEmptyTagLines: true)
                return b

            case .voucherRecipient:
                let cfg = block.voucherRecipientConfig ?? VoucherRecipientBlockConfig()
                var runs: [RichTextRun] = []
                if cfg.showRecipient {
                    runs.append(RichTextRun(text: "Pour : "))
                    runs.append(RichTextRun(text: "{voucher.recipient}", isBold: true))
                }
                if cfg.showBuyer {
                    if !runs.isEmpty { runs.append(RichTextRun(text: "\n")) }
                    runs.append(RichTextRun(text: "Offert par : {voucher.buyer}"))
                }
                if runs.isEmpty { runs = [RichTextRun(text: "Pour : {voucher.recipient}", isBold: true)] }
                b.kind = .customText
                b.voucherRecipientConfig = nil
                b.textConfig = CustomTextBlockConfig(textFR: RichTextTagResolver.plainText(from: runs), useSingleText: true, runsFR: runs, collapseEmptyTagLines: true)
                return b

            case .voucherCode:
                let cfg = block.voucherCodeConfig ?? VoucherCodeBlockConfig()
                var parts: [String] = []
                if cfg.showVoucherCode { parts.append("{voucher.code}") }
                if cfg.showValidityDate { parts.append("Valable jusqu'au {voucher.validUntil}") }
                let text = parts.joined(separator: "\n")
                b.kind = .customText
                b.voucherCodeConfig = nil
                b.textConfig = CustomTextBlockConfig(textFR: text, useSingleText: true, runsFR: [RichTextRun(text: text)], collapseEmptyTagLines: true)
                return b

            case .voucherInstructions:
                let cfg = block.voucherInstructionsConfig ?? VoucherInstructionsBlockConfig()
                let text = [cfg.footerNoteFR, cfg.footerContactOverride.isEmpty ? "{voucher.contact}" : cfg.footerContactOverride]
                    .filter { !$0.isEmpty }
                    .joined(separator: "\n")
                b.kind = .customText
                b.voucherInstructionsConfig = nil
                b.textConfig = CustomTextBlockConfig(textFR: text, useSingleText: true, runsFR: [RichTextRun(text: text)], collapseEmptyTagLines: true)
                return b

            default:
                return b
            }
        }
        return copy
    }
}

// MARK: - Legacy Synthesizer & Curated Presets

public enum LayoutCanvasSynthesizer {
    private static let mmPerPt = 25.4 / 72.0

    /// Synthesizes an exact `LayoutCanvas` from a legacy `LayoutConfig` so existing layouts open seamlessly in the canvas studio.
    public static func fromDocumentLayout(_ cfg: LayoutConfig, kind: DocumentKind) -> LayoutCanvas {
        let pageW = (cfg.pageWidthPt * mmPerPt).rounded()
        let pageH = (cfg.pageHeightPt * mmPerPt).rounded()
        let contentW = max(40, pageW - cfg.marginLeftMm - cfg.marginRightMm)

        var blocks: [CanvasBlock] = []

        // 1. Logo
        let logoSize = cfg.logoSizeMm
        blocks.append(CanvasBlock(
            id: "block-logo",
            kind: .logo,
            name: "Brand Logo",
            xMm: cfg.marginLeftMm,
            yMm: cfg.marginTopMm,
            widthMm: logoSize,
            heightMm: logoSize,
            isVisible: cfg.showLogo,
            pageVisibility: .firstPageOnly,
            logoConfig: LogoBlockConfig(assetRelPath: cfg.logoAssetRelPath, renderInLightColor: false, contentMode: .fit)
        ))

        // 2. Sender Address (Editable Rich Text Block with Tags)
        let senderX = cfg.marginLeftMm + (cfg.showLogo ? logoSize + 3.5 : 0)
        let senderW = max(35, cfg.dateBlockXMm - senderX - 3)
        let senderRuns: [RichTextRun] = [
            RichTextRun(text: "{sender.name}\n", isBold: false),
            RichTextRun(text: "{sender.street}\n{sender.zip} {sender.city}\n{sender.country}")
        ]
        blocks.append(CanvasBlock(
            id: "block-sender",
            kind: .customText,
            name: "Sender Address",
            xMm: senderX,
            yMm: cfg.marginTopMm,
            widthMm: senderW,
            heightMm: 22,
            pageVisibility: .firstPageOnly,
            typography: BlockTypography(lineHeightMultiple: 1.25, alignment: .leading),
            textConfig: CustomTextBlockConfig(
                textFR: RichTextTagResolver.plainText(from: senderRuns),
                useSingleText: true,
                runsFR: senderRuns,
                collapseEmptyTagLines: true
            )
        ))

        // 3. Date Block (Editable Rich Text Block with Tags)
        let dateRuns = [RichTextRun(text: "{document.cityDate}")]
        blocks.append(CanvasBlock(
            id: "block-date",
            kind: .customText,
            name: "Date & Location",
            xMm: cfg.dateBlockXMm,
            yMm: cfg.marginTopMm,
            widthMm: max(40, pageW - cfg.marginRightMm - cfg.dateBlockXMm),
            heightMm: 10,
            pageVisibility: .firstPageOnly,
            typography: BlockTypography(alignment: .leading),
            textConfig: CustomTextBlockConfig(
                textFR: "{document.cityDate}",
                useSingleText: true,
                runsFR: dateRuns,
                collapseEmptyTagLines: true
            )
        ))

        // 4. Recipient Address (Editable Rich Text Block with Tags — organization bold-ready!)
        let recipientRuns: [RichTextRun] = [
            RichTextRun(text: "{client.organization}\n", isBold: false),
            RichTextRun(text: "{client.contact}\n{client.street}\n{client.zip} {client.city}\n{client.country}")
        ]
        blocks.append(CanvasBlock(
            id: "block-recipient",
            kind: .customText,
            name: "Recipient Address",
            xMm: cfg.recipientXMm,
            yMm: cfg.recipientYMm,
            widthMm: max(45, pageW - cfg.marginRightMm - cfg.recipientXMm),
            heightMm: 28,
            pageVisibility: .firstPageOnly,
            typography: BlockTypography(lineHeightMultiple: 1.25, alignment: .leading),
            textConfig: CustomTextBlockConfig(
                textFR: RichTextTagResolver.plainText(from: recipientRuns),
                useSingleText: true,
                runsFR: recipientRuns,
                collapseEmptyTagLines: true
            )
        ))

        // 5. Document Title & Lead (Editable Rich Text Block with Tags)
        let titleRuns: [RichTextRun] = kind == .invoice
            ? [
                RichTextRun(text: "{document.kind}\n{document.number}\n"),
                RichTextRun(text: "{project.lead}")
            ]
            : [
                RichTextRun(text: "{document.kind} {document.number}\n"),
                RichTextRun(text: "{project.lead}")
            ]
        blocks.append(CanvasBlock(
            id: "block-title",
            kind: .customText,
            name: "Document Title",
            xMm: cfg.marginLeftMm,
            yMm: cfg.documentHeaderYMm,
            widthMm: contentW,
            heightMm: 20,
            pageVisibility: .firstPageOnly,
            typography: BlockTypography(fontSizePt: cfg.titleFontSizePt, lineHeightMultiple: 1.35, alignment: .leading),
            textConfig: CustomTextBlockConfig(
                textFR: RichTextTagResolver.plainText(from: titleRuns),
                useSingleText: true,
                runsFR: titleRuns,
                collapseEmptyTagLines: true
            )
        ))

        // 6. Line Items Table
        let tableY = cfg.documentHeaderYMm + 20
        let footerH: Double = switch cfg.footerMode {
        case .fullSwissQRBill: 105
        case .estimateSignature: 76
        case .swissQRAndBank: 56
        case .bankOnly: 46
        case .none: 22
        }
        let tableH = max(55, pageH - cfg.marginBottomMm - footerH - tableY - 6)
        blocks.append(CanvasBlock(
            id: "block-table",
            kind: .lineItemsTable,
            name: "Line Items Table",
            xMm: cfg.marginLeftMm,
            yMm: tableY,
            widthMm: contentW,
            heightMm: tableH,
            pageVisibility: .allPages,
            flowAnchor: .absolute,
            tableConfig: TableBlockConfig(
                showQuantityColumn: cfg.showQuantityColumn,
                showUnitPriceColumn: cfg.showUnitPriceColumn,
                quantityColumnWidthMm: cfg.quantityColumnWidthMm,
                unitPriceColumnWidthMm: cfg.unitPriceColumnWidthMm,
                priceColumnWidthMm: cfg.priceColumnWidthMm,
                serviceColumnTitleFR: cfg.serviceColumnTitleFR,
                serviceColumnTitleEN: cfg.serviceColumnTitleEN,
                serviceColumnTitleDE: cfg.serviceColumnTitleDE,
                headerStyle: .hairline,
                notesFontSizePt: cfg.notesFontSizePt
            )
        ))

        // 7. Payment / QR / Signature Footer
        let footerX = cfg.footerMode == .fullSwissQRBill ? 0 : cfg.marginLeftMm
        let footerW = cfg.footerMode == .fullSwissQRBill ? pageW : contentW
        let footerY = cfg.footerMode == .fullSwissQRBill ? (pageH - 105) : (pageH - cfg.marginBottomMm - footerH)
        blocks.append(CanvasBlock(
            id: "block-payment",
            kind: .paymentFooter,
            name: "Totals & Payment / QR",
            xMm: footerX,
            yMm: footerY,
            widthMm: footerW,
            heightMm: footerH,
            isVisible: true,
            pageVisibility: .lastPageOnly,
            flowAnchor: .bottomOfLastPage,
            paymentConfig: PaymentFooterBlockConfig(
                footerMode: cfg.footerMode,
                showVatExemptionNotice: cfg.showVatExemptionNotice,
                signatureAssetRelPath: cfg.signatureAssetRelPath,
                signatureWidthMm: cfg.signatureWidthMm,
                signatureApprovalTextFR: cfg.signatureApprovalTextFR,
                signatureApprovalTextEN: cfg.signatureApprovalTextEN,
                signatureApprovalTextDE: cfg.signatureApprovalTextDE
            )
        ))

        return LayoutCanvas(
            pageWidthMm: pageW,
            pageHeightMm: pageH,
            marginTopMm: cfg.marginTopMm,
            marginBottomMm: cfg.marginBottomMm,
            marginLeftMm: cfg.marginLeftMm,
            marginRightMm: cfg.marginRightMm,
            defaultFontFamily: cfg.fontFamily,
            defaultFontSizePt: cfg.baseFontSizePt,
            defaultTextColorHex: cfg.textColorHex,
            defaultMutedColorHex: cfg.mutedColorHex,
            defaultAccentColorHex: "#D63B22",
            defaultRuleColorHex: cfg.ruleColorHex,
            pageBackgroundColorHex: "#FFFFFF",
            paletteSwatches: [cfg.textColorHex, cfg.mutedColorHex, cfg.ruleColorHex, "#D63B22", "#F4F4F6"],
            blocks: blocks
        )
    }

    /// Synthesizes an exact `LayoutCanvas` from a legacy `VoucherLayoutConfig`.
    public static func fromVoucherLayout(_ cfg: VoucherLayoutConfig) -> LayoutCanvas {
        let sizePt = cfg.pageFormat.sizePt
        let pageW = (sizePt.width * mmPerPt).rounded()
        let pageH = (sizePt.height * mmPerPt).rounded()

        // Card bounds inside page (matches VoucherPDFRenderer geometry)
        let cardX: Double
        let cardY: Double
        let cardW: Double
        let cardH: Double
        let cornerRadiusMm: Double

        switch cfg.pageFormat {
        case .a4Portrait:
            let m = max(cfg.marginMm, 12)
            cardW = max(70, pageW - m * 2)
            cardH = min(pageH - m * 2, cardW / 1.65)
            cardX = (pageW - cardW) / 2
            cardY = (pageH - cardH) / 2
            cornerRadiusMm = min(cardW, cardH) * 0.068
        case .a5Landscape:
            let m = max(0, cfg.marginMm)
            cardX = m; cardY = m; cardW = pageW - m * 2; cardH = pageH - m * 2
            cornerRadiusMm = m > 0 ? min(cardW, cardH) * 0.068 : 0
        case .a6Landscape, .dlLandscape:
            let m = max(0, cfg.marginMm) * 0.72
            cardX = m; cardY = m; cardW = pageW - m * 2; cardH = pageH - m * 2
            cornerRadiusMm = m > 0 ? min(cardW, cardH) * 0.068 : 0
        }

        let padX = cardW * 0.068
        let padY = cardH * 0.105
        let innerX = cardX + padX
        let innerW = max(40, cardW - padX * 2)

        var blocks: [CanvasBlock] = []

        // 1. Logo (top-left)
        if cfg.showLogo {
            blocks.append(CanvasBlock(
                id: "v-logo",
                kind: .logo,
                name: "Voucher Logo",
                xMm: innerX,
                yMm: cardY + padY,
                widthMm: min(innerW * 0.44, max(24, cfg.logoSizeMm * 1.4)),
                heightMm: max(12, cfg.logoSizeMm),
                isVisible: true,
                pageVisibility: .firstPageOnly,
                logoConfig: LogoBlockConfig(
                    assetRelPath: cfg.logoAssetRelPath,
                    renderInLightColor: cfg.renderLogoInLightColor,
                    contentMode: .fit
                )
            ))
        }

        // 2. Brand Title (Editable Rich Text Block)
        let brandRuns: [RichTextRun] = {
            var r = [RichTextRun(text: cfg.brandTitle.isEmpty ? "{sender.name}" : cfg.brandTitle)]
            if !cfg.brandSubtitle.isEmpty {
                r.append(RichTextRun(text: "\n\(cfg.brandSubtitle.uppercased())", fontSizePt: 8, colorHex: cfg.mutedColorHex))
            }
            return r
        }()
        blocks.append(CanvasBlock(
            id: "v-brand",
            kind: .customText,
            name: "Studio Brand Title",
            xMm: innerX,
            yMm: cardY + padY,
            widthMm: innerW * 0.52,
            heightMm: 18,
            isVisible: !cfg.showLogo,
            pageVisibility: .firstPageOnly,
            typography: BlockTypography(fontFamily: cfg.fontFamily, fontSizePt: 22, alignment: .leading, textColorHex: cfg.textColorHex),
            textConfig: CustomTextBlockConfig(
                textFR: RichTextTagResolver.plainText(from: brandRuns),
                useSingleText: true,
                runsFR: brandRuns
            )
        ))

        // 3. Hero Value (Editable Rich Text Block with {voucher.eyebrow} & {voucher.headline})
        let heroRuns: [RichTextRun] = [
            RichTextRun(text: "{voucher.eyebrow}\n", fontSizePt: 10, colorHex: cfg.mutedColorHex),
            RichTextRun(text: "{voucher.headline}", isBold: true, fontSizePt: min(cfg.titleFontSizePt, 24), colorHex: cfg.textColorHex)
        ]
        blocks.append(CanvasBlock(
            id: "v-hero",
            kind: .customText,
            name: "Voucher Hero Value",
            xMm: innerX + innerW * 0.25,
            yMm: cardY + cardH * 0.30,
            widthMm: innerW * 0.75,
            heightMm: cardH * 0.32,
            pageVisibility: .firstPageOnly,
            typography: BlockTypography(fontFamily: cfg.fontFamily, fontSizePt: min(cfg.titleFontSizePt, 24), fontWeight: .bold, lineHeightMultiple: 1.25, alignment: .trailing, textColorHex: cfg.textColorHex),
            textConfig: CustomTextBlockConfig(
                textFR: RichTextTagResolver.plainText(from: heroRuns),
                useSingleText: true,
                runsFR: heroRuns
            )
        ))

        // 4. Recipient & Buyer (Editable Rich Text Block)
        var recRuns: [RichTextRun] = []
        if cfg.showRecipient {
            recRuns.append(RichTextRun(text: "Pour : ", isBold: false))
            recRuns.append(RichTextRun(text: "{voucher.recipient}", isBold: true))
        }
        if cfg.showBuyer {
            if !recRuns.isEmpty { recRuns.append(RichTextRun(text: "\n")) }
            recRuns.append(RichTextRun(text: "Offert par : {voucher.buyer}", fontSizePt: 9.5, colorHex: cfg.mutedColorHex))
        }
        if recRuns.isEmpty { recRuns = [RichTextRun(text: "Pour : {voucher.recipient}", isBold: true)] }
        blocks.append(CanvasBlock(
            id: "v-recipient",
            kind: .customText,
            name: "Recipient & Buyer",
            xMm: innerX,
            yMm: cardY + cardH * 0.64,
            widthMm: innerW * 0.56,
            heightMm: cardH * 0.14,
            isVisible: cfg.showRecipient || cfg.showBuyer,
            pageVisibility: .firstPageOnly,
            typography: BlockTypography(fontFamily: "Helvetica Neue", fontSizePt: cfg.bodyFontSizePt * 1.15, alignment: .leading, textColorHex: cfg.textColorHex),
            textConfig: CustomTextBlockConfig(
                textFR: RichTextTagResolver.plainText(from: recRuns),
                useSingleText: true,
                runsFR: recRuns
            )
        ))

        // 5. Booking Instructions & Contact (Editable Rich Text Block)
        let instrText = [cfg.footerNoteFR, cfg.footerContactOverride.isEmpty ? "{voucher.contact}" : cfg.footerContactOverride]
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        blocks.append(CanvasBlock(
            id: "v-instructions",
            kind: .customText,
            name: "Booking & Contact",
            xMm: innerX,
            yMm: cardY + cardH * 0.79,
            widthMm: innerW * 0.58,
            heightMm: cardH * 0.13,
            pageVisibility: .firstPageOnly,
            typography: BlockTypography(fontFamily: "Helvetica Neue", fontSizePt: 8.2, alignment: .leading, textColorHex: cfg.mutedColorHex),
            textConfig: CustomTextBlockConfig(
                textFR: instrText,
                useSingleText: true,
                runsFR: [RichTextRun(text: instrText)]
            )
        ))

        // 6. Code & Validity (Editable Rich Text Block)
        var codeParts: [String] = []
        if cfg.showVoucherCode { codeParts.append("{voucher.code}") }
        if cfg.showValidityDate { codeParts.append("Valable jusqu'au {voucher.validUntil}") }
        let codeStr = codeParts.joined(separator: "\n")
        blocks.append(CanvasBlock(
            id: "v-code",
            kind: .customText,
            name: "Code & Validity",
            xMm: innerX + innerW * 0.58,
            yMm: cardY + cardH * 0.75,
            widthMm: innerW * 0.42,
            heightMm: cardH * 0.16,
            isVisible: cfg.showVoucherCode || cfg.showValidityDate,
            pageVisibility: .firstPageOnly,
            typography: BlockTypography(fontFamily: "Menlo", fontSizePt: 8.0, alignment: .trailing, textColorHex: cfg.mutedColorHex),
            textConfig: CustomTextBlockConfig(
                textFR: codeStr,
                useSingleText: true,
                runsFR: [RichTextRun(text: codeStr)]
            )
        ))

        return LayoutCanvas(
            pageWidthMm: pageW,
            pageHeightMm: pageH,
            marginTopMm: max(6, cfg.marginMm),
            marginBottomMm: max(6, cfg.marginMm),
            marginLeftMm: max(6, cfg.marginMm),
            marginRightMm: max(6, cfg.marginMm),
            defaultFontFamily: cfg.fontFamily,
            defaultFontSizePt: cfg.bodyFontSizePt,
            defaultTextColorHex: cfg.textColorHex,
            defaultMutedColorHex: cfg.mutedColorHex,
            defaultAccentColorHex: cfg.accentColorHex,
            defaultRuleColorHex: cfg.accentColorHex,
            pageBackgroundColorHex: cfg.pageFormat == .a4Portrait ? "#FFFFFF" : cfg.backgroundColorHex,
            paletteSwatches: [cfg.backgroundColorHex, cfg.accentColorHex, cfg.textColorHex, cfg.mutedColorHex, "#FFFFFF", "#111111"],
            cardInsetMm: cfg.marginMm,
            cardCornerRadiusMm: cornerRadiusMm,
            cardBackgroundColorHex: cfg.backgroundColorHex,
            backgroundImageRelPath: cfg.backgroundImageRelPath,
            backgroundImageOpacity: cfg.backgroundImageOpacity,
            decorativeBorderStyle: cfg.borderStyle,
            showAmbientCircles: true,
            blocks: blocks
        )
    }
}

// MARK: - Curated Starter Presets

public struct LayoutCanvasPresetItem: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let subtitle: String
    public let canvas: LayoutCanvas

    public init(id: String, name: String, subtitle: String, canvas: LayoutCanvas) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.canvas = canvas
    }
}

public enum LayoutCanvasPresets {
    public static func documentPresets(for kind: DocumentKind) -> [LayoutCanvasPresetItem] {
        // 1. Swiss Minimal (classic Chiffres / GrandTotal)
        let minimalCfg = LayoutConfig(
            footerMode: kind == .estimate ? .estimateSignature : .swissQRAndBank,
            showVatExemptionNotice: kind == .invoice,
            showCGVAnnex: true
        )
        let minimal = LayoutCanvasSynthesizer.fromDocumentLayout(minimalCfg, kind: kind)

        // 2. Modern Studio (accent top bar, tinted table header, page numbering)
        var modern = minimal
        modern.defaultFontFamily = "Avenir Next"
        modern.defaultAccentColorHex = "#D63B22"
        modern.defaultRuleColorHex = "#D4D4DC"
        modern.paletteSwatches = ["#111114", "#5F606B", "#D63B22", "#F4F4F6", "#FFFFFF"]
        modern.blocks.insert(CanvasBlock(
            id: "preset-accent-bar",
            kind: .shapeRect,
            name: "Top Accent Bar",
            xMm: 0,
            yMm: 0,
            widthMm: 210,
            heightMm: 3,
            pageVisibility: .allPages,
            boxStyle: BlockBoxStyle(fillColorHex: "#D63B22", fillOpacity: 1.0),
            shapeConfig: ShapeRectBlockConfig(shapeKind: .rectangle)
        ), at: 0)
        if let tIdx = modern.blocks.firstIndex(where: { $0.kind == .lineItemsTable }) {
            modern.blocks[tIdx].tableConfig?.headerStyle = .tintedBand
            modern.blocks[tIdx].tableConfig?.headerFillHex = "#F4F4F6"
            modern.blocks[tIdx].tableConfig?.headerUppercase = true
            modern.blocks[tIdx].tableConfig?.showRowSeparators = true
        }
        modern.blocks.append(CanvasBlock(
            id: "preset-page-number",
            kind: .customText,
            name: "Page Counter",
            xMm: 145,
            yMm: 282,
            widthMm: 44,
            heightMm: 7,
            pageVisibility: .allPages,
            typography: BlockTypography(fontSizePt: 8, alignment: .trailing, textColorHex: "#6C6D79"),
            textConfig: CustomTextBlockConfig(textFR: "Page {page} / {pages}", textEN: "Page {page} / {pages}", textDE: "Seite {page} / {pages}", useSingleText: false)
        ))

        // 3. SIX Swiss QR-Bill Standard (Full 105 mm bottom payment slip for invoices)
        var sixQR = minimal
        sixQR.defaultFontFamily = "Helvetica Neue"
        if kind == .invoice, let pIdx = sixQR.blocks.firstIndex(where: { $0.kind == .paymentFooter }) {
            sixQR.blocks[pIdx].xMm = 0
            sixQR.blocks[pIdx].yMm = 192
            sixQR.blocks[pIdx].widthMm = 210
            sixQR.blocks[pIdx].heightMm = 105
            sixQR.blocks[pIdx].paymentConfig?.footerMode = .fullSwissQRBill
        }

        return [
            LayoutCanvasPresetItem(id: "swiss-minimal", name: "Swiss Minimal", subtitle: "Clean monochrome Swiss layout", canvas: minimal),
            LayoutCanvasPresetItem(id: "modern-studio", name: "Modern Studio", subtitle: "Top accent bar, tinted table header & page counter", canvas: modern),
            LayoutCanvasPresetItem(id: "six-qr-bill", name: kind == .invoice ? "SIX Swiss QR-Bill" : "Classic Agency", subtitle: kind == .invoice ? "Full 105 mm SIX payment slip with perforation" : "Structured agency layout", canvas: sixQR)
        ]
    }

    public static func voucherPresets() -> [LayoutCanvasPresetItem] {
        let deepNavy = LayoutCanvasSynthesizer.fromVoucherLayout(VoucherLayoutConfig(
            pageFormat: .a5Landscape,
            marginMm: 8,
            backgroundColorHex: "#0A1926",
            accentColorHex: "#2A4A5E",
            textColorHex: "#FFFFFF",
            mutedColorHex: "#8FA3B3",
            borderStyle: .none,
            fontFamily: "Georgia",
            renderLogoInLightColor: true
        ))

        let sageLinen = LayoutCanvasSynthesizer.fromVoucherLayout(VoucherLayoutConfig(
            pageFormat: .a5Landscape,
            marginMm: 8,
            backgroundColorHex: "#FAF8F5",
            accentColorHex: "#5E7164",
            textColorHex: "#1D221F",
            mutedColorHex: "#626B65",
            borderStyle: .thinFrame,
            fontFamily: "Baskerville",
            renderLogoInLightColor: false
        ))

        let swissMinimal = LayoutCanvasSynthesizer.fromVoucherLayout(VoucherLayoutConfig(
            pageFormat: .a5Landscape,
            marginMm: 8,
            backgroundColorHex: "#FFFFFF",
            accentColorHex: "#D63B22",
            textColorHex: "#111114",
            mutedColorHex: "#5F606B",
            borderStyle: .accentBarTop,
            fontFamily: "Helvetica Neue",
            renderLogoInLightColor: false
        ))

        return [
            LayoutCanvasPresetItem(id: "v-deep-navy", name: "Deep Navy", subtitle: "Dark editorial A5 landscape card", canvas: deepNavy),
            LayoutCanvasPresetItem(id: "v-sage-linen", name: "Sage Linen", subtitle: "Warm paper tone with thin frame", canvas: sageLinen),
            LayoutCanvasPresetItem(id: "v-swiss-minimal", name: "Swiss Minimal", subtitle: "Crisp white card with vermilion accent", canvas: swissMinimal)
        ]
    }
}

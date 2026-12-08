import Foundation
import GRDB

// MARK: - Voucher Enums

public enum VoucherType: String, Codable, CaseIterable, Sendable, Identifiable {
    case service
    case amount

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .service: return "Service"
        case .amount: return "Free Amount"
        }
    }
}

public enum VoucherDeliveryType: String, Codable, CaseIterable, Sendable, Identifiable {
    case printAtHome = "print-at-home"
    case printed = "printed"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .printAtHome: return "Print at Home (Email)"
        case .printed: return "Printed (Mail +2 CHF)"
        }
    }

    public var shortLabel: String {
        switch self {
        case .printAtHome: return "Email / PDF"
        case .printed: return "Printed"
        }
    }
}

public enum VoucherStatus: String, Codable, CaseIterable, Sendable, Identifiable {
    case pending
    case issued
    case redeemed
    case rejected
    case expired

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .pending: return "Pending"
        case .issued: return "Active"
        case .redeemed: return "Used"
        case .rejected: return "Rejected / Refunded"
        case .expired: return "Expired"
        }
    }
}

public enum VoucherSource: String, Codable, CaseIterable, Sendable, Identifiable {
    case manual
    case stripe

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .manual: return "Manual"
        case .stripe: return "Stripe"
        }
    }
}

// MARK: - Voucher Record

public struct Voucher: Codable, Hashable, Sendable, Identifiable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "vouchers"

    public var id: String
    public var code: String
    public var clientId: String?
    public var source: VoucherSource
    public var status: VoucherStatus
    public var voucherType: VoucherType
    public var deliveryType: VoucherDeliveryType
    public var buyerName: String
    public var buyerEmail: String
    public var recipientName: String
    public var serviceId: String
    public var serviceName: String
    public var serviceOriginalPriceCHF: String?
    public var serviceVoucherPriceCHF: String?
    /// Net voucher value in CHF (excludes shipping). For Stripe, verified from `amount_received / 100 - shippingFee`.
    public var voucherValueCHF: String
    public var shippingFeeCHF: String
    /// Actual total paid in CHF (source of truth from Stripe `amount_received / 100` when synced).
    public var amountPaidCHF: String
    /// Raw Stripe `metadata.originalAmount` preserved for cross-check visibility.
    public var metadataOriginalAmountCHF: String?
    public var hasAmountDiscrepancy: Bool
    public var isPaid: Bool
    public var currencyCode: String
    public var purchaseDate: Date
    public var validUntil: Date?
    public var redeemedAt: Date?
    public var redemptionNotes: String
    public var layoutId: String?
    public var language: DocumentLanguage
    public var notes: String
    public var stripePaymentIntentId: String?
    public var stripeDescription: String
    public var stripeSyncedAt: Date?
    public var archived: Bool
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: String = UUID().uuidString,
        code: String = "",
        clientId: String? = nil,
        source: VoucherSource = .manual,
        status: VoucherStatus = .issued,
        voucherType: VoucherType = .amount,
        deliveryType: VoucherDeliveryType = .printAtHome,
        buyerName: String = "",
        buyerEmail: String = "",
        recipientName: String = "",
        serviceId: String = "",
        serviceName: String = "",
        serviceOriginalPriceCHF: Decimal? = nil,
        serviceVoucherPriceCHF: Decimal? = nil,
        voucherValueCHF: Decimal = 0,
        shippingFeeCHF: Decimal = 0,
        amountPaidCHF: Decimal? = nil,
        metadataOriginalAmountCHF: Decimal? = nil,
        hasAmountDiscrepancy: Bool = false,
        isPaid: Bool = true,
        currencyCode: String = "CHF",
        purchaseDate: Date = Date(),
        validUntil: Date? = nil,
        redeemedAt: Date? = nil,
        redemptionNotes: String = "",
        layoutId: String? = DefaultVoucherLayouts.a5LandscapeId,
        language: DocumentLanguage = .fr,
        notes: String = "",
        stripePaymentIntentId: String? = nil,
        stripeDescription: String = "",
        stripeSyncedAt: Date? = nil,
        archived: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.code = code
        self.clientId = clientId
        self.source = source
        self.status = status
        self.voucherType = voucherType
        self.deliveryType = deliveryType
        self.buyerName = buyerName
        self.buyerEmail = buyerEmail
        self.recipientName = recipientName
        self.serviceId = serviceId
        self.serviceName = serviceName
        self.serviceOriginalPriceCHF = serviceOriginalPriceCHF?.exactString
        self.serviceVoucherPriceCHF = serviceVoucherPriceCHF?.exactString
        self.voucherValueCHF = voucherValueCHF.exactString
        self.shippingFeeCHF = shippingFeeCHF.exactString
        self.amountPaidCHF = (amountPaidCHF ?? (voucherValueCHF + shippingFeeCHF)).exactString
        self.metadataOriginalAmountCHF = metadataOriginalAmountCHF?.exactString
        self.hasAmountDiscrepancy = hasAmountDiscrepancy
        self.isPaid = isPaid
        self.currencyCode = currencyCode
        self.purchaseDate = purchaseDate
        self.validUntil = validUntil
        self.redeemedAt = redeemedAt
        self.redemptionNotes = redemptionNotes
        self.layoutId = layoutId
        self.language = language
        self.notes = notes
        self.stripePaymentIntentId = stripePaymentIntentId
        self.stripeDescription = stripeDescription
        self.stripeSyncedAt = stripeSyncedAt
        self.archived = archived
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var voucherValueDecimal: Decimal { Decimal.parse(voucherValueCHF) }
    public var shippingFeeDecimal: Decimal { Decimal.parse(shippingFeeCHF) }
    public var amountPaidDecimal: Decimal { Decimal.parse(amountPaidCHF) }
    public var serviceOriginalPriceDecimal: Decimal? {
        serviceOriginalPriceCHF.flatMap { $0.isEmpty ? nil : Decimal.parse($0) }
    }
    public var serviceVoucherPriceDecimal: Decimal? {
        serviceVoucherPriceCHF.flatMap { $0.isEmpty ? nil : Decimal.parse($0) }
    }
    public var metadataOriginalAmountDecimal: Decimal? {
        metadataOriginalAmountCHF.flatMap { $0.isEmpty ? nil : Decimal.parse($0) }
    }

    public var isUsed: Bool { status == .redeemed }

    public var displayTitle: String {
        if voucherType == .service, !serviceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return serviceName
        }
        return SwissFormat.amount(voucherValueDecimal, currency: currencyCode)
    }

    public var effectiveStatus: VoucherStatus {
        if (status == .issued || status == .pending), let validUntil, validUntil < Calendar.current.startOfDay(for: Date()) {
            return .expired
        }
        return status
    }

    public var countsAsAccountingRevenue: Bool {
        isPaid && !archived && status != .rejected && amountPaidDecimal > 0
    }

    /// How a voucher relates to a given `Client`: explicit foreign key first,
    /// then fallback matching by buyer email, buyer name, or recipient name.
    public func clientMatchRole(for client: Client) -> VoucherClientMatchRole? {
        if let linkedId = clientId, !linkedId.isEmpty {
            return linkedId == client.id ? .linked : nil
        }

        let clientEmail = Self.normalizedEmail(client.email)
        let vEmail = Self.normalizedEmail(buyerEmail)
        if !clientEmail.isEmpty && !vEmail.isEmpty && clientEmail == vEmail {
            return .buyer
        }

        let clientNames = Set(
            [client.organization, client.contactFullName, client.displayName]
                .map(Self.normalizedName)
                .filter { !$0.isEmpty && $0 != "unnamed client" }
        )
        guard !clientNames.isEmpty else { return nil }

        let vBuyer = Self.normalizedName(buyerName)
        if !vBuyer.isEmpty && clientNames.contains(vBuyer) {
            return .buyer
        }

        let vRecipient = Self.normalizedName(recipientName)
        if !vRecipient.isEmpty && clientNames.contains(vRecipient) {
            return .recipient
        }

        return nil
    }

    private static func normalizedEmail(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func normalizedName(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

public enum VoucherClientMatchRole: String, Hashable, Sendable {
    case linked
    case buyer
    case recipient

    public var badgeLabel: String? {
        switch self {
        case .linked: return nil
        case .buyer: return "Buyer"
        case .recipient: return "Recipient"
        }
    }
}

// MARK: - Voucher Layout Models

public enum VoucherPageFormat: String, Codable, CaseIterable, Sendable, Identifiable {
    case a5Landscape = "a5_landscape"
    case a4Portrait = "a4_portrait"
    case a6Landscape = "a6_landscape"
    case dlLandscape = "dl_landscape"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .a5Landscape: return "A5 Landscape (210 × 148 mm)"
        case .a4Portrait: return "A4 Portrait (210 × 297 mm)"
        case .a6Landscape: return "A6 Landscape (148 × 105 mm)"
        case .dlLandscape: return "DL Card (210 × 99 mm)"
        }
    }

    public var shortName: String {
        switch self {
        case .a5Landscape: return "A5"
        case .a4Portrait: return "A4"
        case .a6Landscape: return "A6"
        case .dlLandscape: return "DL"
        }
    }

    /// Page size in PostScript points (1 mm = 2.83464567 pt).
    public var sizePt: (width: Double, height: Double) {
        switch self {
        case .a5Landscape: return (595.28, 419.53)
        case .a4Portrait: return (595.28, 841.89)
        case .a6Landscape: return (419.53, 297.64)
        case .dlLandscape: return (595.28, 280.63)
        }
    }
}

public enum VoucherBorderStyle: String, Codable, CaseIterable, Sendable, Identifiable {
    case none
    case thinFrame = "thin_frame"
    case doubleFrame = "double_frame"
    case accentBarTop = "accent_bar_top"
    case accentBarLeft = "accent_bar_left"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: return "None"
        case .thinFrame: return "Thin Frame"
        case .doubleFrame: return "Double Classic Frame"
        case .accentBarTop: return "Top Accent Band"
        case .accentBarLeft: return "Left Accent Band"
        }
    }
}

public struct VoucherLayoutConfig: Codable, Hashable, Sendable {
    public var pageFormat: VoucherPageFormat
    public var marginMm: Double
    public var backgroundColorHex: String
    public var accentColorHex: String
    public var textColorHex: String
    public var mutedColorHex: String
    public var borderStyle: VoucherBorderStyle

    public var fontFamily: String
    public var titleFontSizePt: Double
    public var bodyFontSizePt: Double

    public var showLogo: Bool
    public var logoSizeMm: Double
    public var renderLogoInLightColor: Bool
    public var logoAssetRelPath: String?
    public var backgroundImageRelPath: String?
    public var backgroundImageOpacity: Double

    public var eyebrowFR: String
    public var eyebrowEN: String
    public var eyebrowDE: String
    public var brandTitle: String
    public var brandSubtitle: String

    public var showRecipient: Bool
    public var showBuyer: Bool
    public var showValueAmount: Bool
    public var showVoucherCode: Bool
    public var showValidityDate: Bool
    public var showDeliveryNote: Bool

    public var footerNoteFR: String
    public var footerNoteEN: String
    public var footerNoteDE: String
    public var footerContactOverride: String

    // Unified Free-Form Visual Canvas (optional for backward compatibility)
    public var canvas: LayoutCanvas?

    public init(
        pageFormat: VoucherPageFormat = .a5Landscape,
        marginMm: Double = 8,
        backgroundColorHex: String = "#0A1926",
        accentColorHex: String = "#2A4A5E",
        textColorHex: String = "#FFFFFF",
        mutedColorHex: String = "#8FA3B3",
        borderStyle: VoucherBorderStyle = .none,
        fontFamily: String = "Georgia",
        titleFontSizePt: Double = 34,
        bodyFontSizePt: Double = 11,
        showLogo: Bool = true,
        logoSizeMm: Double = 22,
        renderLogoInLightColor: Bool = true,
        logoAssetRelPath: String? = nil,
        backgroundImageRelPath: String? = nil,
        backgroundImageOpacity: Double = 0.14,
        eyebrowFR: String = "BON CADEAU",
        eyebrowEN: String = "GIFT VOUCHER",
        eyebrowDE: String = "GESCHENKGUTSCHEIN",
        brandTitle: String = "",
        brandSubtitle: String = "",
        showRecipient: Bool = true,
        showBuyer: Bool = false,
        showValueAmount: Bool = true,
        showVoucherCode: Bool = true,
        showValidityDate: Bool = true,
        showDeliveryNote: Bool = false,
        footerNoteFR: String = "",
        footerNoteEN: String = "",
        footerNoteDE: String = "",
        footerContactOverride: String = "",
        canvas: LayoutCanvas? = nil
    ) {
        self.pageFormat = pageFormat
        self.marginMm = marginMm
        self.backgroundColorHex = backgroundColorHex
        self.accentColorHex = accentColorHex
        self.textColorHex = textColorHex
        self.mutedColorHex = mutedColorHex
        self.borderStyle = borderStyle
        self.fontFamily = fontFamily
        self.titleFontSizePt = titleFontSizePt
        self.bodyFontSizePt = bodyFontSizePt
        self.showLogo = showLogo
        self.logoSizeMm = logoSizeMm
        self.renderLogoInLightColor = renderLogoInLightColor
        self.logoAssetRelPath = logoAssetRelPath
        self.backgroundImageRelPath = backgroundImageRelPath
        self.backgroundImageOpacity = backgroundImageOpacity
        self.eyebrowFR = eyebrowFR
        self.eyebrowEN = eyebrowEN
        self.eyebrowDE = eyebrowDE
        self.brandTitle = brandTitle
        self.brandSubtitle = brandSubtitle
        self.showRecipient = showRecipient
        self.showBuyer = showBuyer
        self.showValueAmount = showValueAmount
        self.showVoucherCode = showVoucherCode
        self.showValidityDate = showValidityDate
        self.showDeliveryNote = showDeliveryNote
        self.footerNoteFR = footerNoteFR
        self.footerNoteEN = footerNoteEN
        self.footerNoteDE = footerNoteDE
        self.footerContactOverride = footerContactOverride
        self.canvas = canvas
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = VoucherLayoutConfig()
        self.pageFormat = try c.decodeIfPresent(VoucherPageFormat.self, forKey: .pageFormat) ?? d.pageFormat
        self.marginMm = try c.decodeIfPresent(Double.self, forKey: .marginMm) ?? d.marginMm
        self.backgroundColorHex = try c.decodeIfPresent(String.self, forKey: .backgroundColorHex) ?? d.backgroundColorHex
        self.accentColorHex = try c.decodeIfPresent(String.self, forKey: .accentColorHex) ?? d.accentColorHex
        self.textColorHex = try c.decodeIfPresent(String.self, forKey: .textColorHex) ?? d.textColorHex
        self.mutedColorHex = try c.decodeIfPresent(String.self, forKey: .mutedColorHex) ?? d.mutedColorHex
        self.borderStyle = try c.decodeIfPresent(VoucherBorderStyle.self, forKey: .borderStyle) ?? d.borderStyle
        self.fontFamily = try c.decodeIfPresent(String.self, forKey: .fontFamily) ?? d.fontFamily
        self.titleFontSizePt = try c.decodeIfPresent(Double.self, forKey: .titleFontSizePt) ?? d.titleFontSizePt
        self.bodyFontSizePt = try c.decodeIfPresent(Double.self, forKey: .bodyFontSizePt) ?? d.bodyFontSizePt
        self.showLogo = try c.decodeIfPresent(Bool.self, forKey: .showLogo) ?? d.showLogo
        self.logoSizeMm = try c.decodeIfPresent(Double.self, forKey: .logoSizeMm) ?? d.logoSizeMm
        self.renderLogoInLightColor = try c.decodeIfPresent(Bool.self, forKey: .renderLogoInLightColor) ?? false
        self.logoAssetRelPath = try c.decodeIfPresent(String.self, forKey: .logoAssetRelPath)
        self.backgroundImageRelPath = try c.decodeIfPresent(String.self, forKey: .backgroundImageRelPath)
        self.backgroundImageOpacity = try c.decodeIfPresent(Double.self, forKey: .backgroundImageOpacity) ?? d.backgroundImageOpacity
        self.eyebrowFR = try c.decodeIfPresent(String.self, forKey: .eyebrowFR) ?? d.eyebrowFR
        self.eyebrowEN = try c.decodeIfPresent(String.self, forKey: .eyebrowEN) ?? d.eyebrowEN
        self.eyebrowDE = try c.decodeIfPresent(String.self, forKey: .eyebrowDE) ?? d.eyebrowDE
        self.brandTitle = try c.decodeIfPresent(String.self, forKey: .brandTitle) ?? d.brandTitle
        self.brandSubtitle = try c.decodeIfPresent(String.self, forKey: .brandSubtitle) ?? d.brandSubtitle
        self.showRecipient = try c.decodeIfPresent(Bool.self, forKey: .showRecipient) ?? d.showRecipient
        self.showBuyer = try c.decodeIfPresent(Bool.self, forKey: .showBuyer) ?? d.showBuyer
        self.showValueAmount = try c.decodeIfPresent(Bool.self, forKey: .showValueAmount) ?? d.showValueAmount
        self.showVoucherCode = try c.decodeIfPresent(Bool.self, forKey: .showVoucherCode) ?? d.showVoucherCode
        self.showValidityDate = try c.decodeIfPresent(Bool.self, forKey: .showValidityDate) ?? d.showValidityDate
        self.showDeliveryNote = try c.decodeIfPresent(Bool.self, forKey: .showDeliveryNote) ?? d.showDeliveryNote
        self.footerNoteFR = try c.decodeIfPresent(String.self, forKey: .footerNoteFR) ?? d.footerNoteFR
        self.footerNoteEN = try c.decodeIfPresent(String.self, forKey: .footerNoteEN) ?? d.footerNoteEN
        self.footerNoteDE = try c.decodeIfPresent(String.self, forKey: .footerNoteDE) ?? d.footerNoteDE
        self.footerContactOverride = try c.decodeIfPresent(String.self, forKey: .footerContactOverride) ?? d.footerContactOverride
        self.canvas = try c.decodeIfPresent(LayoutCanvas.self, forKey: .canvas)
    }

    public func resolvedCanvas() -> LayoutCanvas {
        canvas ?? LayoutCanvasSynthesizer.fromVoucherLayout(self)
    }

    public func eyebrow(for language: DocumentLanguage) -> String {
        switch language {
        case .fr: return eyebrowFR
        case .en: return eyebrowEN
        case .de: return eyebrowDE
        }
    }

    public func footerNote(for language: DocumentLanguage) -> String {
        switch language {
        case .fr: return footerNoteFR
        case .en: return footerNoteEN
        case .de: return footerNoteDE
        }
    }
}

public struct VoucherLayout: Codable, Hashable, Sendable, Identifiable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "voucher_layouts"

    public var id: String
    public var name: String
    public var isDefault: Bool
    public var archived: Bool
    public var configJson: String
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: String = UUID().uuidString,
        name: String,
        isDefault: Bool = false,
        archived: Bool = false,
        config: VoucherLayoutConfig = VoucherLayoutConfig(),
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.isDefault = isDefault
        self.archived = archived
        self.configJson = (try? String(data: JSONEncoder().encode(config), encoding: .utf8)) ?? "{}"
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var config: VoucherLayoutConfig {
        get {
            guard let data = configJson.data(using: .utf8),
                  let decoded = try? JSONDecoder().decode(VoucherLayoutConfig.self, from: data)
            else {
                return VoucherLayoutConfig()
            }
            return decoded
        }
        set {
            if let data = try? JSONEncoder().encode(newValue),
               let str = String(data: data, encoding: .utf8) {
                configJson = str
            }
        }
    }
}

public enum DefaultVoucherLayouts {
    public static let a5LandscapeId = "voucher-layout-a5"
    public static let a4PrintableId = "voucher-layout-a4"

    public static func seedTemplates() -> [VoucherLayout] {
        let a5 = VoucherLayout(
            id: a5LandscapeId,
            name: "Bon Cadeau — A5 Paysage",
            isDefault: true,
            config: VoucherLayoutConfig(
                pageFormat: .a5Landscape,
                marginMm: 8,
                backgroundColorHex: "#0A1926",
                accentColorHex: "#2A4A5E",
                textColorHex: "#FFFFFF",
                mutedColorHex: "#8FA3B3",
                borderStyle: .none,
                fontFamily: "Georgia",
                titleFontSizePt: 34,
                bodyFontSizePt: 11,
                showLogo: true,
                logoSizeMm: 22,
                renderLogoInLightColor: true
            )
        )

        let a4 = VoucherLayout(
            id: a4PrintableId,
            name: "Bon Cadeau — A4 Imprimable",
            isDefault: false,
            config: VoucherLayoutConfig(
                pageFormat: .a4Portrait,
                marginMm: 16,
                backgroundColorHex: "#0A1926",
                accentColorHex: "#2A4A5E",
                textColorHex: "#FFFFFF",
                mutedColorHex: "#8FA3B3",
                borderStyle: .none,
                fontFamily: "Georgia",
                titleFontSizePt: 32,
                bodyFontSizePt: 11,
                showLogo: true,
                logoSizeMm: 22,
                renderLogoInLightColor: true
            )
        )

        return [a5, a4]
    }
}

import Foundation
import GRDB

// MARK: - Business Profile

public struct BusinessProfile: Codable, Hashable, Sendable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "business_profile"

    public var id: String
    public var firstName: String
    public var lastName: String
    public var organization: String
    public var address: String
    public var zip: String
    public var city: String
    public var state: String
    public var countryCode: String
    public var email: String
    public var phone: String
    public var website: String
    public var bankName: String
    public var iban: String
    public var bic: String
    public var vatNumber: String
    public var vatEnabledByDefault: Bool
    public var defaultVatRate: String // Exact Decimal string
    public var defaultCurrencyCode: String
    public var defaultPaymentDays: Int
    public var defaultHourlyRate: String // Exact Decimal string
    public var defaultEstimateLayoutId: String?
    public var defaultInvoiceLayoutId: String?
    public var nextEstimateNumber: Int
    public var nextInvoiceNumber: Int
    public var numberPadding: Int
    public var logoAssetRelPath: String?
    public var signatureAssetRelPath: String?
    public var pdfExportPattern: String
    public var externalId: String?
    // Voucher & Stripe settings (per portable package)
    public var includeVouchersInAccounting: Bool
    public var voucherCodePrefix: String
    public var nextVoucherNumber: Int
    public var defaultVoucherValidityMonths: Int
    public var defaultVoucherLayoutId: String?
    public var stripeAutoSyncOnLaunch: Bool
    public var stripeLastSyncTimestamp: Int?

    public init(
        id: String = "default",
        firstName: String = "",
        lastName: String = "",
        organization: String = "",
        address: String = "",
        zip: String = "",
        city: String = "",
        state: String = "",
        countryCode: String = "CH",
        email: String = "",
        phone: String = "",
        website: String = "",
        bankName: String = "",
        iban: String = "",
        bic: String = "",
        vatNumber: String = "",
        vatEnabledByDefault: Bool = false,
        defaultVatRate: Decimal = Decimal(string: "8.1") ?? 8.1,
        defaultCurrencyCode: String = "CHF",
        defaultPaymentDays: Int = 30,
        defaultHourlyRate: Decimal = 120,
        defaultEstimateLayoutId: String? = nil,
        defaultInvoiceLayoutId: String? = nil,
        nextEstimateNumber: Int = 1,
        nextInvoiceNumber: Int = 1,
        numberPadding: Int = 5,
        logoAssetRelPath: String? = nil,
        signatureAssetRelPath: String? = nil,
        pdfExportPattern: String = "{YYYY}_{MM}_{ProjectOrClient}.pdf",
        externalId: String? = nil,
        includeVouchersInAccounting: Bool = false,
        voucherCodePrefix: String = "BC",
        nextVoucherNumber: Int = 1,
        defaultVoucherValidityMonths: Int = 12,
        defaultVoucherLayoutId: String? = DefaultVoucherLayouts.a5LandscapeId,
        stripeAutoSyncOnLaunch: Bool = false,
        stripeLastSyncTimestamp: Int? = nil
    ) {
        self.id = id
        self.firstName = firstName
        self.lastName = lastName
        self.organization = organization
        self.address = address
        self.zip = zip
        self.city = city
        self.state = state
        self.countryCode = countryCode
        self.email = email
        self.phone = phone
        self.website = website
        self.bankName = bankName
        self.iban = iban
        self.bic = bic
        self.vatNumber = vatNumber
        self.vatEnabledByDefault = vatEnabledByDefault
        self.defaultVatRate = defaultVatRate.exactString
        self.defaultCurrencyCode = defaultCurrencyCode
        self.defaultPaymentDays = defaultPaymentDays
        self.defaultHourlyRate = defaultHourlyRate.exactString
        self.defaultEstimateLayoutId = defaultEstimateLayoutId
        self.defaultInvoiceLayoutId = defaultInvoiceLayoutId
        self.nextEstimateNumber = nextEstimateNumber
        self.nextInvoiceNumber = nextInvoiceNumber
        self.numberPadding = numberPadding
        self.logoAssetRelPath = logoAssetRelPath
        self.signatureAssetRelPath = signatureAssetRelPath
        self.pdfExportPattern = pdfExportPattern
        self.externalId = externalId
        self.includeVouchersInAccounting = includeVouchersInAccounting
        self.voucherCodePrefix = voucherCodePrefix
        self.nextVoucherNumber = nextVoucherNumber
        self.defaultVoucherValidityMonths = defaultVoucherValidityMonths
        self.defaultVoucherLayoutId = defaultVoucherLayoutId
        self.stripeAutoSyncOnLaunch = stripeAutoSyncOnLaunch
        self.stripeLastSyncTimestamp = stripeLastSyncTimestamp
    }

    public var displayName: String {
        let full = [firstName, lastName].filter { !$0.isEmpty }.joined(separator: " ")
        return full.isEmpty ? organization : full
    }

    public var defaultVatRateDecimal: Decimal { Decimal.parse(defaultVatRate) }
    public var defaultHourlyRateDecimal: Decimal { Decimal.parse(defaultHourlyRate) }

    public var countryDisplayName: String {
        switch countryCode.uppercased() {
        case "CH": return "Switzerland"
        case "FR": return "France"
        case "DE": return "Germany"
        default: return countryCode
        }
    }
}

// MARK: - Currency

public struct CurrencyRecord: Codable, Hashable, Sendable, Identifiable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "currencies"

    public var code: String
    public var symbol: String
    public var exchangeRateToCHF: String
    public var isDefault: Bool
    public var externalId: String?

    public var id: String { code }
    public var rateDecimal: Decimal { Decimal.parse(exchangeRateToCHF) }

    public init(
        code: String,
        symbol: String,
        exchangeRateToCHF: Decimal = 1,
        isDefault: Bool = false,
        externalId: String? = nil
    ) {
        self.code = code
        self.symbol = symbol
        self.exchangeRateToCHF = exchangeRateToCHF.exactString
        self.isDefault = isDefault
        self.externalId = externalId
    }
}

// MARK: - Payment Method

public struct PaymentMethod: Codable, Hashable, Sendable, Identifiable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "payment_methods"

    public var id: String
    public var name: String
    public var bankName: String
    public var iban: String
    public var bic: String
    public var instructions: String
    public var isDefault: Bool
    public var externalId: String?

    public init(
        id: String = UUID().uuidString,
        name: String,
        bankName: String = "",
        iban: String = "",
        bic: String = "",
        instructions: String = "",
        isDefault: Bool = false,
        externalId: String? = nil
    ) {
        self.id = id
        self.name = name
        self.bankName = bankName
        self.iban = iban
        self.bic = bic
        self.instructions = instructions
        self.isDefault = isDefault
        self.externalId = externalId
    }
}

// MARK: - Client

public struct Client: Codable, Hashable, Sendable, Identifiable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "clients"

    public var id: String
    public var clientNumber: String
    public var organization: String
    public var firstName: String
    public var lastName: String
    public var salutation: String
    public var title: String
    public var address: String
    public var zip: String
    public var city: String
    public var countryCode: String
    public var email: String
    public var phone: String
    public var defaultCurrencyCode: String
    public var defaultLanguage: DocumentLanguage
    public var defaultPaymentDays: Int
    public var defaultHourlyRate: String?
    public var defaultPaymentMethodId: String?
    public var defaultEstimateLayoutId: String?
    public var defaultInvoiceLayoutId: String?
    public var clientGroup: String
    public var notes: String
    public var archived: Bool
    public var createdAt: Date
    public var updatedAt: Date
    public var externalSource: String?
    public var externalId: String?
    public var externalHash: String?
    public var locallyModified: Bool

    public init(
        id: String = UUID().uuidString,
        clientNumber: String = "",
        organization: String = "",
        firstName: String = "",
        lastName: String = "",
        salutation: String = "",
        title: String = "",
        address: String = "",
        zip: String = "",
        city: String = "",
        countryCode: String = "CH",
        email: String = "",
        phone: String = "",
        defaultCurrencyCode: String = "CHF",
        defaultLanguage: DocumentLanguage = .fr,
        defaultPaymentDays: Int = 30,
        defaultHourlyRate: Decimal? = nil,
        defaultPaymentMethodId: String? = nil,
        defaultEstimateLayoutId: String? = nil,
        defaultInvoiceLayoutId: String? = nil,
        clientGroup: String = "National",
        notes: String = "",
        archived: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        externalSource: String? = nil,
        externalId: String? = nil,
        externalHash: String? = nil,
        locallyModified: Bool = false
    ) {
        self.id = id
        self.clientNumber = clientNumber
        self.organization = organization
        self.firstName = firstName
        self.lastName = lastName
        self.salutation = salutation
        self.title = title
        self.address = address
        self.zip = zip
        self.city = city
        self.countryCode = countryCode
        self.email = email
        self.phone = phone
        self.defaultCurrencyCode = defaultCurrencyCode
        self.defaultLanguage = defaultLanguage
        self.defaultPaymentDays = defaultPaymentDays
        self.defaultHourlyRate = defaultHourlyRate?.exactString
        self.defaultPaymentMethodId = defaultPaymentMethodId
        self.defaultEstimateLayoutId = defaultEstimateLayoutId
        self.defaultInvoiceLayoutId = defaultInvoiceLayoutId
        self.clientGroup = clientGroup
        self.notes = notes
        self.archived = archived
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.externalSource = externalSource
        self.externalId = externalId
        self.externalHash = externalHash
        self.locallyModified = locallyModified
    }

    public var displayName: String {
        if !organization.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return organization
        }
        let person = [firstName, lastName].filter { !$0.isEmpty }.joined(separator: " ")
        return person.isEmpty ? "Unnamed Client" : person
    }

    public var contactFullName: String {
        [firstName, lastName].filter { !$0.isEmpty }.joined(separator: " ")
    }

    public var formattedAddressLines: [String] {
        var lines: [String] = []
        if !organization.isEmpty { lines.append(organization) }
        let contact = contactFullName
        if !contact.isEmpty && contact != organization { lines.append(contact) }
        for line in address.components(separatedBy: .newlines) where !line.trimmingCharacters(in: .whitespaces).isEmpty {
            lines.append(line)
        }
        let cityLine = [zip, city].filter { !$0.isEmpty }.joined(separator: " ")
        if !cityLine.isEmpty { lines.append(cityLine) }
        if !countryCode.isEmpty && countryCode.uppercased() != "CH" {
            let locale = Locale(identifier: "fr_CH")
            let name = locale.localizedString(forRegionCode: countryCode) ?? countryCode
            lines.append(name)
        }
        return lines
    }

    public var defaultHourlyRateDecimal: Decimal? {
        guard let defaultHourlyRate, !defaultHourlyRate.isEmpty else { return nil }
        return Decimal.parse(defaultHourlyRate)
    }
}

// MARK: - Project

public struct Project: Codable, Hashable, Sendable, Identifiable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "projects"

    public var id: String
    public var clientId: String
    public var name: String
    public var notes: String
    public var defaultCurrencyCode: String?
    public var defaultHourlyRate: String?
    public var archived: Bool
    public var createdAt: Date
    public var updatedAt: Date
    public var externalSource: String?
    public var externalId: String?
    public var externalHash: String?
    public var locallyModified: Bool

    public init(
        id: String = UUID().uuidString,
        clientId: String,
        name: String,
        notes: String = "",
        defaultCurrencyCode: String? = nil,
        defaultHourlyRate: Decimal? = nil,
        archived: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        externalSource: String? = nil,
        externalId: String? = nil,
        externalHash: String? = nil,
        locallyModified: Bool = false
    ) {
        self.id = id
        self.clientId = clientId
        self.name = name
        self.notes = notes
        self.defaultCurrencyCode = defaultCurrencyCode
        self.defaultHourlyRate = defaultHourlyRate?.exactString
        self.archived = archived
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.externalSource = externalSource
        self.externalId = externalId
        self.externalHash = externalHash
        self.locallyModified = locallyModified
    }

    public var defaultHourlyRateDecimal: Decimal? {
        guard let defaultHourlyRate, !defaultHourlyRate.isEmpty else { return nil }
        return Decimal.parse(defaultHourlyRate)
    }
}

// MARK: - Catalog Item

public struct CatalogItem: Codable, Hashable, Sendable, Identifiable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "catalog_items"

    public var id: String
    public var title: String
    public var notes: String
    public var quantity: String
    public var unit: String
    public var unitPrice: String
    public var currencyCode: String
    public var archived: Bool
    public var createdAt: Date
    public var externalSource: String?
    public var externalId: String?
    public var externalHash: String?
    public var locallyModified: Bool

    public init(
        id: String = UUID().uuidString,
        title: String,
        notes: String = "",
        quantity: Decimal = 1,
        unit: String = "",
        unitPrice: Decimal = 0,
        currencyCode: String = "CHF",
        archived: Bool = false,
        createdAt: Date = Date(),
        externalSource: String? = nil,
        externalId: String? = nil,
        externalHash: String? = nil,
        locallyModified: Bool = false
    ) {
        self.id = id
        self.title = title
        self.notes = notes
        self.quantity = quantity.exactString
        self.unit = unit
        self.unitPrice = unitPrice.exactString
        self.currencyCode = currencyCode
        self.archived = archived
        self.createdAt = createdAt
        self.externalSource = externalSource
        self.externalId = externalId
        self.externalHash = externalHash
        self.locallyModified = locallyModified
    }

    public var quantityDecimal: Decimal { Decimal.parse(quantity) }
    public var unitPriceDecimal: Decimal { Decimal.parse(unitPrice) }
}

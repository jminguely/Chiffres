import Foundation
import GRDB

// MARK: - Document (Estimate or Invoice)

public struct Document: Codable, Hashable, Sendable, Identifiable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "documents"

    public var id: String
    public var kind: DocumentKind
    public var number: String
    public var title: String
    public var notes: String
    public var status: DocumentStatus
    public var isLocked: Bool
    public var clientId: String?
    public var projectId: String?
    public var layoutId: String?
    public var paymentMethodId: String?
    public var sourceEstimateId: String?
    public var recurringTemplateId: String?
    public var billingFraction: String? // e.g. "0.5" for 50% deposit invoice
    public var issueDate: Date
    public var sentDate: Date?
    public var dueDate: Date?
    public var paymentDays: Int
    public var currencyCode: String
    public var exchangeRateToCHF: String
    public var vatEnabled: Bool
    public var vatRate: String
    public var documentDiscountPercent: String
    public var language: DocumentLanguage
    public var frozenPdfRelPath: String?
    public var cachedSubtotal: String
    public var cachedDiscount: String
    public var cachedTax: String
    public var cachedTotal: String
    public var cachedPaid: String
    public var cachedBalance: String
    public var archived: Bool
    public var createdAt: Date
    public var updatedAt: Date
    public var externalSource: String?
    public var externalId: String?
    public var externalHash: String?
    public var locallyModified: Bool

    public init(
        id: String = UUID().uuidString,
        kind: DocumentKind,
        number: String = "",
        title: String = "",
        notes: String = "",
        status: DocumentStatus = .draft,
        isLocked: Bool = false,
        clientId: String? = nil,
        projectId: String? = nil,
        layoutId: String? = nil,
        paymentMethodId: String? = nil,
        sourceEstimateId: String? = nil,
        recurringTemplateId: String? = nil,
        billingFraction: Decimal? = nil,
        issueDate: Date = Date(),
        sentDate: Date? = nil,
        dueDate: Date? = nil,
        paymentDays: Int = 30,
        currencyCode: String = "CHF",
        exchangeRateToCHF: Decimal = 1,
        vatEnabled: Bool = false,
        vatRate: Decimal = Decimal(string: "8.1") ?? 8.1,
        documentDiscountPercent: Decimal = 0,
        language: DocumentLanguage = .fr,
        frozenPdfRelPath: String? = nil,
        cachedSubtotal: Decimal = 0,
        cachedDiscount: Decimal = 0,
        cachedTax: Decimal = 0,
        cachedTotal: Decimal = 0,
        cachedPaid: Decimal = 0,
        cachedBalance: Decimal = 0,
        archived: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        externalSource: String? = nil,
        externalId: String? = nil,
        externalHash: String? = nil,
        locallyModified: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.number = number
        self.title = title
        self.notes = notes
        self.status = status
        self.isLocked = isLocked
        self.clientId = clientId
        self.projectId = projectId
        self.layoutId = layoutId
        self.paymentMethodId = paymentMethodId
        self.sourceEstimateId = sourceEstimateId
        self.recurringTemplateId = recurringTemplateId
        self.billingFraction = billingFraction?.exactString
        self.issueDate = issueDate
        self.sentDate = sentDate
        self.dueDate = dueDate
        self.paymentDays = paymentDays
        self.currencyCode = currencyCode
        self.exchangeRateToCHF = exchangeRateToCHF.exactString
        self.vatEnabled = vatEnabled
        self.vatRate = vatRate.exactString
        self.documentDiscountPercent = documentDiscountPercent.exactString
        self.language = language
        self.frozenPdfRelPath = frozenPdfRelPath
        self.cachedSubtotal = cachedSubtotal.exactString
        self.cachedDiscount = cachedDiscount.exactString
        self.cachedTax = cachedTax.exactString
        self.cachedTotal = cachedTotal.exactString
        self.cachedPaid = cachedPaid.exactString
        self.cachedBalance = cachedBalance.exactString
        self.archived = archived
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.externalSource = externalSource
        self.externalId = externalId
        self.externalHash = externalHash
        self.locallyModified = locallyModified
    }

    public var subtotalDecimal: Decimal { Decimal.parse(cachedSubtotal) }
    public var discountDecimal: Decimal { Decimal.parse(cachedDiscount) }
    public var taxDecimal: Decimal { Decimal.parse(cachedTax) }
    public var totalDecimal: Decimal { Decimal.parse(cachedTotal) }
    public var paidDecimal: Decimal { Decimal.parse(cachedPaid) }
    public var balanceDecimal: Decimal { Decimal.parse(cachedBalance) }
    public var exchangeRateDecimal: Decimal {
        let parsed = Decimal.parse(exchangeRateToCHF)
        return parsed > 0 ? parsed : 1
    }
    public var vatRateDecimal: Decimal { Decimal.parse(vatRate) }
    public var documentDiscountPercentDecimal: Decimal { Decimal.parse(documentDiscountPercent) }

    public var totalInCHF: Decimal {
        if currencyCode.uppercased() == "CHF" { return totalDecimal }
        return (totalDecimal * exchangeRateDecimal).rounded(scale: 2)
    }

    public var balanceInCHF: Decimal {
        if currencyCode.uppercased() == "CHF" { return balanceDecimal }
        return (balanceDecimal * exchangeRateDecimal).rounded(scale: 2)
    }

    public func isOverdue(asOf now: Date = Date()) -> Bool {
        guard kind == .invoice else { return false }
        guard status == .sent || status == .partiallyPaid else { return false }
        guard balanceDecimal > 0, let dueDate else { return false }
        return dueDate < Calendar.current.startOfDay(for: now)
    }

    public func daysOverdue(asOf now: Date = Date()) -> Int {
        guard isOverdue(asOf: now), let dueDate else { return 0 }
        let comps = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: dueDate), to: Calendar.current.startOfDay(for: now))
        return max(0, comps.day ?? 0)
    }
}

// MARK: - Document Line Item

public struct DocumentItem: Codable, Hashable, Sendable, Identifiable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "document_items"

    public var id: String
    public var documentId: String
    public var parentItemId: String?
    public var sortOrder: Int
    public var kind: LineItemKind
    public var title: String
    public var notes: String
    public var quantity: String
    public var unit: String
    public var durationSeconds: Int?
    public var unitPrice: String
    public var discountPercent: String
    public var percentage: String
    public var percentageMode: DynamicPercentageMode
    public var percentageScope: DynamicPercentageScope
    public var isOptional: Bool
    public var createdAt: Date
    public var externalSource: String?
    public var externalId: String?
    public var externalHash: String?

    public init(
        id: String = UUID().uuidString,
        documentId: String,
        parentItemId: String? = nil,
        sortOrder: Int = 0,
        kind: LineItemKind = .cost,
        title: String = "",
        notes: String = "",
        quantity: Decimal = 1,
        unit: String = "",
        durationSeconds: Int? = nil,
        unitPrice: Decimal = 0,
        discountPercent: Decimal = 0,
        percentage: Decimal = 0,
        percentageMode: DynamicPercentageMode = .subtract,
        percentageScope: DynamicPercentageScope = .precedingSection,
        isOptional: Bool = false,
        createdAt: Date = Date(),
        externalSource: String? = nil,
        externalId: String? = nil,
        externalHash: String? = nil
    ) {
        self.id = id
        self.documentId = documentId
        self.parentItemId = parentItemId
        self.sortOrder = sortOrder
        self.kind = kind
        self.title = title
        self.notes = notes
        self.quantity = quantity.exactString
        self.unit = unit
        self.durationSeconds = durationSeconds
        self.unitPrice = unitPrice.exactString
        self.discountPercent = discountPercent.exactString
        self.percentage = percentage.exactString
        self.percentageMode = percentageMode
        self.percentageScope = percentageScope
        self.isOptional = isOptional
        self.createdAt = createdAt
        self.externalSource = externalSource
        self.externalId = externalId
        self.externalHash = externalHash
    }

    public var quantityDecimal: Decimal { Decimal.parse(quantity) }
    public var unitPriceDecimal: Decimal { Decimal.parse(unitPrice) }
    public var discountPercentDecimal: Decimal { Decimal.parse(discountPercent) }
    public var percentageDecimal: Decimal { Decimal.parse(percentage) }
}

// MARK: - Payment

public struct Payment: Codable, Hashable, Sendable, Identifiable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "payments"

    public var id: String
    public var documentId: String
    public var paymentDate: Date
    public var amount: String
    public var currencyCode: String
    public var exchangeRateToCHF: String
    public var paymentMethodName: String
    public var reference: String
    public var notes: String
    public var createdAt: Date
    public var externalSource: String?
    public var externalId: String?
    public var externalHash: String?
    public var locallyModified: Bool

    public init(
        id: String = UUID().uuidString,
        documentId: String,
        paymentDate: Date = Date(),
        amount: Decimal,
        currencyCode: String = "CHF",
        exchangeRateToCHF: Decimal = 1,
        paymentMethodName: String = "BCF",
        reference: String = "",
        notes: String = "",
        createdAt: Date = Date(),
        externalSource: String? = nil,
        externalId: String? = nil,
        externalHash: String? = nil,
        locallyModified: Bool = false
    ) {
        self.id = id
        self.documentId = documentId
        self.paymentDate = paymentDate
        self.amount = amount.exactString
        self.currencyCode = currencyCode
        self.exchangeRateToCHF = exchangeRateToCHF.exactString
        self.paymentMethodName = paymentMethodName
        self.reference = reference
        self.notes = notes
        self.createdAt = createdAt
        self.externalSource = externalSource
        self.externalId = externalId
        self.externalHash = externalHash
        self.locallyModified = locallyModified
    }

    public var amountDecimal: Decimal { Decimal.parse(amount) }
    public var exchangeRateDecimal: Decimal {
        let parsed = Decimal.parse(exchangeRateToCHF)
        return parsed > 0 ? parsed : 1
    }

    public var amountInCHF: Decimal {
        if currencyCode.uppercased() == "CHF" { return amountDecimal }
        return (amountDecimal * exchangeRateDecimal).rounded(scale: 2)
    }
}

// MARK: - Audit Log & Historical Follow-Ups

public struct DocumentAuditLog: Codable, Hashable, Sendable, Identifiable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "document_audit_logs"

    public var id: String
    public var documentId: String?
    public var documentNumber: String
    public var timestamp: Date
    public var action: String
    public var details: String
    public var externalId: String?

    public init(
        id: String = UUID().uuidString,
        documentId: String? = nil,
        documentNumber: String = "",
        timestamp: Date = Date(),
        action: String,
        details: String = "",
        externalId: String? = nil
    ) {
        self.id = id
        self.documentId = documentId
        self.documentNumber = documentNumber
        self.timestamp = timestamp
        self.action = action
        self.details = details
        self.externalId = externalId
    }
}

public struct HistoricalFollowUp: Codable, Hashable, Sendable, Identifiable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "historical_follow_ups"

    public var id: String
    public var documentId: String?
    public var number: String
    public var kindName: String
    public var sentDate: Date?
    public var dueDate: Date?
    public var frozenPdfRelPath: String?
    public var externalId: String?

    public init(
        id: String = UUID().uuidString,
        documentId: String? = nil,
        number: String = "",
        kindName: String = "Rappel",
        sentDate: Date? = nil,
        dueDate: Date? = nil,
        frozenPdfRelPath: String? = nil,
        externalId: String? = nil
    ) {
        self.id = id
        self.documentId = documentId
        self.number = number
        self.kindName = kindName
        self.sentDate = sentDate
        self.dueDate = dueDate
        self.frozenPdfRelPath = frozenPdfRelPath
        self.externalId = externalId
    }
}

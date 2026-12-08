import Foundation
import GRDB

// MARK: - Recurring Invoice Template

public struct RecurringItemDraft: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var parentItemId: String?
    public var kind: LineItemKind
    public var title: String
    public var notes: String
    public var quantity: String
    public var unit: String
    public var unitPrice: String
    public var percentage: String
    public var percentageMode: DynamicPercentageMode
    public var percentageScope: DynamicPercentageScope

    public init(
        id: String = UUID().uuidString,
        parentItemId: String? = nil,
        kind: LineItemKind = .cost,
        title: String = "",
        notes: String = "",
        quantity: Decimal = 1,
        unit: String = "",
        unitPrice: Decimal = 0,
        percentage: Decimal = 0,
        percentageMode: DynamicPercentageMode = .subtract,
        percentageScope: DynamicPercentageScope = .precedingSection
    ) {
        self.id = id
        self.parentItemId = parentItemId
        self.kind = kind
        self.title = title
        self.notes = notes
        self.quantity = quantity.exactString
        self.unit = unit
        self.unitPrice = unitPrice.exactString
        self.percentage = percentage.exactString
        self.percentageMode = percentageMode
        self.percentageScope = percentageScope
    }

    private enum CodingKeys: String, CodingKey {
        case id, parentItemId, kind, title, notes, quantity, unit, unitPrice
        case percentage, percentageMode, percentageScope
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.parentItemId = try c.decodeIfPresent(String.self, forKey: .parentItemId)
        self.kind = try c.decodeIfPresent(LineItemKind.self, forKey: .kind) ?? .cost
        self.title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        self.notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        self.quantity = try c.decodeIfPresent(String.self, forKey: .quantity) ?? "1"
        self.unit = try c.decodeIfPresent(String.self, forKey: .unit) ?? ""
        self.unitPrice = try c.decodeIfPresent(String.self, forKey: .unitPrice) ?? "0"
        self.percentage = try c.decodeIfPresent(String.self, forKey: .percentage) ?? "0"
        self.percentageMode = try c.decodeIfPresent(DynamicPercentageMode.self, forKey: .percentageMode) ?? .subtract
        self.percentageScope = try c.decodeIfPresent(DynamicPercentageScope.self, forKey: .percentageScope) ?? .precedingSection
    }

    public var quantityDecimal: Decimal { Decimal.parse(quantity) }
    public var unitPriceDecimal: Decimal { Decimal.parse(unitPrice) }
    public var percentageDecimal: Decimal { Decimal.parse(percentage) }

    public static func toDocumentItems(
        _ drafts: [RecurringItemDraft],
        documentId: String,
        yearReplacement: String? = nil,
        freshIds: Bool = false
    ) -> [DocumentItem] {
        var idMap: [String: String] = [:]
        if freshIds {
            for d in drafts { idMap[d.id] = UUID().uuidString }
        }

        var topSort = 0
        var childSorts: [String: Int] = [:]

        return drafts.map { draft in
            let itemId = freshIds ? (idMap[draft.id] ?? UUID().uuidString) : draft.id
            let parentId = draft.parentItemId.map { pid in
                freshIds ? (idMap[pid] ?? pid) : pid
            }
            let sortOrder: Int
            if let pid = parentId {
                let cur = childSorts[pid] ?? 0
                childSorts[pid] = cur + 1
                sortOrder = cur
            } else {
                sortOrder = topSort
                topSort += 1
            }

            let rawTitle = yearReplacement.map { draft.title.replacingOccurrences(of: "{YYYY}", with: $0) } ?? draft.title
            let normalizedNotes = InlineMarkup.normalize(draft.notes)
            let rawNotes = yearReplacement.map { normalizedNotes.replacingOccurrences(of: "{YYYY}", with: $0) } ?? normalizedNotes
            let dur: Int? = (draft.kind == .cost && draft.unit == "h")
                ? Int((draft.quantityDecimal.doubleValue * 3600.0).rounded())
                : nil

            return DocumentItem(
                id: itemId,
                documentId: documentId,
                parentItemId: parentId,
                sortOrder: sortOrder,
                kind: draft.kind,
                title: rawTitle,
                notes: rawNotes,
                quantity: draft.quantityDecimal,
                unit: draft.unit,
                durationSeconds: dur,
                unitPrice: draft.unitPriceDecimal,
                percentage: draft.percentageDecimal,
                percentageMode: draft.percentageMode,
                percentageScope: draft.percentageScope
            )
        }
    }

    public static func fromDocumentItems(
        _ items: [DocumentItem],
        templatizeYear yearStr: String? = nil
    ) -> [RecurringItemDraft] {
        let parents = items.filter { $0.parentItemId == nil }.sorted { $0.sortOrder < $1.sortOrder }
        var ordered: [DocumentItem] = []
        for p in parents {
            ordered.append(p)
            ordered.append(contentsOf: items.filter { $0.parentItemId == p.id }.sorted { $0.sortOrder < $1.sortOrder })
        }

        func transform(_ s: String) -> String {
            guard let yearStr, !s.isEmpty else { return s }
            return s.replacingOccurrences(of: yearStr, with: "{YYYY}")
        }

        return ordered.map { item in
            RecurringItemDraft(
                id: item.id,
                parentItemId: item.parentItemId,
                kind: item.kind,
                title: transform(item.title),
                notes: InlineMarkup.normalize(transform(item.notes)),
                quantity: item.quantityDecimal,
                unit: item.unit,
                unitPrice: item.unitPriceDecimal,
                percentage: item.percentageDecimal,
                percentageMode: item.percentageMode,
                percentageScope: item.percentageScope
            )
        }
    }
}

public struct RecurringTemplate: Codable, Hashable, Sendable, Identifiable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "recurring_templates"

    public var id: String
    public var name: String
    public var invoiceTitle: String
    public var clientId: String
    public var projectId: String?
    public var layoutId: String?
    public var paymentMethodId: String?
    public var currencyCode: String
    public var language: DocumentLanguage
    public var interval: RecurringInterval
    public var nextDueDate: Date
    public var lastGeneratedAt: Date?
    public var paymentDays: Int
    public var isActive: Bool
    public var itemsJson: String
    public var notes: String
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: String = UUID().uuidString,
        name: String,
        invoiceTitle: String = "",
        clientId: String,
        projectId: String? = nil,
        layoutId: String? = nil,
        paymentMethodId: String? = nil,
        currencyCode: String = "CHF",
        language: DocumentLanguage = .fr,
        interval: RecurringInterval = .yearly,
        nextDueDate: Date = Date(),
        lastGeneratedAt: Date? = nil,
        paymentDays: Int = 30,
        isActive: Bool = true,
        items: [RecurringItemDraft] = [],
        notes: String = "",
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.invoiceTitle = invoiceTitle
        self.clientId = clientId
        self.projectId = projectId
        self.layoutId = layoutId
        self.paymentMethodId = paymentMethodId
        self.currencyCode = currencyCode
        self.language = language
        self.interval = interval
        self.nextDueDate = nextDueDate
        self.lastGeneratedAt = lastGeneratedAt
        self.paymentDays = paymentDays
        self.isActive = isActive
        self.itemsJson = (try? String(data: JSONEncoder().encode(items), encoding: .utf8)) ?? "[]"
        self.notes = notes
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var items: [RecurringItemDraft] {
        get {
            guard let data = itemsJson.data(using: .utf8),
                  let decoded = try? JSONDecoder().decode([RecurringItemDraft].self, from: data)
            else { return [] }
            return decoded
        }
        set {
            if let data = try? JSONEncoder().encode(newValue),
               let str = String(data: data, encoding: .utf8) {
                itemsJson = str
            }
        }
    }

    public var estimatedTotal: Decimal {
        let docItems = RecurringItemDraft.toDocumentItems(items, documentId: id)
        return PricingEngine.calculate(
            items: docItems,
            roundToFiveCentimes: PricingEngine.shouldRoundToFiveCentimes(currencyCode: currencyCode)
        ).grandTotal
    }
}

// MARK: - Manual Time Entry

public struct TimeEntry: Codable, Hashable, Sendable, Identifiable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "time_entries"

    public var id: String
    public var clientId: String
    public var projectId: String?
    public var workDate: Date
    public var durationSeconds: Int
    public var hourlyRate: String
    public var description: String
    public var billedDocumentId: String?
    public var billedDocumentItemId: String?
    public var createdAt: Date
    public var updatedAt: Date
    /// Optional start time as minutes after midnight (0...1439). `nil` = not scheduled on the weekly planner.
    public var startMinutes: Int?

    public init(
        id: String = UUID().uuidString,
        clientId: String,
        projectId: String? = nil,
        workDate: Date = Date(),
        durationSeconds: Int,
        hourlyRate: Decimal = 120,
        description: String,
        billedDocumentId: String? = nil,
        billedDocumentItemId: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        startMinutes: Int? = nil
    ) {
        self.startMinutes = startMinutes
        self.id = id
        self.clientId = clientId
        self.projectId = projectId
        self.workDate = workDate
        self.durationSeconds = durationSeconds
        self.hourlyRate = hourlyRate.exactString
        self.description = description
        self.billedDocumentId = billedDocumentId
        self.billedDocumentItemId = billedDocumentItemId
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var hourlyRateDecimal: Decimal { Decimal.parse(hourlyRate) }
    public var hoursDecimal: Decimal { Decimal(durationSeconds) / Decimal(3600) }
    public var estimatedAmount: Decimal { (hoursDecimal * hourlyRateDecimal).rounded(scale: 2) }
    public var isBilled: Bool { billedDocumentId != nil || billedDocumentItemId != nil }
}

// MARK: - Expense Category & Expense

public struct ExpenseCategory: Codable, Hashable, Sendable, Identifiable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "expense_categories"

    public var id: String
    public var name: String
    public var sortOrder: Int
    public var colorHex: String
    public var archived: Bool

    public init(
        id: String = UUID().uuidString,
        name: String,
        sortOrder: Int = 0,
        colorHex: String = "#5E6AD2",
        archived: Bool = false
    ) {
        self.id = id
        self.name = name
        self.sortOrder = sortOrder
        self.colorHex = colorHex
        self.archived = archived
    }

    public static func defaultCategories() -> [ExpenseCategory] {
        [
            ExpenseCategory(id: "cat-hardware", name: "Hardware & Equipment", sortOrder: 1, colorHex: "#3B82F6"),
            ExpenseCategory(id: "cat-software", name: "Software & Hosting", sortOrder: 2, colorHex: "#8B5CF6"),
            ExpenseCategory(id: "cat-telecom", name: "Telecom & Internet", sortOrder: 3, colorHex: "#06B6D4"),
            ExpenseCategory(id: "cat-transport", name: "Transport & Travel (CFF)", sortOrder: 4, colorHex: "#F59E0B"),
            ExpenseCategory(id: "cat-insurance", name: "Insurance & AVS", sortOrder: 5, colorHex: "#10B981"),
            ExpenseCategory(id: "cat-bank", name: "Bank & Admin Fees", sortOrder: 6, colorHex: "#64748B"),
            ExpenseCategory(id: "cat-office", name: "Office & Supplies", sortOrder: 7, colorHex: "#EC4899"),
            ExpenseCategory(id: "cat-representation", name: "Meals & Representation", sortOrder: 8, colorHex: "#EF4444"),
            ExpenseCategory(id: "cat-training", name: "Training & Books", sortOrder: 9, colorHex: "#14B8A6"),
            ExpenseCategory(id: "cat-other", name: "Other", sortOrder: 10, colorHex: "#94A3B8")
        ]
    }
}

public enum ExpenseStatus: String, Codable, Hashable, Sendable, CaseIterable {
    case complete
    case needsReview = "needs_review"

    public var displayName: String {
        switch self {
        case .complete: return "Reviewed"
        case .needsReview: return "Pending"
        }
    }
}

public struct Expense: Codable, Hashable, Sendable, Identifiable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "expenses"

    public var id: String
    public var expenseDate: Date
    public var label: String
    public var categoryId: String
    public var amountCHF: String
    public var notes: String
    public var status: ExpenseStatus
    public var originalAmount: String?
    public var originalCurrency: String?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: String = UUID().uuidString,
        expenseDate: Date = Date(),
        label: String,
        categoryId: String,
        amountCHF: Decimal,
        notes: String = "",
        status: ExpenseStatus = .complete,
        originalAmount: Decimal? = nil,
        originalCurrency: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.expenseDate = expenseDate
        self.label = label
        self.categoryId = categoryId
        self.amountCHF = amountCHF.exactString
        self.notes = notes
        self.status = status
        self.originalAmount = originalAmount?.exactString
        self.originalCurrency = originalCurrency?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true ? nil : originalCurrency
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var amountDecimal: Decimal { Decimal.parse(amountCHF) }
    public var originalAmountDecimal: Decimal? {
        guard let originalAmount, !originalAmount.isEmpty else { return nil }
        return Decimal.parse(originalAmount)
    }
    public var needsReview: Bool { status == .needsReview }
    public var countsInAccounting: Bool { status == .complete && amountDecimal > 0 }
}

public struct ExpenseAttachment: Codable, Hashable, Sendable, Identifiable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "expense_attachments"

    public var id: String
    public var expenseId: String
    public var relativePath: String
    public var originalFilename: String
    public var mimeType: String
    public var fileSizeBytes: Int
    public var createdAt: Date

    public init(
        id: String = UUID().uuidString,
        expenseId: String,
        relativePath: String,
        originalFilename: String,
        mimeType: String = "application/pdf",
        fileSizeBytes: Int = 0,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.expenseId = expenseId
        self.relativePath = relativePath
        self.originalFilename = originalFilename
        self.mimeType = mimeType
        self.fileSizeBytes = fileSizeBytes
        self.createdAt = createdAt
    }

    public var isPDF: Bool {
        mimeType.lowercased().contains("pdf") || relativePath.lowercased().hasSuffix(".pdf")
    }
}

public struct AppliedInboxEvent: Codable, Hashable, Sendable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "applied_inbox_events"

    public var eventId: String
    public var kind: String
    public var deviceName: String
    public var appliedAt: Date

    public init(eventId: String, kind: String, deviceName: String, appliedAt: Date = Date()) {
        self.eventId = eventId
        self.kind = kind
        self.deviceName = deviceName
        self.appliedAt = appliedAt
    }
}

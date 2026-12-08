import Foundation
import GRDB

// MARK: - Dashboard Analytics Models

public struct MonthlyRevenuePoint: Sendable, Hashable, Identifiable {
    public var id: Int { month }
    public let month: Int // 1...12
    public let monthLabel: String
    public let currentYearCHF: Decimal
    public let previousYearCHF: Decimal
    public let expensesCHF: Decimal
}

public struct TopClientSummary: Sendable, Hashable, Identifiable {
    public var id: String { clientId }
    public let clientId: String
    public let clientName: String
    public let totalCHF: Decimal
    public let invoiceCount: Int
    public let sharePercent: Double
}

public struct UnbilledProjectSummary: Sendable, Hashable, Identifiable {
    public var id: String { projectId ?? "client-\(clientId)" }
    public let clientId: String
    public let clientName: String
    public let projectId: String?
    public let projectName: String
    public let totalSeconds: Int
    public let estimatedCHF: Decimal
    public let entryCount: Int
}

public struct DashboardSnapshot: Sendable {
    public let year: Int
    // Actionable invoices
    public let pendingInvoices: [Document]
    public let overdueInvoices: [Document]
    public let pendingTotalCHF: Decimal
    public let overdueTotalCHF: Decimal
    // Estimate pipeline
    public let draftEstimates: [Document]
    public let sentEstimates: [Document]
    public let validatedEstimates: [Document]
    public let draftEstimatesCHF: Decimal
    public let sentEstimatesCHF: Decimal
    public let validatedEstimatesCHF: Decimal
    // Annual financial summary (cash-basis)
    public let ytdIncomeCHF: Decimal
    public let ytdExpensesCHF: Decimal
    public let ytdNetProfitCHF: Decimal
    public let previousYearIncomeCHF: Decimal
    public let monthlySeries: [MonthlyRevenuePoint]
    // Unbilled time
    public let unbilledTotalSeconds: Int
    public let unbilledEstimatedCHF: Decimal
    public let unbilledByProject: [UnbilledProjectSummary]
    // Upcoming recurring renewals (within next 60 days or overdue)
    public let upcomingRecurring: [RecurringTemplate]
    // Top clients for selected year
    public let topClients: [TopClientSummary]
    // Vouchers summary
    public let activeVouchersCount: Int
    public let activeVouchersCHF: Decimal
    public let pendingVouchersCount: Int
    public let redeemedVouchersCount: Int
    // Available fiscal years in DB
    public let availableYears: [Int]
}

// MARK: - Store

public final class ChiffresStore: Sendable {
    public let database: ChiffresDatabase
    public let package: ChiffresPackage?

    public init(database: ChiffresDatabase, package: ChiffresPackage? = nil) {
        self.database = database
        self.package = package
    }

    public convenience init(package: ChiffresPackage) {
        self.init(database: package.database, package: package)
    }

    // MARK: - Foreign Key Sanitization Helpers

    static func resolveValidLayoutId(
        _ db: Database,
        candidates: [String?],
        kind: DocumentKind
    ) throws -> String? {
        for case let candidate? in candidates where !candidate.isEmpty {
            if try LayoutTemplate.exists(db, key: candidate) {
                return candidate
            }
        }
        return try LayoutTemplate
            .filter(Column("archived") == false && Column("documentKind") == kind.rawValue)
            .order(Column("isDefault").desc, Column("name").asc)
            .fetchOne(db)?.id
    }

    static func resolveValidPaymentMethodId(
        _ db: Database,
        candidates: [String?]
    ) throws -> String? {
        for case let candidate? in candidates where !candidate.isEmpty {
            if try PaymentMethod.exists(db, key: candidate) {
                return candidate
            }
        }
        return try PaymentMethod
            .order(Column("isDefault").desc, Column("name").asc)
            .fetchOne(db)?.id
    }

    static func resolveValidVoucherLayoutId(
        _ db: Database,
        candidates: [String?]
    ) throws -> String? {
        for case let candidate? in candidates where !candidate.isEmpty {
            if try VoucherLayout.exists(db, key: candidate) {
                return candidate
            }
        }
        return try VoucherLayout
            .filter(Column("archived") == false)
            .order(Column("isDefault").desc, Column("name").asc)
            .fetchOne(db)?.id
    }

    static func sanitizeDocumentForeignKeys(_ db: Database, doc: inout Document) throws {
        if let cid = doc.clientId, !(try Client.exists(db, key: cid)) {
            doc.clientId = nil
        }
        if let pid = doc.projectId, !(try Project.exists(db, key: pid)) {
            doc.projectId = nil
        }
        if let lid = doc.layoutId, !(try LayoutTemplate.exists(db, key: lid)) {
            doc.layoutId = try resolveValidLayoutId(db, candidates: [], kind: doc.kind)
        }
        if let pmid = doc.paymentMethodId, !(try PaymentMethod.exists(db, key: pmid)) {
            doc.paymentMethodId = try resolveValidPaymentMethodId(db, candidates: [])
        }
        if let seid = doc.sourceEstimateId, !(try Document.exists(db, key: seid)) {
            doc.sourceEstimateId = nil
        }
        if let rtid = doc.recurringTemplateId, !(try RecurringTemplate.exists(db, key: rtid)) {
            doc.recurringTemplateId = nil
        }
    }

    // MARK: - Profile & Settings

    public func fetchProfile() throws -> BusinessProfile {
        try database.dbQueue.read { db in
            try BusinessProfile.fetchOne(db) ?? BusinessProfile()
        }
    }

    public func saveProfile(_ profile: BusinessProfile) throws {
        try database.dbQueue.write { db in
            try profile.save(db)
        }
    }

    public func fetchCurrencies() throws -> [CurrencyRecord] {
        try database.dbQueue.read { db in
            try CurrencyRecord.order(Column("isDefault").desc, Column("code").asc).fetchAll(db)
        }
    }

    public func saveCurrency(_ currency: CurrencyRecord) throws {
        try database.dbQueue.write { db in
            try currency.save(db)
        }
    }

    public func fetchPaymentMethods() throws -> [PaymentMethod] {
        try database.dbQueue.read { db in
            try PaymentMethod.order(Column("isDefault").desc, Column("name").asc).fetchAll(db)
        }
    }

    public func savePaymentMethod(_ method: PaymentMethod) throws {
        try database.dbQueue.write { db in
            try method.save(db)
        }
    }

    public func deletePaymentMethod(id: String) throws {
        try database.dbQueue.write { db in
            try db.execute(
                sql: "UPDATE clients SET defaultPaymentMethodId = NULL WHERE defaultPaymentMethodId = ?",
                arguments: [id]
            )
            _ = try PaymentMethod.deleteOne(db, key: id)
        }
    }

    // MARK: - Layouts

    public func fetchLayouts(includeArchived: Bool = false) throws -> [LayoutTemplate] {
        try database.dbQueue.read { db in
            var req = LayoutTemplate.order(Column("documentKind").asc, Column("isDefault").desc, Column("name").asc)
            if !includeArchived {
                req = req.filter(Column("archived") == false)
            }
            return try req.fetchAll(db)
        }
    }

    public func fetchLayout(id: String?) throws -> LayoutTemplate? {
        guard let id else { return nil }
        return try database.dbQueue.read { db in
            try LayoutTemplate.fetchOne(db, key: id)
        }
    }

    public func saveLayout(_ layout: LayoutTemplate) throws {
        var copy = layout
        copy.updatedAt = Date()
        try database.dbQueue.write { db in
            try copy.save(db)
        }
    }

    public func deleteLayout(id: String) throws {
        try database.dbQueue.write { db in
            _ = try LayoutTemplate.deleteOne(db, key: id)
            let fallbackEst = try Self.resolveValidLayoutId(db, candidates: [], kind: .estimate)
            let fallbackInv = try Self.resolveValidLayoutId(db, candidates: [], kind: .invoice)
            try db.execute(
                sql: "UPDATE business_profile SET defaultEstimateLayoutId = ? WHERE defaultEstimateLayoutId = ?",
                arguments: [fallbackEst, id]
            )
            try db.execute(
                sql: "UPDATE business_profile SET defaultInvoiceLayoutId = ? WHERE defaultInvoiceLayoutId = ?",
                arguments: [fallbackInv, id]
            )
            try db.execute(
                sql: "UPDATE clients SET defaultEstimateLayoutId = NULL WHERE defaultEstimateLayoutId = ?",
                arguments: [id]
            )
            try db.execute(
                sql: "UPDATE clients SET defaultInvoiceLayoutId = NULL WHERE defaultInvoiceLayoutId = ?",
                arguments: [id]
            )
        }
    }

    public func duplicateLayout(_ layout: LayoutTemplate, newName: String) throws -> LayoutTemplate {
        var copy = layout
        copy.id = UUID().uuidString
        copy.name = newName
        copy.isDefault = false
        copy.externalId = nil
        copy.createdAt = Date()
        copy.updatedAt = Date()
        try saveLayout(copy)
        return copy
    }

    // MARK: - Clients & Projects

    public func fetchClients(includeArchived: Bool = true) throws -> [Client] {
        try database.dbQueue.read { db in
            var req = Client.order(Column("archived").asc, Column("organization").collating(.localizedCaseInsensitiveCompare).asc, Column("lastName").asc)
            if !includeArchived {
                req = req.filter(Column("archived") == false)
            }
            return try req.fetchAll(db)
        }
    }

    public func fetchClient(id: String?) throws -> Client? {
        guard let id else { return nil }
        return try database.dbQueue.read { db in
            try Client.fetchOne(db, key: id)
        }
    }

    public func saveClient(_ client: Client, markLocallyModified: Bool = true) throws {
        var copy = client
        copy.updatedAt = Date()
        if markLocallyModified && copy.externalSource != nil {
            copy.locallyModified = true
        }
        try database.dbQueue.write { db in
            try copy.save(db)
        }
    }

    public func deleteClient(id: String) throws {
        try database.dbQueue.write { db in
            _ = try Client.deleteOne(db, key: id)
        }
    }

    public func fetchProject(id: String?) throws -> Project? {
        guard let id else { return nil }
        return try database.dbQueue.read { db in
            try Project.fetchOne(db, key: id)
        }
    }

    public func fetchProjects(clientId: String? = nil, includeArchived: Bool = true) throws -> [Project] {
        try database.dbQueue.read { db in
            var req = Project.order(Column("archived").asc, Column("name").collating(.localizedCaseInsensitiveCompare).asc)
            if let clientId {
                req = req.filter(Column("clientId") == clientId)
            }
            if !includeArchived {
                req = req.filter(Column("archived") == false)
            }
            return try req.fetchAll(db)
        }
    }

    public func saveProject(_ project: Project, markLocallyModified: Bool = true) throws {
        var copy = project
        copy.updatedAt = Date()
        if markLocallyModified && copy.externalSource != nil {
            copy.locallyModified = true
        }
        try database.dbQueue.write { db in
            try copy.save(db)
        }
    }

    public func deleteProject(id: String) throws {
        try database.dbQueue.write { db in
            _ = try Project.deleteOne(db, key: id)
        }
    }

    // MARK: - Catalog

    public func fetchCatalogItems(includeArchived: Bool = false) throws -> [CatalogItem] {
        try database.dbQueue.read { db in
            var req = CatalogItem.order(Column("title").collating(.localizedCaseInsensitiveCompare).asc)
            if !includeArchived {
                req = req.filter(Column("archived") == false)
            }
            return try req.fetchAll(db)
        }
    }

    public func saveCatalogItem(_ item: CatalogItem, markLocallyModified: Bool = true) throws {
        var copy = item
        if markLocallyModified && copy.externalSource != nil {
            copy.locallyModified = true
        }
        try database.dbQueue.write { db in
            try copy.save(db)
        }
    }

    public func deleteCatalogItem(id: String) throws {
        try database.dbQueue.write { db in
            _ = try CatalogItem.deleteOne(db, key: id)
        }
    }

    // MARK: - Documents (Estimates & Invoices)

    public func fetchDocuments(kind: DocumentKind? = nil, includeArchived: Bool = false) throws -> [Document] {
        try database.dbQueue.read { db in
            var req = Document.order(Column("issueDate").desc, Column("number").desc)
            if let kind {
                req = req.filter(Column("kind") == kind.rawValue)
            }
            if !includeArchived {
                req = req.filter(Column("archived") == false)
            }
            return try req.fetchAll(db)
        }
    }

    public func fetchDocument(id: String) throws -> Document? {
        try database.dbQueue.read { db in
            try Document.fetchOne(db, key: id)
        }
    }

    public func fetchItems(documentId: String) throws -> [DocumentItem] {
        try database.dbQueue.read { db in
            try DocumentItem
                .filter(Column("documentId") == documentId)
                .order(Column("sortOrder").asc, Column("id").asc)
                .fetchAll(db)
        }
    }

    public func fetchPayments(documentId: String) throws -> [Payment] {
        try database.dbQueue.read { db in
            try Payment
                .filter(Column("documentId") == documentId)
                .order(Column("paymentDate").desc)
                .fetchAll(db)
        }
    }

    public func fetchAllPayments(year: Int? = nil) throws -> [Payment] {
        try database.dbQueue.read { db in
            let all = try Payment.order(Column("paymentDate").asc).fetchAll(db)
            guard let year else { return all }
            let cal = Calendar.current
            return all.filter { cal.component(.year, from: $0.paymentDate) == year }
        }
    }

    public func fetchAuditLogs(documentId: String) throws -> [DocumentAuditLog] {
        try database.dbQueue.read { db in
            try DocumentAuditLog
                .filter(Column("documentId") == documentId)
                .order(Column("timestamp").desc)
                .fetchAll(db)
        }
    }

    public func fetchHistoricalFollowUps(documentId: String) throws -> [HistoricalFollowUp] {
        try database.dbQueue.read { db in
            try HistoricalFollowUp
                .filter(Column("documentId") == documentId)
                .order(Column("sentDate").desc)
                .fetchAll(db)
        }
    }

    public func fetchDerivedInvoices(estimateId: String) throws -> [Document] {
        try database.dbQueue.read { db in
            try Document
                .filter(Column("sourceEstimateId") == estimateId)
                .order(Column("issueDate").desc)
                .fetchAll(db)
        }
    }

    /// Creates a new draft Estimate or Invoice using business profile defaults and client overrides.
    public func createDraftDocument(
        kind: DocumentKind,
        clientId: String? = nil,
        projectId: String? = nil,
        title: String = ""
    ) throws -> Document {
        try database.dbQueue.write { db in
            var profile = try BusinessProfile.fetchOne(db) ?? BusinessProfile()
            let client = try clientId.flatMap { try Client.fetchOne(db, key: $0) }
            let currencies = try CurrencyRecord.fetchAll(db)
            let defaultPaymentMethod = try PaymentMethod.filter(Column("isDefault") == true).fetchOne(db)

            let numberInt: Int
            if kind == .estimate {
                numberInt = profile.nextEstimateNumber
                profile.nextEstimateNumber += 1
            } else {
                numberInt = profile.nextInvoiceNumber
                profile.nextInvoiceNumber += 1
            }
            try profile.save(db)

            let currencyCode = client?.defaultCurrencyCode ?? profile.defaultCurrencyCode
            let exchangeRate = currencies.first(where: { $0.code == currencyCode })?.rateDecimal ?? 1
            let paymentDays = client?.defaultPaymentDays ?? profile.defaultPaymentDays
            let layoutCandidates: [String?] = kind == .estimate
                ? [client?.defaultEstimateLayoutId, profile.defaultEstimateLayoutId, DefaultLayouts.devisId]
                : [client?.defaultInvoiceLayoutId, profile.defaultInvoiceLayoutId, DefaultLayouts.factureId]
            let layoutId = try Self.resolveValidLayoutId(db, candidates: layoutCandidates, kind: kind)
            let paymentMethodId = try Self.resolveValidPaymentMethodId(
                db,
                candidates: [client?.defaultPaymentMethodId, defaultPaymentMethod?.id]
            )
            let validProjectId: String? = try projectId.flatMap { pid in
                try Project.exists(db, key: pid) ? pid : nil
            }

            let now = Date()
            let dueDate = Calendar.current.date(byAdding: .day, value: kind == .estimate ? 90 : paymentDays, to: now)

            var doc = Document(
                kind: kind,
                number: SwissFormat.documentNumber(numberInt, padding: profile.numberPadding),
                title: title,
                status: .draft,
                isLocked: false,
                clientId: client?.id,
                projectId: validProjectId,
                layoutId: layoutId,
                paymentMethodId: paymentMethodId,
                issueDate: now,
                dueDate: dueDate,
                paymentDays: paymentDays,
                currencyCode: currencyCode,
                exchangeRateToCHF: exchangeRate,
                vatEnabled: profile.vatEnabledByDefault,
                vatRate: profile.defaultVatRateDecimal,
                language: client?.defaultLanguage ?? .fr
            )
            try Self.sanitizeDocumentForeignKeys(db, doc: &doc)
            try doc.insert(db)
            return doc
        }
    }

    /// Saves a document along with its full line-item array and updates cached totals atomically.
    public func saveDocument(
        _ document: Document,
        items: [DocumentItem],
        markLocallyModified: Bool = true
    ) throws -> Document {
        try database.dbQueue.write { db in
            var doc = document
            doc.updatedAt = Date()
            if markLocallyModified && doc.externalSource != nil {
                doc.locallyModified = true
            }

            let payments = try Payment.filter(Column("documentId") == doc.id).fetchAll(db)
            let calc = PricingEngine.calculate(
                items: items,
                documentDiscountPercent: doc.documentDiscountPercentDecimal,
                vatEnabled: doc.vatEnabled,
                vatRate: doc.vatRateDecimal,
                roundToFiveCentimes: PricingEngine.shouldRoundToFiveCentimes(currencyCode: doc.currencyCode)
            )
            let paidSum = payments.reduce(Decimal.zero) { $0 + $1.amountDecimal }.rounded(scale: 2)
            let balance = max(Decimal.zero, (calc.grandTotal - paidSum).rounded(scale: 2))

            doc.cachedSubtotal = calc.subtotalBeforeDocDiscount.exactString
            doc.cachedDiscount = calc.documentDiscountAmount.exactString
            doc.cachedTax = calc.vatAmount.exactString
            doc.cachedTotal = calc.grandTotal.exactString
            doc.cachedPaid = paidSum.exactString
            doc.cachedBalance = balance.exactString

            try Self.sanitizeDocumentForeignKeys(db, doc: &doc)
            try doc.save(db)

            // Replace items for this document, respecting FK parent order (top-level first, then children)
            // Keep existing time_entries.billedDocumentItemId if item ID still exists
            let existingItemIds = Set(items.map(\.id))
            let previousItems = try DocumentItem.filter(Column("documentId") == doc.id).fetchAll(db)
            for prev in previousItems where !existingItemIds.contains(prev.id) {
                try db.execute(
                    sql: "UPDATE time_entries SET billedDocumentId = NULL, billedDocumentItemId = NULL WHERE billedDocumentItemId = ?",
                    arguments: [prev.id]
                )
            }

            // Delete removed items (children first)
            for prev in previousItems where prev.parentItemId != nil && !existingItemIds.contains(prev.id) {
                _ = try DocumentItem.deleteOne(db, key: prev.id)
            }
            for prev in previousItems where prev.parentItemId == nil && !existingItemIds.contains(prev.id) {
                _ = try DocumentItem.deleteOne(db, key: prev.id)
            }

            // Upsert top-level items first, then nested child items
            for item in items where item.parentItemId == nil {
                try item.save(db)
            }
            for item in items where item.parentItemId != nil {
                try item.save(db)
            }

            return doc
        }
    }

    public func deleteDocument(id: String) throws {
        try database.dbQueue.write { db in
            try db.execute(
                sql: "UPDATE time_entries SET billedDocumentId = NULL, billedDocumentItemId = NULL WHERE billedDocumentId = ?",
                arguments: [id]
            )
            _ = try Document.deleteOne(db, key: id)
        }
    }

    /// Deep-copies an existing Estimate or Invoice (including nested Group children) into a new Draft with the next sequence number.
    public func duplicateDocument(documentId: String) throws -> Document {
        try database.dbQueue.write { db in
            guard let source = try Document.fetchOne(db, key: documentId) else {
                throw ChiffresError.notFound("Document \(documentId)")
            }
            let sourceItems = try DocumentItem
                .filter(Column("documentId") == documentId)
                .order(Column("sortOrder").asc)
                .fetchAll(db)

            var profile = try BusinessProfile.fetchOne(db) ?? BusinessProfile()
            let nextNum: Int
            if source.kind == .estimate {
                nextNum = profile.nextEstimateNumber
                profile.nextEstimateNumber += 1
            } else {
                nextNum = profile.nextInvoiceNumber
                profile.nextInvoiceNumber += 1
            }
            try profile.save(db)

            let now = Date()
            let dueDate = Calendar.current.date(byAdding: .day, value: source.kind == .estimate ? 90 : source.paymentDays, to: now)

            var copyDoc = Document(
                kind: source.kind,
                number: SwissFormat.documentNumber(nextNum, padding: profile.numberPadding),
                title: source.title,
                notes: source.notes,
                status: .draft,
                isLocked: false,
                clientId: source.clientId,
                projectId: source.projectId,
                layoutId: source.layoutId,
                paymentMethodId: source.paymentMethodId,
                issueDate: now,
                dueDate: dueDate,
                paymentDays: source.paymentDays,
                currencyCode: source.currencyCode,
                exchangeRateToCHF: source.exchangeRateDecimal,
                vatEnabled: source.vatEnabled,
                vatRate: source.vatRateDecimal,
                documentDiscountPercent: source.documentDiscountPercentDecimal,
                language: source.language
            )

            var idMap: [String: String] = [:]
            for item in sourceItems { idMap[item.id] = UUID().uuidString }
            let copiedItems: [DocumentItem] = sourceItems.map { orig in
                var item = orig
                item.id = idMap[orig.id]!
                item.documentId = copyDoc.id
                item.parentItemId = orig.parentItemId.flatMap { idMap[$0] }
                item.createdAt = now
                item.externalSource = nil
                item.externalId = nil
                item.externalHash = nil
                return item
            }

            let calc = PricingEngine.calculate(
                items: copiedItems,
                documentDiscountPercent: copyDoc.documentDiscountPercentDecimal,
                vatEnabled: copyDoc.vatEnabled,
                vatRate: copyDoc.vatRateDecimal,
                roundToFiveCentimes: PricingEngine.shouldRoundToFiveCentimes(currencyCode: copyDoc.currencyCode)
            )
            copyDoc.cachedSubtotal = calc.subtotalBeforeDocDiscount.exactString
            copyDoc.cachedDiscount = calc.documentDiscountAmount.exactString
            copyDoc.cachedTax = calc.vatAmount.exactString
            copyDoc.cachedTotal = calc.grandTotal.exactString
            copyDoc.cachedPaid = "0"
            copyDoc.cachedBalance = calc.grandTotal.exactString

            try Self.sanitizeDocumentForeignKeys(db, doc: &copyDoc)
            try copyDoc.insert(db)
            for item in copiedItems where item.parentItemId == nil { try item.insert(db) }
            for item in copiedItems where item.parentItemId != nil { try item.insert(db) }

            try DocumentAuditLog(
                documentId: copyDoc.id,
                documentNumber: copyDoc.number,
                action: "Duplicated",
                details: "Copied from \(source.kind.displayName) \(source.number)"
            ).insert(db)

            return copyDoc
        }
    }

    // MARK: - Document Lifecycle (Lock / Unlock / Status / Convert / Payments)

    /// Marks a document as Sent, locks it, optionally saves a frozen PDF snapshot, and logs the action.
    public func markDocumentSent(
        documentId: String,
        sentDate: Date = Date(),
        pdfData: Data? = nil
    ) throws -> Document {
        var relPath: String? = nil
        if let pdfData, let package {
            let safeName = "\(documentId).pdf"
            relPath = try package.writeAsset(data: pdfData, relativePath: "pdfs/sent/\(safeName)")
        }

        return try database.dbQueue.write { db in
            guard var doc = try Document.fetchOne(db, key: documentId) else {
                throw ChiffresError.notFound("Document \(documentId)")
            }
            doc.status = .sent
            doc.isLocked = true
            doc.sentDate = sentDate
            if doc.kind == .invoice {
                doc.dueDate = Calendar.current.date(byAdding: .day, value: doc.paymentDays, to: sentDate)
            }
            if let relPath {
                doc.frozenPdfRelPath = relPath
            }
            doc.updatedAt = Date()
            if doc.externalSource != nil { doc.locallyModified = true }
            try doc.save(db)

            try DocumentAuditLog(
                documentId: doc.id,
                documentNumber: doc.number,
                action: "Sent & Locked",
                details: relPath != nil ? "Frozen PDF snapshot saved." : ""
            ).insert(db)

            return doc
        }
    }

    /// Explicitly unlocks a locked document and records an audit log entry.
    public func unlockDocument(documentId: String, reason: String = "") throws -> Document {
        try database.dbQueue.write { db in
            guard var doc = try Document.fetchOne(db, key: documentId) else {
                throw ChiffresError.notFound("Document \(documentId)")
            }
            doc.isLocked = false
            doc.updatedAt = Date()
            if doc.externalSource != nil { doc.locallyModified = true }
            try doc.save(db)

            try DocumentAuditLog(
                documentId: doc.id,
                documentNumber: doc.number,
                action: "Unlocked",
                details: reason
            ).insert(db)

            return doc
        }
    }

    public func updateDocumentStatus(documentId: String, status: DocumentStatus) throws -> Document {
        try database.dbQueue.write { db in
            guard var doc = try Document.fetchOne(db, key: documentId) else {
                throw ChiffresError.notFound("Document \(documentId)")
            }
            doc.status = status
            if status == .sent || status == .validated || status == .paid {
                doc.isLocked = true
            }
            doc.updatedAt = Date()
            if doc.externalSource != nil { doc.locallyModified = true }
            try doc.save(db)

            try DocumentAuditLog(
                documentId: doc.id,
                documentNumber: doc.number,
                action: "Status Changed",
                details: "Marked as \(status.displayName)"
            ).insert(db)

            return doc
        }
    }

    /// Converts an Estimate into a Draft Invoice — either full (100%) or partial/deposit (fraction or custom amount).
    public func convertEstimateToInvoice(
        estimateId: String,
        fraction: Decimal? = nil,
        depositLabel: String? = nil
    ) throws -> Document {
        try database.dbQueue.write { db in
            guard let estimate = try Document.fetchOne(db, key: estimateId), estimate.kind == .estimate else {
                throw ChiffresError.notFound("Estimate \(estimateId)")
            }
            let sourceItems = try DocumentItem
                .filter(Column("documentId") == estimateId)
                .order(Column("sortOrder").asc)
                .fetchAll(db)

            var profile = try BusinessProfile.fetchOne(db) ?? BusinessProfile()
            let client = try estimate.clientId.flatMap { try Client.fetchOne(db, key: $0) }
            let nextNum = profile.nextInvoiceNumber
            profile.nextInvoiceNumber += 1
            try profile.save(db)

            let invoiceLayoutId = try Self.resolveValidLayoutId(
                db,
                candidates: [client?.defaultInvoiceLayoutId, profile.defaultInvoiceLayoutId, DefaultLayouts.factureId],
                kind: .invoice
            )
            let resolvedPaymentMethodId = try Self.resolveValidPaymentMethodId(
                db,
                candidates: [estimate.paymentMethodId, client?.defaultPaymentMethodId]
            )
            let now = Date()
            let paymentDays = client?.defaultPaymentDays ?? profile.defaultPaymentDays

            var invoice = Document(
                kind: .invoice,
                number: SwissFormat.documentNumber(nextNum, padding: profile.numberPadding),
                title: estimate.title,
                notes: estimate.notes,
                status: .draft,
                isLocked: false,
                clientId: estimate.clientId,
                projectId: estimate.projectId,
                layoutId: invoiceLayoutId,
                paymentMethodId: resolvedPaymentMethodId,
                sourceEstimateId: estimate.id,
                billingFraction: fraction,
                issueDate: now,
                dueDate: Calendar.current.date(byAdding: .day, value: paymentDays, to: now),
                paymentDays: paymentDays,
                currencyCode: estimate.currencyCode,
                exchangeRateToCHF: estimate.exchangeRateDecimal,
                vatEnabled: estimate.vatEnabled,
                vatRate: estimate.vatRateDecimal,
                documentDiscountPercent: fraction == nil ? estimate.documentDiscountPercentDecimal : 0,
                language: estimate.language
            )

            var newItems: [DocumentItem] = []

            if let fraction, fraction > 0 && fraction < 1 {
                let pctDisplay = (fraction * 100).rounded(scale: 0)
                let label = depositLabel?.isEmpty == false
                    ? depositLabel!
                    : "Acompte \(pctDisplay)% — Offre \(estimate.number)"
                let amount = (estimate.totalDecimal * fraction).rounded(scale: 2)
                let line = DocumentItem(
                    documentId: invoice.id,
                    sortOrder: 0,
                    kind: .cost,
                    title: label,
                    notes: estimate.title.isEmpty ? "" : "Référence : \(estimate.title) (total offre \(SwissFormat.amount(estimate.totalDecimal, currency: estimate.currencyCode)))",
                    quantity: 1,
                    unit: "",
                    unitPrice: amount
                )
                newItems.append(line)
            } else {
                // Full deep copy of all non-optional items (remapping Group parent IDs)
                var idMap: [String: String] = [:]
                for old in sourceItems where !old.isOptional {
                    idMap[old.id] = UUID().uuidString
                }
                for old in sourceItems where !old.isOptional {
                    guard let newId = idMap[old.id] else { continue }
                    let newParent = old.parentItemId.flatMap { idMap[$0] }
                    var copy = old
                    copy.id = newId
                    copy.documentId = invoice.id
                    copy.parentItemId = newParent
                    copy.externalSource = nil
                    copy.externalId = nil
                    copy.externalHash = nil
                    newItems.append(copy)
                }
            }

            let calc = PricingEngine.calculate(
                items: newItems,
                documentDiscountPercent: invoice.documentDiscountPercentDecimal,
                vatEnabled: invoice.vatEnabled,
                vatRate: invoice.vatRateDecimal,
                roundToFiveCentimes: PricingEngine.shouldRoundToFiveCentimes(currencyCode: invoice.currencyCode)
            )
            invoice.cachedSubtotal = calc.subtotalBeforeDocDiscount.exactString
            invoice.cachedDiscount = calc.documentDiscountAmount.exactString
            invoice.cachedTax = calc.vatAmount.exactString
            invoice.cachedTotal = calc.grandTotal.exactString
            invoice.cachedPaid = "0"
            invoice.cachedBalance = calc.grandTotal.exactString

            try Self.sanitizeDocumentForeignKeys(db, doc: &invoice)
            try invoice.insert(db)
            for item in newItems where item.parentItemId == nil { try item.insert(db) }
            for item in newItems where item.parentItemId != nil { try item.insert(db) }

            // Mark source estimate validated if still sent/draft
            if estimate.status == .sent || estimate.status == .draft {
                var updatedEst = estimate
                updatedEst.status = .validated
                updatedEst.isLocked = true
                updatedEst.updatedAt = Date()
                try updatedEst.save(db)
            }

            try DocumentAuditLog(
                documentId: invoice.id,
                documentNumber: invoice.number,
                action: "Created from Estimate",
                details: "Source estimate \(estimate.number)"
            ).insert(db)

            return invoice
        }
    }

    /// Logs a payment on an invoice and automatically updates cachedPaid, cachedBalance, and Paid / Partially Paid status.
    public func logPayment(
        documentId: String,
        amount: Decimal,
        paymentDate: Date = Date(),
        methodName: String = "BCF",
        reference: String = "",
        notes: String = ""
    ) throws -> (Document, Payment) {
        try database.dbQueue.write { db in
            guard var doc = try Document.fetchOne(db, key: documentId) else {
                throw ChiffresError.notFound("Invoice \(documentId)")
            }

            let payment = Payment(
                documentId: documentId,
                paymentDate: paymentDate,
                amount: amount,
                currencyCode: doc.currencyCode,
                exchangeRateToCHF: doc.exchangeRateDecimal,
                paymentMethodName: methodName,
                reference: reference,
                notes: notes
            )
            try payment.insert(db)

            let allPayments = try Payment.filter(Column("documentId") == documentId).fetchAll(db)
            let paidSum = allPayments.reduce(Decimal.zero) { $0 + $1.amountDecimal }.rounded(scale: 2)
            let balance = max(Decimal.zero, (doc.totalDecimal - paidSum).rounded(scale: 2))

            doc.cachedPaid = paidSum.exactString
            doc.cachedBalance = balance.exactString
            if balance <= Decimal(string: "0.01")! {
                doc.status = .paid
                doc.isLocked = true
            } else if paidSum > 0 {
                doc.status = .partiallyPaid
                doc.isLocked = true
            }
            doc.updatedAt = Date()
            if doc.externalSource != nil { doc.locallyModified = true }
            try doc.save(db)

            try DocumentAuditLog(
                documentId: doc.id,
                documentNumber: doc.number,
                action: "Payment Logged",
                details: "\(SwissFormat.amount(amount, currency: doc.currencyCode)) via \(methodName)"
            ).insert(db)

            return (doc, payment)
        }
    }

    public func deletePayment(id: String) throws -> Document? {
        try database.dbQueue.write { db in
            guard let payment = try Payment.fetchOne(db, key: id) else { return nil }
            _ = try Payment.deleteOne(db, key: id)
            guard var doc = try Document.fetchOne(db, key: payment.documentId) else { return nil }

            let remaining = try Payment.filter(Column("documentId") == doc.id).fetchAll(db)
            let paidSum = remaining.reduce(Decimal.zero) { $0 + $1.amountDecimal }.rounded(scale: 2)
            let balance = max(Decimal.zero, (doc.totalDecimal - paidSum).rounded(scale: 2))
            doc.cachedPaid = paidSum.exactString
            doc.cachedBalance = balance.exactString
            if paidSum <= 0 {
                doc.status = doc.sentDate != nil ? .sent : .draft
            } else if balance <= Decimal(string: "0.01")! {
                doc.status = .paid
            } else {
                doc.status = .partiallyPaid
            }
            doc.updatedAt = Date()
            try doc.save(db)
            return doc
        }
    }

    // MARK: - Recurring Templates

    public func fetchRecurringTemplates() throws -> [RecurringTemplate] {
        try database.dbQueue.read { db in
            try RecurringTemplate.order(Column("isActive").desc, Column("nextDueDate").asc).fetchAll(db)
        }
    }

    public func saveRecurringTemplate(_ template: RecurringTemplate) throws {
        var copy = template
        copy.updatedAt = Date()
        try database.dbQueue.write { db in
            try copy.save(db)
        }
    }

    public func deleteRecurringTemplate(id: String) throws {
        try database.dbQueue.write { db in
            _ = try RecurringTemplate.deleteOne(db, key: id)
        }
    }

    /// Generates a draft invoice from a recurring template and advances `nextDueDate`.
    public func generateInvoice(fromRecurringId templateId: String, issueDate: Date = Date()) throws -> Document {
        try database.dbQueue.write { db in
            guard var tpl = try RecurringTemplate.fetchOne(db, key: templateId) else {
                throw ChiffresError.notFound("Recurring template \(templateId)")
            }
            var profile = try BusinessProfile.fetchOne(db) ?? BusinessProfile()
            let currencies = try CurrencyRecord.fetchAll(db)
            let nextNum = profile.nextInvoiceNumber
            profile.nextInvoiceNumber += 1
            try profile.save(db)

            let yearStr = String(Calendar.current.component(.year, from: issueDate))
            let resolvedTitle = (tpl.invoiceTitle.isEmpty ? tpl.name : tpl.invoiceTitle)
                .replacingOccurrences(of: "{YYYY}", with: yearStr)

            let rate = currencies.first(where: { $0.code == tpl.currencyCode })?.rateDecimal ?? 1
            let resolvedLayoutId = try Self.resolveValidLayoutId(
                db,
                candidates: [tpl.layoutId, profile.defaultInvoiceLayoutId, DefaultLayouts.factureId],
                kind: .invoice
            )
            let resolvedPaymentMethodId = try Self.resolveValidPaymentMethodId(
                db,
                candidates: [tpl.paymentMethodId]
            )

            var doc = Document(
                kind: .invoice,
                number: SwissFormat.documentNumber(nextNum, padding: profile.numberPadding),
                title: resolvedTitle,
                notes: tpl.notes,
                status: .draft,
                isLocked: false,
                clientId: tpl.clientId,
                projectId: tpl.projectId,
                layoutId: resolvedLayoutId,
                paymentMethodId: resolvedPaymentMethodId,
                recurringTemplateId: tpl.id,
                issueDate: issueDate,
                dueDate: Calendar.current.date(byAdding: .day, value: tpl.paymentDays, to: issueDate),
                paymentDays: tpl.paymentDays,
                currencyCode: tpl.currencyCode,
                exchangeRateToCHF: rate,
                vatEnabled: profile.vatEnabledByDefault,
                vatRate: profile.defaultVatRateDecimal,
                language: tpl.language
            )

            let items: [DocumentItem] = tpl.items.enumerated().map { idx, draft in
                DocumentItem(
                    documentId: doc.id,
                    sortOrder: idx,
                    kind: draft.kind,
                    title: draft.title.replacingOccurrences(of: "{YYYY}", with: yearStr),
                    notes: draft.notes.replacingOccurrences(of: "{YYYY}", with: yearStr),
                    quantity: draft.quantityDecimal,
                    unit: draft.unit,
                    unitPrice: draft.unitPriceDecimal
                )
            }

            let calc = PricingEngine.calculate(
                items: items,
                vatEnabled: doc.vatEnabled,
                vatRate: doc.vatRateDecimal,
                roundToFiveCentimes: PricingEngine.shouldRoundToFiveCentimes(currencyCode: doc.currencyCode)
            )
            doc.cachedSubtotal = calc.subtotalBeforeDocDiscount.exactString
            doc.cachedTotal = calc.grandTotal.exactString
            doc.cachedBalance = calc.grandTotal.exactString

            try Self.sanitizeDocumentForeignKeys(db, doc: &doc)
            try doc.insert(db)
            for item in items { try item.insert(db) }

            tpl.lastGeneratedAt = issueDate
            tpl.nextDueDate = tpl.interval.nextDate(from: tpl.nextDueDate)
            tpl.updatedAt = Date()
            try tpl.save(db)

            return doc
        }
    }

    /// Converts an existing Estimate or Invoice into a new `RecurringTemplate` in one step
    /// and links the originating document to that template.
    public func createRecurringTemplate(
        fromDocumentId documentId: String,
        interval: RecurringInterval = .yearly,
        now: Date = Date()
    ) throws -> RecurringTemplate {
        try database.dbQueue.write { db in
            guard var doc = try Document.fetchOne(db, key: documentId) else {
                throw ChiffresError.notFound("Document \(documentId)")
            }
            guard let clientId = doc.clientId, !clientId.isEmpty else {
                throw ChiffresError.invalidOperation("Assign a client to this \(doc.kind.displayName.lowercased()) before converting it to a recurring template.")
            }

            let client = try Client.fetchOne(db, key: clientId)
            let profile = try BusinessProfile.fetchOne(db) ?? BusinessProfile()
            let existingLayouts = try LayoutTemplate.fetchAll(db)
            let validLayoutIds = Set(existingLayouts.map(\.id))

            let rawItems = try DocumentItem
                .filter(Column("documentId") == documentId)
                .order(Column("sortOrder").asc, Column("createdAt").asc)
                .fetchAll(db)

            let yearStr = String(Calendar.current.component(.year, from: doc.issueDate))
            func templatizeYear(_ s: String) -> String {
                guard !s.isEmpty else { return s }
                return s.replacingOccurrences(of: yearStr, with: "{YYYY}")
            }

            let itemDrafts: [RecurringItemDraft] = rawItems.compactMap { item in
                switch item.kind {
                case .cost, .title, .note:
                    return RecurringItemDraft(
                        kind: item.kind,
                        title: templatizeYear(item.title),
                        notes: templatizeYear(item.notes),
                        quantity: item.quantityDecimal,
                        unit: item.unit,
                        unitPrice: item.unitPriceDecimal
                    )
                case .group, .subtotal, .dynamicCost, .pageBreak:
                    return nil
                }
            }

            let cleanedTitle = doc.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let templateName: String
            if !cleanedTitle.isEmpty {
                templateName = cleanedTitle
            } else if let client {
                templateName = "Recurring — \(client.displayName)"
            } else {
                templateName = "Recurring \(doc.kind.displayName)"
            }

            let invoiceTitle = cleanedTitle.isEmpty ? templateName : templatizeYear(cleanedTitle)

            let candidateLayoutId: String? = (doc.kind == .invoice ? doc.layoutId : nil)
                ?? client?.defaultInvoiceLayoutId
                ?? profile.defaultInvoiceLayoutId
                ?? DefaultLayouts.factureId
            let resolvedLayoutId: String? = candidateLayoutId.flatMap { validLayoutIds.contains($0) ? $0 : nil }
                ?? existingLayouts.first(where: { !$0.archived && $0.documentKind == .invoice })?.id

            let resolvedPaymentMethodId = try Self.resolveValidPaymentMethodId(
                db,
                candidates: [doc.paymentMethodId, client?.defaultPaymentMethodId]
            )
            let validProjectId: String? = try doc.projectId.flatMap { pid in
                try Project.exists(db, key: pid) ? pid : nil
            }

            let nextDueDate: Date = (doc.kind == .invoice)
                ? interval.nextDate(from: doc.issueDate)
                : now

            let template = RecurringTemplate(
                name: templateName,
                invoiceTitle: invoiceTitle,
                clientId: clientId,
                projectId: validProjectId,
                layoutId: resolvedLayoutId,
                paymentMethodId: resolvedPaymentMethodId,
                currencyCode: doc.currencyCode,
                language: doc.language,
                interval: interval,
                nextDueDate: nextDueDate,
                lastGeneratedAt: doc.kind == .invoice ? doc.issueDate : nil,
                paymentDays: doc.paymentDays,
                isActive: true,
                items: itemDrafts,
                notes: doc.notes,
                createdAt: now,
                updatedAt: now
            )

            try template.insert(db)

            doc.recurringTemplateId = template.id
            doc.updatedAt = now
            try doc.save(db)

            return template
        }
    }

    /// Links or unlinks an existing document (even if locked/sent/paid) to a recurring template.
    public func setDocumentRecurringLink(documentId: String, recurringTemplateId: String?) throws {
        try database.dbQueue.write { db in
            guard var doc = try Document.fetchOne(db, key: documentId) else {
                throw ChiffresError.notFound("Document \(documentId)")
            }
            if let tplId = recurringTemplateId {
                guard try RecurringTemplate.fetchOne(db, key: tplId) != nil else {
                    throw ChiffresError.notFound("Recurring template \(tplId)")
                }
            }
            doc.recurringTemplateId = recurringTemplateId
            doc.updatedAt = Date()
            try doc.save(db)
        }
    }

    // MARK: - Manual Time Log

    public func fetchTimeEntries(
        clientId: String? = nil,
        projectId: String? = nil,
        unbilledOnly: Bool = false
    ) throws -> [TimeEntry] {
        try database.dbQueue.read { db in
            var req = TimeEntry.order(Column("workDate").desc, Column("createdAt").desc)
            if let clientId { req = req.filter(Column("clientId") == clientId) }
            if let projectId { req = req.filter(Column("projectId") == projectId) }
            if unbilledOnly { req = req.filter(Column("billedDocumentId") == nil) }
            return try req.fetchAll(db)
        }
    }

    public func fetchTimeEntry(id: String) throws -> TimeEntry? {
        try database.dbQueue.read { db in
            try TimeEntry.fetchOne(db, key: id)
        }
    }

    public func saveTimeEntry(_ entry: TimeEntry) throws {
        var copy = entry
        copy.updatedAt = Date()
        try database.dbQueue.write { db in
            try copy.save(db)
        }
    }

    /// Updates an existing (or new) time entry with validation.
    /// If the entry is linked to an unlocked draft invoice and `syncLinkedDraftInvoice` is `true`,
    /// the linked invoice line item and cached invoice totals are updated atomically.
    /// Editing entries linked to a locked invoice throws an error.
    @discardableResult
    public func updateTimeEntry(
        _ entry: TimeEntry,
        syncLinkedDraftInvoice: Bool = true
    ) throws -> TimeEntry {
        let trimmedDescription = entry.description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedDescription.isEmpty else {
            throw ChiffresError.invalidOperation("Description cannot be empty.")
        }
        guard entry.durationSeconds > 0 else {
            throw ChiffresError.invalidOperation("Duration must be greater than zero.")
        }
        guard entry.hourlyRateDecimal >= 0 else {
            throw ChiffresError.invalidOperation("Hourly rate cannot be negative.")
        }

        return try database.dbQueue.write { db in
            var copy = entry
            copy.description = trimmedDescription
            copy.updatedAt = Date()

            // Verify project ownership against client
            if let pid = copy.projectId {
                if let project = try Project.fetchOne(db, key: pid), project.clientId != copy.clientId {
                    copy.projectId = nil
                }
            }

            if let existing = try TimeEntry.fetchOne(db, key: copy.id) {
                // Preserve billing linkage (use unbillTimeEntries to detach)
                copy.billedDocumentId = existing.billedDocumentId
                copy.billedDocumentItemId = existing.billedDocumentItemId

                if let billedDocId = existing.billedDocumentId,
                   let linkedDoc = try Document.fetchOne(db, key: billedDocId) {
                    guard !linkedDoc.isLocked else {
                        throw ChiffresError.invalidOperation(
                            "Cannot edit time entry linked to locked invoice \(linkedDoc.number). Unlock the invoice first."
                        )
                    }
                    if let docClientId = linkedDoc.clientId, copy.clientId != docClientId {
                        throw ChiffresError.invalidOperation(
                            "Unbill this entry before moving it to a different client."
                        )
                    }

                    try copy.save(db)

                    if syncLinkedDraftInvoice,
                       let itemId = existing.billedDocumentItemId,
                       var linkedItem = try DocumentItem.fetchOne(db, key: itemId) {
                        let datePrefix = SwissFormat.shortDate(copy.workDate)
                        linkedItem.notes = "- \(datePrefix) - \(trimmedDescription)"
                        linkedItem.quantity = copy.hoursDecimal.rounded(scale: 4).exactString
                        linkedItem.durationSeconds = copy.durationSeconds
                        linkedItem.unitPrice = copy.hourlyRate
                        try linkedItem.save(db)

                        if let parentId = linkedItem.parentItemId,
                           var parentGroup = try DocumentItem.fetchOne(db, key: parentId),
                           parentGroup.kind == .group {
                            let siblings = try DocumentItem
                                .filter(Column("parentItemId") == parentId)
                                .fetchAll(db)
                            let distinctRates = Set(siblings.map(\.unitPriceDecimal))
                            if distinctRates.count == 1, let commonRate = distinctRates.first {
                                parentGroup.unitPrice = commonRate.exactString
                                try parentGroup.save(db)
                            }
                        }

                        _ = try recalculateDocumentTotals(db, documentId: linkedDoc.id)
                    }
                    return copy
                }
            }

            try copy.save(db)
            return copy
        }
    }

    /// Creates an unbilled duplicate of an existing time entry (optionally overriding the work date).
    @discardableResult
    public func duplicateTimeEntry(id: String, workDate: Date? = nil) throws -> TimeEntry {
        try database.dbQueue.write { db in
            guard let source = try TimeEntry.fetchOne(db, key: id) else {
                throw ChiffresError.notFound("Time entry \(id)")
            }
            let now = Date()
            let copy = TimeEntry(
                id: UUID().uuidString,
                clientId: source.clientId,
                projectId: source.projectId,
                workDate: workDate ?? source.workDate,
                durationSeconds: source.durationSeconds,
                hourlyRate: source.hourlyRateDecimal,
                description: source.description,
                billedDocumentId: nil,
                billedDocumentItemId: nil,
                createdAt: now,
                updatedAt: now,
                startMinutes: source.startMinutes
            )
            try copy.insert(db)
            return copy
        }
    }

    public func deleteTimeEntry(id: String) throws {
        _ = try deleteTimeEntries(ids: [id])
    }

    /// Deletes one or more unbilled time entries atomically. Refuses to delete billed entries.
    @discardableResult
    public func deleteTimeEntries(ids: [String]) throws -> Int {
        guard !ids.isEmpty else { return 0 }
        return try database.dbQueue.write { db in
            let entries = try TimeEntry.filter(ids.contains(Column("id"))).fetchAll(db)
            if entries.contains(where: { $0.isBilled }) {
                throw ChiffresError.invalidOperation(
                    "Cannot delete billed time entries. Unbill them from their draft invoice first."
                )
            }
            return try TimeEntry.filter(ids.contains(Column("id"))).deleteAll(db)
        }
    }

    /// Detaches billed time entries from unlocked draft invoices, optionally removing their corresponding
    /// invoice line items (and any now-empty parent groups) and recalculating invoice totals.
    @discardableResult
    public func unbillTimeEntries(ids: [String], removeFromInvoice: Bool = true) throws -> Int {
        guard !ids.isEmpty else { return 0 }
        return try database.dbQueue.write { db in
            let entries = try TimeEntry
                .filter(ids.contains(Column("id")))
                .filter(Column("billedDocumentId") != nil || Column("billedDocumentItemId") != nil)
                .fetchAll(db)
            guard !entries.isEmpty else { return 0 }

            let docIds = Set(entries.compactMap(\.billedDocumentId))
            for docId in docIds {
                if let doc = try Document.fetchOne(db, key: docId), doc.isLocked {
                    throw ChiffresError.invalidOperation(
                        "Invoice \(doc.number) is locked. Unlock it first to unbill time entries."
                    )
                }
            }

            var affectedDocIds: Set<String> = []
            var candidateGroupIds: Set<String> = []
            let now = Date()

            for var entry in entries {
                let docId = entry.billedDocumentId
                let itemId = entry.billedDocumentItemId

                entry.billedDocumentId = nil
                entry.billedDocumentItemId = nil
                entry.updatedAt = now
                try entry.save(db)

                if removeFromInvoice, let itemId {
                    if let item = try DocumentItem.fetchOne(db, key: itemId) {
                        if let parentId = item.parentItemId {
                            candidateGroupIds.insert(parentId)
                        }
                        affectedDocIds.insert(item.documentId)
                        _ = try DocumentItem.deleteOne(db, key: itemId)
                    }
                }
                if let docId {
                    affectedDocIds.insert(docId)
                }
            }

            if removeFromInvoice {
                for groupId in candidateGroupIds {
                    if let group = try DocumentItem.fetchOne(db, key: groupId), group.kind == .group {
                        let remainingChildren = try DocumentItem
                            .filter(Column("parentItemId") == groupId)
                            .fetchCount(db)
                        if remainingChildren == 0 {
                            _ = try DocumentItem.deleteOne(db, key: groupId)
                        }
                    }
                }

                for docId in affectedDocIds {
                    _ = try recalculateDocumentTotals(db, documentId: docId)
                }
            }

            return entries.count
        }
    }

    /// Applies batch edits to multiple unbilled time entries inside a single transaction.
    /// Pass `projectId: .some(nil)` to explicitly clear the project, or `projectId: nil` to leave it unchanged.
    @discardableResult
    public func bulkUpdateTimeEntries(
        ids: [String],
        clientId: String? = nil,
        projectId: String?? = nil,
        hourlyRate: Decimal? = nil,
        workDate: Date? = nil
    ) throws -> Int {
        guard !ids.isEmpty else { return 0 }
        if let hourlyRate, hourlyRate < 0 {
            throw ChiffresError.invalidOperation("Hourly rate cannot be negative.")
        }

        return try database.dbQueue.write { db in
            let entries = try TimeEntry.filter(ids.contains(Column("id"))).fetchAll(db)
            guard !entries.isEmpty else { return 0 }
            if entries.contains(where: { $0.isBilled }) {
                throw ChiffresError.invalidOperation(
                    "Cannot bulk edit billed time entries. Unbill them first."
                )
            }

            let allProjects = try Project.fetchAll(db)
            let projectsById = Dictionary(uniqueKeysWithValues: allProjects.map { ($0.id, $0) })
            let now = Date()

            for var entry in entries {
                if let newClientId = clientId {
                    entry.clientId = newClientId
                    if projectId == nil, let existingPid = entry.projectId {
                        if projectsById[existingPid]?.clientId != newClientId {
                            entry.projectId = nil
                        }
                    }
                }
                if let wrappedProjectId = projectId {
                    if let newPid = wrappedProjectId, projectsById[newPid]?.clientId == entry.clientId {
                        entry.projectId = newPid
                    } else {
                        entry.projectId = nil
                    }
                }
                if let newRate = hourlyRate {
                    entry.hourlyRate = newRate.exactString
                }
                if let newDate = workDate {
                    entry.workDate = newDate
                }
                entry.updatedAt = now
                try entry.save(db)
            }

            return entries.count
        }
    }

    /// Recalculates and persists a document's cached totals within an open write transaction.
    @discardableResult
    private func recalculateDocumentTotals(_ db: Database, documentId: String) throws -> Document? {
        guard var doc = try Document.fetchOne(db, key: documentId) else { return nil }
        let items = try DocumentItem
            .filter(Column("documentId") == doc.id)
            .order(Column("sortOrder").asc)
            .fetchAll(db)
        let calc = PricingEngine.calculate(
            items: items,
            documentDiscountPercent: doc.documentDiscountPercentDecimal,
            vatEnabled: doc.vatEnabled,
            vatRate: doc.vatRateDecimal,
            roundToFiveCentimes: PricingEngine.shouldRoundToFiveCentimes(currencyCode: doc.currencyCode)
        )
        let payments = try Payment.filter(Column("documentId") == doc.id).fetchAll(db)
        let paidSum = payments.reduce(Decimal.zero) { $0 + $1.amountDecimal }.rounded(scale: 2)
        doc.cachedSubtotal = calc.subtotalBeforeDocDiscount.exactString
        doc.cachedDiscount = calc.documentDiscountAmount.exactString
        doc.cachedTax = calc.vatAmount.exactString
        doc.cachedTotal = calc.grandTotal.exactString
        doc.cachedPaid = paidSum.exactString
        doc.cachedBalance = max(Decimal.zero, (calc.grandTotal - paidSum).rounded(scale: 2)).exactString
        doc.updatedAt = Date()
        if doc.externalSource != nil { doc.locallyModified = true }
        try doc.save(db)
        return doc
    }

    /// Bills selected unbilled time entries into either an existing draft invoice or a brand new hourly draft invoice.
    /// Creates a Group item (matching invoice 00338 style) with child hourly items and bulleted `DD.MM.YY - description` notes.
    public func billTimeEntries(
        entryIds: [String],
        groupTitle: String,
        targetDocumentId: String? = nil,
        invoiceTitle: String = ""
    ) throws -> Document {
        try database.dbQueue.write { db in
            let entries = try TimeEntry
                .filter(entryIds.contains(Column("id")))
                .filter(Column("billedDocumentId") == nil)
                .order(Column("workDate").asc, Column("createdAt").asc)
                .fetchAll(db)

            guard let first = entries.first else {
                throw ChiffresError.invalidOperation("No unbilled time entries selected.")
            }

            let uniqueClientIds = Set(entries.map(\.clientId))
            guard uniqueClientIds.count == 1 else {
                throw ChiffresError.invalidOperation(
                    "Selected time entries belong to multiple clients. Please bill one client at a time."
                )
            }

            var doc: Document
            if let targetDocumentId, let existing = try Document.fetchOne(db, key: targetDocumentId) {
                guard !existing.isLocked else {
                    throw ChiffresError.invalidOperation("Cannot add time entries to a locked invoice.")
                }
                if let docClientId = existing.clientId, docClientId != first.clientId {
                    throw ChiffresError.invalidOperation("Target invoice belongs to a different client.")
                }
                doc = existing
            } else {
                var profile = try BusinessProfile.fetchOne(db) ?? BusinessProfile()
                let client = try Client.fetchOne(db, key: first.clientId)
                let currencies = try CurrencyRecord.fetchAll(db)
                let nextNum = profile.nextInvoiceNumber
                profile.nextInvoiceNumber += 1
                try profile.save(db)

                let currencyCode = client?.defaultCurrencyCode ?? profile.defaultCurrencyCode
                let rate = currencies.first(where: { $0.code == currencyCode })?.rateDecimal ?? 1
                let now = Date()
                let paymentDays = client?.defaultPaymentDays ?? profile.defaultPaymentDays
                let resolvedLayoutId = try Self.resolveValidLayoutId(
                    db,
                    candidates: [
                        DefaultLayouts.factureHoraireSansConditionId,
                        client?.defaultInvoiceLayoutId,
                        profile.defaultInvoiceLayoutId,
                        DefaultLayouts.factureId
                    ],
                    kind: .invoice
                )
                let resolvedPaymentMethodId = try Self.resolveValidPaymentMethodId(
                    db,
                    candidates: [client?.defaultPaymentMethodId]
                )

                doc = Document(
                    kind: .invoice,
                    number: SwissFormat.documentNumber(nextNum, padding: profile.numberPadding),
                    title: invoiceTitle,
                    status: .draft,
                    isLocked: false,
                    clientId: first.clientId,
                    projectId: first.projectId,
                    layoutId: resolvedLayoutId,
                    paymentMethodId: resolvedPaymentMethodId,
                    issueDate: now,
                    dueDate: Calendar.current.date(byAdding: .day, value: paymentDays, to: now),
                    paymentDays: paymentDays,
                    currencyCode: currencyCode,
                    exchangeRateToCHF: rate,
                    vatEnabled: profile.vatEnabledByDefault,
                    vatRate: profile.defaultVatRateDecimal,
                    language: client?.defaultLanguage ?? .fr
                )
                try Self.sanitizeDocumentForeignKeys(db, doc: &doc)
                try doc.insert(db)
            }

            let existingItems = try DocumentItem
                .filter(Column("documentId") == doc.id)
                .order(Column("sortOrder").asc)
                .fetchAll(db)
            let nextSort = (existingItems.filter { $0.parentItemId == nil }.map(\.sortOrder).max() ?? -1) + 1

            let groupItem = DocumentItem(
                documentId: doc.id,
                parentItemId: nil,
                sortOrder: nextSort,
                kind: .group,
                title: groupTitle.isEmpty ? "Développement web" : groupTitle,
                unit: "h",
                unitPrice: first.hourlyRateDecimal
            )
            try groupItem.insert(db)

            for (idx, var entry) in entries.enumerated() {
                let datePrefix = SwissFormat.shortDate(entry.workDate)
                let bulletText = "- \(datePrefix) - \(entry.description)"
                let child = DocumentItem(
                    documentId: doc.id,
                    parentItemId: groupItem.id,
                    sortOrder: idx,
                    kind: .cost,
                    title: groupItem.title,
                    notes: bulletText,
                    quantity: entry.hoursDecimal.rounded(scale: 4),
                    unit: "h",
                    durationSeconds: entry.durationSeconds,
                    unitPrice: entry.hourlyRateDecimal
                )
                try child.insert(db)

                entry.billedDocumentId = doc.id
                entry.billedDocumentItemId = child.id
                entry.updatedAt = Date()
                try entry.save(db)
            }

            return (try recalculateDocumentTotals(db, documentId: doc.id)) ?? doc
        }
    }

    // MARK: - Expenses & Categories

    public func fetchExpenseCategories(includeArchived: Bool = false) throws -> [ExpenseCategory] {
        try database.dbQueue.read { db in
            var req = ExpenseCategory.order(Column("sortOrder").asc, Column("name").asc)
            if !includeArchived { req = req.filter(Column("archived") == false) }
            return try req.fetchAll(db)
        }
    }

    public func saveExpenseCategory(_ category: ExpenseCategory) throws {
        try database.dbQueue.write { db in
            try category.save(db)
        }
    }

    public func deleteExpenseCategory(id: String) throws {
        try database.dbQueue.write { db in
            _ = try ExpenseCategory.deleteOne(db, key: id)
        }
    }

    public func fetchExpenses(year: Int? = nil) throws -> [Expense] {
        try database.dbQueue.read { db in
            let all = try Expense.order(Column("expenseDate").desc, Column("createdAt").desc).fetchAll(db)
            guard let year else { return all }
            let cal = Calendar.current
            return all.filter { cal.component(.year, from: $0.expenseDate) == year }
        }
    }

    public func saveExpense(_ expense: Expense) throws {
        var copy = expense
        copy.updatedAt = Date()
        try database.dbQueue.write { db in
            try copy.save(db)
        }
    }

    public func deleteExpense(id: String) throws {
        let attachments = (try? fetchExpenseAttachments(expenseId: id)) ?? []
        try database.dbQueue.write { db in
            _ = try Expense.deleteOne(db, key: id)
        }
        if let pkg = package, !pkg.isReadOnly {
            try? CompanionInbox.mutatePackage(at: pkg.rootURL) { coordinatedRoot in
                let fm = FileManager.default
                // Remove attached receipt files
                for att in attachments {
                    let fileURL = coordinatedRoot.appendingPathComponent(att.relativePath)
                    if fm.fileExists(atPath: fileURL.path) {
                        try? fm.removeItem(at: fileURL)
                    }
                }
                // Also remove any retained inbox JSON events referencing this deleted expense.
                // MUST use listEventFileURLsUncoordinated here — we are already inside mutatePackage's NSFileCoordinator write claim.
                let inboxDir = coordinatedRoot.appendingPathComponent("inbox", isDirectory: true)
                for url in CompanionInbox.listEventFileURLsUncoordinated(in: inboxDir) {
                    if let data = try? Data(contentsOf: url),
                       let ev = try? CompanionInbox.decoder.decode(CompanionInboxEvent.self, from: data) {
                        switch ev.payload {
                        case .upsertExpense(let exp, _) where exp.id == id:
                            try? fm.removeItem(at: url)
                        case .deleteExpense(let expId) where expId == id:
                            try? fm.removeItem(at: url)
                        default:
                            break
                        }
                    }
                }
            }
        }
    }

    /// Notifies iCloud Drive (`FileProvider`) that `chiffres.sqlite` inside the `.chiffres` bundle changed on macOS,
    /// so connected iOS/iPadOS devices receive desktop edits & deletions promptly.
    public func notifyPackageChanged() {
        guard let pkg = package, !pkg.isReadOnly else { return }
        CompanionInbox.notifyPackageModified(at: pkg.rootURL)
    }

    // MARK: - Expense Attachments

    public func fetchExpenseAttachments(expenseId: String) throws -> [ExpenseAttachment] {
        try database.dbQueue.read { db in
            try ExpenseAttachment
                .filter(Column("expenseId") == expenseId)
                .order(Column("createdAt").asc)
                .fetchAll(db)
        }
    }

    public func fetchAllExpenseAttachments() throws -> [ExpenseAttachment] {
        try database.dbQueue.read { db in
            try ExpenseAttachment.order(Column("createdAt").asc).fetchAll(db)
        }
    }

    public func saveExpenseAttachment(_ attachment: ExpenseAttachment) throws {
        try database.dbQueue.write { db in
            try attachment.save(db)
        }
    }

    public func deleteExpenseAttachment(id: String) throws {
        try database.dbQueue.write { db in
            _ = try ExpenseAttachment.deleteOne(db, key: id)
        }
    }

    public func addAttachment(
        toExpense expense: Expense,
        data: Data,
        originalFilename: String,
        mimeType: String = "application/pdf"
    ) throws -> ExpenseAttachment {
        guard let package else {
            throw ChiffresError.invalidOperation("No active package available to store attachment.")
        }
        let ext = (originalFilename as NSString).pathExtension.isEmpty
            ? (mimeType.lowercased().contains("pdf") ? "pdf" : "jpg")
            : (originalFilename as NSString).pathExtension
        let attId = UUID().uuidString
        let relPath = ChiffresPackage.makeReceiptRelativePath(
            date: expense.expenseDate,
            label: expense.label,
            fileExtension: ext,
            attachmentId: attId
        )
        try package.writeAsset(data: data, relativePath: relPath)
        let att = ExpenseAttachment(
            id: attId,
            expenseId: expense.id,
            relativePath: relPath,
            originalFilename: originalFilename,
            mimeType: mimeType,
            fileSizeBytes: data.count
        )
        try saveExpenseAttachment(att)
        return att
    }

    public func fetchAppliedInboxEventIds() throws -> Set<String> {
        try database.dbQueue.read { db in
            // Graceful fallback when reading a pre-v6 database read-only
            guard try db.tableExists(AppliedInboxEvent.databaseTableName) else { return [] }
            let rows = try AppliedInboxEvent.fetchAll(db)
            return Set(rows.map(\.eventId))
        }
    }

    /// Safe read-only fetch of expense attachments that degrades gracefully on pre-v6 databases.
    public func fetchAllExpenseAttachmentsSafely() throws -> [ExpenseAttachment] {
        try database.dbQueue.read { db in
            guard try db.tableExists(ExpenseAttachment.databaseTableName) else { return [] }
            return try ExpenseAttachment.order(Column("createdAt").asc).fetchAll(db)
        }
    }

    /// Safe read-only fetch of expenses that works even on a pre-v6 database opened read-only from iOS.
    public func fetchExpensesSafely(year: Int? = nil) throws -> [Expense] {
        try database.dbQueue.read { db in
            let cols = try db.columns(in: Expense.databaseTableName).map(\.name)
            let hasV6 = cols.contains("status")
            let all: [Expense]
            if hasV6 {
                all = try Expense.order(Column("expenseDate").desc, Column("createdAt").desc).fetchAll(db)
            } else {
                let rows = try Row.fetchAll(db, sql: "SELECT id, expenseDate, label, categoryId, amountCHF, notes, createdAt, updatedAt FROM expenses ORDER BY expenseDate DESC, createdAt DESC")
                all = rows.map { row in
                    Expense(
                        id: row["id"],
                        expenseDate: row["expenseDate"],
                        label: row["label"],
                        categoryId: row["categoryId"],
                        amountCHF: Decimal.parse(row["amountCHF"] ?? "0"),
                        notes: row["notes"] ?? "",
                        status: .complete,
                        originalAmount: nil,
                        originalCurrency: nil,
                        createdAt: row["createdAt"],
                        updatedAt: row["updatedAt"]
                    )
                }
            }
            guard let year else { return all }
            let cal = Calendar.current
            return all.filter { cal.component(.year, from: $0.expenseDate) == year }
        }
    }

    // MARK: - Vouchers & Voucher Layouts

    public func fetchVoucherLayouts(includeArchived: Bool = false) throws -> [VoucherLayout] {
        try database.dbQueue.read { db in
            var req = VoucherLayout.order(Column("isDefault").desc, Column("name").asc)
            if !includeArchived { req = req.filter(Column("archived") == false) }
            return try req.fetchAll(db)
        }
    }

    public func fetchVoucherLayout(id: String?) throws -> VoucherLayout? {
        guard let id else { return nil }
        return try database.dbQueue.read { db in try VoucherLayout.fetchOne(db, key: id) }
    }

    public func saveVoucherLayout(_ layout: VoucherLayout) throws {
        var copy = layout
        copy.updatedAt = Date()
        try database.dbQueue.write { db in
            if copy.isDefault {
                try db.execute(sql: "UPDATE voucher_layouts SET isDefault = 0 WHERE id != ?", arguments: [copy.id])
            }
            try copy.save(db)
        }
    }

    public func duplicateVoucherLayout(_ layout: VoucherLayout, newName: String) throws -> VoucherLayout {
        var copy = layout
        copy.id = UUID().uuidString
        copy.name = newName
        copy.isDefault = false
        copy.createdAt = Date()
        copy.updatedAt = Date()
        try saveVoucherLayout(copy)
        return copy
    }

    public func deleteVoucherLayout(id: String) throws {
        try database.dbQueue.write { db in
            _ = try VoucherLayout.deleteOne(db, key: id)
            let fallbackVL = try Self.resolveValidVoucherLayoutId(db, candidates: [])
            try db.execute(
                sql: "UPDATE business_profile SET defaultVoucherLayoutId = ? WHERE defaultVoucherLayoutId = ?",
                arguments: [fallbackVL, id]
            )
        }
    }

    public func fetchVouchers(includeArchived: Bool = false) throws -> [Voucher] {
        try database.dbQueue.read { db in
            var req = Voucher.order(Column("purchaseDate").desc, Column("createdAt").desc)
            if !includeArchived { req = req.filter(Column("archived") == false) }
            return try req.fetchAll(db)
        }
    }

    public func fetchVoucher(id: String) throws -> Voucher? {
        try database.dbQueue.read { db in try Voucher.fetchOne(db, key: id) }
    }

    /// Generates the next sequential voucher code (e.g. `BC-2026-0001`) inside an open write transaction.
    public static func allocateVoucherCode(db: Database, forDate date: Date = Date()) throws -> String {
        var profile = try BusinessProfile.fetchOne(db) ?? BusinessProfile()
        let prefix = profile.voucherCodePrefix.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectivePrefix = prefix.isEmpty ? "BC" : prefix
        let year = Calendar.current.component(.year, from: date)
        let seq = profile.nextVoucherNumber
        profile.nextVoucherNumber += 1
        try profile.save(db)
        return "\(effectivePrefix)-\(year)-\(String(format: "%04d", seq))"
    }

    /// Creates a new manual voucher using profile defaults and allocates the next voucher code.
    public func createManualVoucher(
        clientId: String? = nil,
        voucherType: VoucherType = .amount,
        valueCHF: Decimal = 100,
        serviceName: String = "",
        buyerName: String = "",
        buyerEmail: String = "",
        recipientName: String = "",
        deliveryType: VoucherDeliveryType = .printAtHome,
        language: DocumentLanguage = .fr,
        purchaseDate: Date = Date()
    ) throws -> Voucher {
        try database.dbQueue.write { db in
            let profile = try BusinessProfile.fetchOne(db) ?? BusinessProfile()
            let code = try Self.allocateVoucherCode(db: db, forDate: purchaseDate)
            let shipping: Decimal = (deliveryType == .printed) ? 2 : 0
            let validUntil = Calendar.current.date(byAdding: .month, value: max(1, profile.defaultVoucherValidityMonths), to: purchaseDate)
            let validClientId: String? = try clientId.flatMap { cid in
                try Client.exists(db, key: cid) ? cid : nil
            }
            let validLayoutId = try Self.resolveValidVoucherLayoutId(
                db,
                candidates: [profile.defaultVoucherLayoutId, DefaultVoucherLayouts.a5LandscapeId]
            )
            let voucher = Voucher(
                code: code,
                clientId: validClientId,
                source: .manual,
                status: .issued,
                voucherType: voucherType,
                deliveryType: deliveryType,
                buyerName: buyerName,
                buyerEmail: buyerEmail,
                recipientName: recipientName,
                serviceName: serviceName,
                voucherValueCHF: valueCHF,
                shippingFeeCHF: shipping,
                amountPaidCHF: valueCHF + shipping,
                isPaid: true,
                currencyCode: "CHF",
                purchaseDate: purchaseDate,
                validUntil: validUntil,
                layoutId: validLayoutId,
                language: language
            )
            try voucher.insert(db)
            return voucher
        }
    }

    public func saveVoucher(_ voucher: Voucher) throws {
        var copy = voucher
        copy.updatedAt = Date()
        try database.dbQueue.write { db in
            if let lid = copy.layoutId, !(try VoucherLayout.exists(db, key: lid)) {
                copy.layoutId = try Self.resolveValidVoucherLayoutId(db, candidates: [])
            }
            if let cid = copy.clientId, !(try Client.exists(db, key: cid)) {
                copy.clientId = nil
            }
            try copy.save(db)
        }
    }

    /// Quick one-click toggle to tick/untick a voucher as Used (`redeemed`).
    public func toggleVoucherRedeemed(id: String, used: Bool, note: String? = nil, at date: Date = Date()) throws -> Voucher {
        try database.dbQueue.write { db in
            guard var voucher = try Voucher.fetchOne(db, key: id) else {
                throw ChiffresError.notFound("Voucher \(id)")
            }
            if used {
                voucher.status = .redeemed
                voucher.redeemedAt = voucher.redeemedAt ?? date
                if let note { voucher.redemptionNotes = note }
            } else {
                voucher.status = .issued
                voucher.redeemedAt = nil
            }
            voucher.updatedAt = Date()
            try voucher.save(db)
            return voucher
        }
    }

    public func deleteVoucher(id: String) throws {
        try database.dbQueue.write { db in
            _ = try Voucher.deleteOne(db, key: id)
        }
    }

    // MARK: - Dashboard Snapshot

    public func computeDashboard(year: Int, now: Date = Date()) throws -> DashboardSnapshot {
        try database.dbQueue.read { db in
            let cal = Calendar.current
            let profile = try BusinessProfile.fetchOne(db) ?? BusinessProfile()
            let allDocs = try Document.filter(Column("archived") == false).fetchAll(db)
            let allPayments = try Payment.fetchAll(db)
            let allExpenses = try Expense.fetchAll(db)
            let allClients = try Client.fetchAll(db)
            let allProjects = try Project.fetchAll(db)
            let allVouchers = try Voucher.filter(Column("archived") == false).fetchAll(db)
            let unbilledEntries = try TimeEntry.filter(Column("billedDocumentId") == nil).fetchAll(db)
            let activeRecurring = try RecurringTemplate
                .filter(Column("isActive") == true)
                .order(Column("nextDueDate").asc)
                .fetchAll(db)

            let clientsById = Dictionary(uniqueKeysWithValues: allClients.map { ($0.id, $0) })
            let projectsById = Dictionary(uniqueKeysWithValues: allProjects.map { ($0.id, $0) })
            let docsById = Dictionary(uniqueKeysWithValues: allDocs.map { ($0.id, $0) })

            // Actionable Invoices
            let openInvoices = allDocs.filter {
                $0.kind == .invoice && ($0.status == .sent || $0.status == .partiallyPaid) && $0.balanceDecimal > 0
            }
            let overdueInvoices = openInvoices
                .filter { $0.isOverdue(asOf: now) }
                .sorted { ($0.dueDate ?? .distantPast) < ($1.dueDate ?? .distantPast) }
            let pendingTotal = openInvoices.reduce(Decimal.zero) { $0 + $1.balanceInCHF }.rounded(scale: 2)
            let overdueTotal = overdueInvoices.reduce(Decimal.zero) { $0 + $1.balanceInCHF }.rounded(scale: 2)

            // Estimate Pipeline
            let estimates = allDocs.filter { $0.kind == .estimate }
            let draftEstimates = estimates.filter { $0.status == .draft }
            let sentEstimates = estimates.filter { $0.status == .sent }
            let validatedEstimates = estimates.filter { $0.status == .validated }

            let draftEstTotal = draftEstimates.reduce(Decimal.zero) { $0 + $1.totalInCHF }.rounded(scale: 2)
            let sentEstTotal = sentEstimates.reduce(Decimal.zero) { $0 + $1.totalInCHF }.rounded(scale: 2)
            let valEstTotal = validatedEstimates.reduce(Decimal.zero) { $0 + $1.totalInCHF }.rounded(scale: 2)

            // Cash-basis monthly revenue (current year vs previous year) & expenses
            var curMonthRev = Array(repeating: Decimal.zero, count: 12)
            var prevMonthRev = Array(repeating: Decimal.zero, count: 12)
            var curMonthExp = Array(repeating: Decimal.zero, count: 12)
            var clientYearTotals: [String: (Decimal, Int)] = [:]
            var yearsSet: Set<Int> = [cal.component(.year, from: now)]

            for payment in allPayments {
                let py = cal.component(.year, from: payment.paymentDate)
                let pm = cal.component(.month, from: payment.paymentDate) - 1
                yearsSet.insert(py)
                let chf = payment.amountInCHF
                if py == year && pm >= 0 && pm < 12 {
                    curMonthRev[pm] += chf
                    if let doc = docsById[payment.documentId], let cid = doc.clientId {
                        let cur = clientYearTotals[cid] ?? (0, 0)
                        clientYearTotals[cid] = (cur.0 + chf, cur.1 + 1)
                    }
                } else if py == year - 1 && pm >= 0 && pm < 12 {
                    prevMonthRev[pm] += chf
                }
            }

            for doc in allDocs {
                yearsSet.insert(cal.component(.year, from: doc.issueDate))
            }

            for exp in allExpenses where exp.countsInAccounting {
                let ey = cal.component(.year, from: exp.expenseDate)
                let em = cal.component(.month, from: exp.expenseDate) - 1
                yearsSet.insert(ey)
                if ey == year && em >= 0 && em < 12 {
                    curMonthExp[em] += exp.amountDecimal
                }
            }

            // Optional: include paid vouchers in revenue when enabled for this package
            if profile.includeVouchersInAccounting {
                for v in allVouchers where v.countsAsAccountingRevenue {
                    let vy = cal.component(.year, from: v.purchaseDate)
                    let vm = cal.component(.month, from: v.purchaseDate) - 1
                    yearsSet.insert(vy)
                    if vy == year && vm >= 0 && vm < 12 {
                        curMonthRev[vm] += v.amountPaidDecimal
                    } else if vy == year - 1 && vm >= 0 && vm < 12 {
                        prevMonthRev[vm] += v.amountPaidDecimal
                    }
                }
            }

            let activeVouchers = allVouchers.filter { $0.effectiveStatus == .issued || $0.effectiveStatus == .pending }
            let pendingVouchersCount = allVouchers.filter { $0.effectiveStatus == .pending }.count
            let redeemedVouchersCount = allVouchers.filter { $0.effectiveStatus == .redeemed }.count
            let activeVouchersCHF = activeVouchers.reduce(Decimal.zero) { $0 + $1.voucherValueDecimal }.rounded(scale: 2)

            let monthSymbols = DateFormatter().shortMonthSymbols ?? ["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"]
            let series = (0..<12).map { idx in
                MonthlyRevenuePoint(
                    month: idx + 1,
                    monthLabel: monthSymbols[idx],
                    currentYearCHF: curMonthRev[idx].rounded(scale: 2),
                    previousYearCHF: prevMonthRev[idx].rounded(scale: 2),
                    expensesCHF: curMonthExp[idx].rounded(scale: 2)
                )
            }

            let ytdIncome = curMonthRev.reduce(Decimal.zero, +).rounded(scale: 2)
            let prevIncome = prevMonthRev.reduce(Decimal.zero, +).rounded(scale: 2)
            let ytdExpenses = curMonthExp.reduce(Decimal.zero, +).rounded(scale: 2)
            let ytdNet = (ytdIncome - ytdExpenses).rounded(scale: 2)

            // Unbilled time grouped by project/client
            let unbilledGrouped = Dictionary(grouping: unbilledEntries) { entry in
                entry.projectId ?? "client-\(entry.clientId)"
            }
            let unbilledSummaries: [UnbilledProjectSummary] = unbilledGrouped.values.compactMap { list in
                guard let first = list.first else { return nil }
                let totalSec = list.reduce(0) { $0 + $1.durationSeconds }
                let totalChf = list.reduce(Decimal.zero) { $0 + $1.estimatedAmount }.rounded(scale: 2)
                let cName = clientsById[first.clientId]?.displayName ?? "Unknown Client"
                let pName = first.projectId.flatMap { projectsById[$0]?.name } ?? "General"
                return UnbilledProjectSummary(
                    clientId: first.clientId,
                    clientName: cName,
                    projectId: first.projectId,
                    projectName: pName,
                    totalSeconds: totalSec,
                    estimatedCHF: totalChf,
                    entryCount: list.count
                )
            }.sorted { $0.estimatedCHF > $1.estimatedCHF }

            let totalUnbilledSec = unbilledEntries.reduce(0) { $0 + $1.durationSeconds }
            let totalUnbilledCHF = unbilledEntries.reduce(Decimal.zero) { $0 + $1.estimatedAmount }.rounded(scale: 2)

            // Upcoming recurring renewals (due within 60 days or past due)
            let horizon = cal.date(byAdding: .day, value: 60, to: now) ?? now
            let upcoming = activeRecurring.filter { $0.nextDueDate <= horizon }

            // Top clients for selected year
            let topClients: [TopClientSummary] = clientYearTotals.map { cid, pair in
                let share = ytdIncome > 0 ? (pair.0.doubleValue / ytdIncome.doubleValue) * 100.0 : 0.0
                return TopClientSummary(
                    clientId: cid,
                    clientName: clientsById[cid]?.displayName ?? "Unknown Client",
                    totalCHF: pair.0.rounded(scale: 2),
                    invoiceCount: pair.1,
                    sharePercent: share
                )
            }
            .sorted { $0.totalCHF > $1.totalCHF }
            .prefix(8)
            .map { $0 }

            return DashboardSnapshot(
                year: year,
                pendingInvoices: openInvoices.sorted { ($0.dueDate ?? $0.issueDate) < ($1.dueDate ?? $1.issueDate) },
                overdueInvoices: overdueInvoices,
                pendingTotalCHF: pendingTotal,
                overdueTotalCHF: overdueTotal,
                draftEstimates: draftEstimates,
                sentEstimates: sentEstimates,
                validatedEstimates: validatedEstimates,
                draftEstimatesCHF: draftEstTotal,
                sentEstimatesCHF: sentEstTotal,
                validatedEstimatesCHF: valEstTotal,
                ytdIncomeCHF: ytdIncome,
                ytdExpensesCHF: ytdExpenses,
                ytdNetProfitCHF: ytdNet,
                previousYearIncomeCHF: prevIncome,
                monthlySeries: series,
                unbilledTotalSeconds: totalUnbilledSec,
                unbilledEstimatedCHF: totalUnbilledCHF,
                unbilledByProject: unbilledSummaries,
                upcomingRecurring: upcoming,
                topClients: topClients,
                activeVouchersCount: activeVouchers.count,
                activeVouchersCHF: activeVouchersCHF,
                pendingVouchersCount: pendingVouchersCount,
                redeemedVouchersCount: redeemedVouchersCount,
                availableYears: yearsSet.sorted(by: >)
            )
        }
    }
}

public enum ChiffresError: LocalizedError, Sendable {
    case notFound(String)
    case invalidOperation(String)

    public var errorDescription: String? {
        switch self {
        case .notFound(let msg): return "Not found: \(msg)"
        case .invalidOperation(let msg): return msg
        }
    }
}

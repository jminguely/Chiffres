import Foundation
import GRDB

public final class ChiffresDatabase: Sendable {
    public let dbQueue: DatabaseQueue
    public let isReadOnly: Bool

    public init(path: String, readOnly: Bool = false, immutable: Bool = false) throws {
        self.isReadOnly = readOnly
        var config = Configuration()
        config.readonly = readOnly
        config.foreignKeysEnabled = true
        if !readOnly {
            config.prepareDatabase { db in
                // Single-file atomic commits keep SQLite safe inside iCloud Drive / synced folders
                try db.execute(sql: "PRAGMA journal_mode = DELETE")
                try db.execute(sql: "PRAGMA synchronous = FULL")
                try db.execute(sql: "PRAGMA foreign_keys = ON")
            }
        } else {
            config.prepareDatabase { db in
                try db.execute(sql: "PRAGMA query_only = ON")
            }
        }
        let connectionPath: String
        if readOnly && immutable && path != ":memory:" {
            let fileURL = URL(fileURLWithPath: path)
            connectionPath = "\(fileURL.absoluteString)?immutable=1"
        } else {
            connectionPath = path
        }
        self.dbQueue = try DatabaseQueue(path: connectionPath, configuration: config)
        if !readOnly {
            try Self.migrator.migrate(dbQueue)
            try seedDefaultsIfNeeded()
        }
    }

    /// In-memory database for unit tests and previews.
    public static func inMemory() throws -> ChiffresDatabase {
        try ChiffresDatabase(path: ":memory:")
    }

    private func seedDefaultsIfNeeded() throws {
        try dbQueue.write { db in
            if try BusinessProfile.fetchCount(db) == 0 {
                let profile = BusinessProfile(
                    defaultEstimateLayoutId: DefaultLayouts.devisId,
                    defaultInvoiceLayoutId: DefaultLayouts.factureId
                )
                try profile.insert(db)
            }

            if try CurrencyRecord.fetchCount(db) == 0 {
                try CurrencyRecord(code: "CHF", symbol: "CHF", exchangeRateToCHF: 1, isDefault: true).insert(db)
                try CurrencyRecord(code: "EUR", symbol: "€", exchangeRateToCHF: Decimal(string: "0.95") ?? 0.95, isDefault: false).insert(db)
            }

            if try LayoutTemplate.fetchCount(db) == 0 {
                for layout in DefaultLayouts.seedTemplates() {
                    try layout.insert(db)
                }
            }

            if try ExpenseCategory.fetchCount(db) == 0 {
                for cat in ExpenseCategory.defaultCategories() {
                    try cat.insert(db)
                }
            }

            if try VoucherLayout.fetchCount(db) == 0 {
                for vLayout in DefaultVoucherLayouts.seedTemplates() {
                    try vLayout.insert(db)
                }
            }
        }
    }

    public func backup(to destinationURL: URL) throws {
        let destQueue = try DatabaseQueue(path: destinationURL.path)
        try dbQueue.backup(to: destQueue)
    }

    /// Registers a callback invoked after every committed write transaction on this database.
    /// Used by macOS to notify iCloud Drive (`NSFileCoordinator`) after any local edit.
    public func observeCommits(_ handler: @escaping @Sendable () -> Void) {
        guard !isReadOnly else { return }
        let observer = CommitTransactionObserver(onCommit: handler)
        dbQueue.add(transactionObserver: observer, extent: .databaseLifetime)
    }

    // MARK: - Migrations

    public static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()

        migrator.registerMigration("v1_initial") { db in
            // 1. Business Profile
            try db.create(table: "business_profile") { t in
                t.column("id", .text).primaryKey()
                t.column("firstName", .text).notNull().defaults(to: "")
                t.column("lastName", .text).notNull().defaults(to: "")
                t.column("organization", .text).notNull().defaults(to: "")
                t.column("address", .text).notNull().defaults(to: "")
                t.column("zip", .text).notNull().defaults(to: "")
                t.column("city", .text).notNull().defaults(to: "")
                t.column("state", .text).notNull().defaults(to: "")
                t.column("countryCode", .text).notNull().defaults(to: "CH")
                t.column("email", .text).notNull().defaults(to: "")
                t.column("phone", .text).notNull().defaults(to: "")
                t.column("website", .text).notNull().defaults(to: "")
                t.column("bankName", .text).notNull().defaults(to: "")
                t.column("iban", .text).notNull().defaults(to: "")
                t.column("bic", .text).notNull().defaults(to: "")
                t.column("vatNumber", .text).notNull().defaults(to: "")
                t.column("vatEnabledByDefault", .boolean).notNull().defaults(to: false)
                t.column("defaultVatRate", .text).notNull().defaults(to: "8.1")
                t.column("defaultCurrencyCode", .text).notNull().defaults(to: "CHF")
                t.column("defaultPaymentDays", .integer).notNull().defaults(to: 30)
                t.column("defaultHourlyRate", .text).notNull().defaults(to: "120")
                t.column("defaultEstimateLayoutId", .text)
                t.column("defaultInvoiceLayoutId", .text)
                t.column("nextEstimateNumber", .integer).notNull().defaults(to: 1)
                t.column("nextInvoiceNumber", .integer).notNull().defaults(to: 1)
                t.column("numberPadding", .integer).notNull().defaults(to: 5)
                t.column("logoAssetRelPath", .text)
                t.column("signatureAssetRelPath", .text)
                t.column("pdfExportPattern", .text).notNull().defaults(to: "{YYYY}_{MM}_{ProjectOrClient}.pdf")
                t.column("externalId", .text)
            }

            // 2. Currencies
            try db.create(table: "currencies") { t in
                t.column("code", .text).primaryKey()
                t.column("symbol", .text).notNull()
                t.column("exchangeRateToCHF", .text).notNull().defaults(to: "1")
                t.column("isDefault", .boolean).notNull().defaults(to: false)
                t.column("externalId", .text)
            }

            // 3. Payment Methods
            try db.create(table: "payment_methods") { t in
                t.column("id", .text).primaryKey()
                t.column("name", .text).notNull()
                t.column("bankName", .text).notNull().defaults(to: "")
                t.column("iban", .text).notNull().defaults(to: "")
                t.column("bic", .text).notNull().defaults(to: "")
                t.column("instructions", .text).notNull().defaults(to: "")
                t.column("isDefault", .boolean).notNull().defaults(to: false)
                t.column("externalId", .text)
            }

            // 4. Layouts
            try db.create(table: "layouts") { t in
                t.column("id", .text).primaryKey()
                t.column("name", .text).notNull()
                t.column("documentKind", .text).notNull()
                t.column("isDefault", .boolean).notNull().defaults(to: false)
                t.column("archived", .boolean).notNull().defaults(to: false)
                t.column("configJson", .text).notNull()
                t.column("createdAt", .datetime).notNull()
                t.column("updatedAt", .datetime).notNull()
                t.column("externalId", .text)
            }

            // 5. Clients
            try db.create(table: "clients") { t in
                t.column("id", .text).primaryKey()
                t.column("clientNumber", .text).notNull().defaults(to: "")
                t.column("organization", .text).notNull().defaults(to: "")
                t.column("firstName", .text).notNull().defaults(to: "")
                t.column("lastName", .text).notNull().defaults(to: "")
                t.column("salutation", .text).notNull().defaults(to: "")
                t.column("title", .text).notNull().defaults(to: "")
                t.column("address", .text).notNull().defaults(to: "")
                t.column("zip", .text).notNull().defaults(to: "")
                t.column("city", .text).notNull().defaults(to: "")
                t.column("countryCode", .text).notNull().defaults(to: "CH")
                t.column("email", .text).notNull().defaults(to: "")
                t.column("phone", .text).notNull().defaults(to: "")
                t.column("defaultCurrencyCode", .text).notNull().defaults(to: "CHF")
                t.column("defaultLanguage", .text).notNull().defaults(to: "fr")
                t.column("defaultPaymentDays", .integer).notNull().defaults(to: 30)
                t.column("defaultHourlyRate", .text)
                t.column("defaultPaymentMethodId", .text)
                t.column("defaultEstimateLayoutId", .text)
                t.column("defaultInvoiceLayoutId", .text)
                t.column("clientGroup", .text).notNull().defaults(to: "National")
                t.column("notes", .text).notNull().defaults(to: "")
                t.column("archived", .boolean).notNull().defaults(to: false)
                t.column("createdAt", .datetime).notNull()
                t.column("updatedAt", .datetime).notNull()
                t.column("externalSource", .text)
                t.column("externalId", .text).unique()
                t.column("externalHash", .text)
                t.column("locallyModified", .boolean).notNull().defaults(to: false)
            }

            // 6. Projects
            try db.create(table: "projects") { t in
                t.column("id", .text).primaryKey()
                t.column("clientId", .text).notNull().references("clients", onDelete: .cascade)
                t.column("name", .text).notNull()
                t.column("notes", .text).notNull().defaults(to: "")
                t.column("defaultCurrencyCode", .text)
                t.column("defaultHourlyRate", .text)
                t.column("archived", .boolean).notNull().defaults(to: false)
                t.column("createdAt", .datetime).notNull()
                t.column("updatedAt", .datetime).notNull()
                t.column("externalSource", .text)
                t.column("externalId", .text).unique()
                t.column("externalHash", .text)
                t.column("locallyModified", .boolean).notNull().defaults(to: false)
            }
            try db.create(index: "idx_projects_client", on: "projects", columns: ["clientId"])

            // 7. Catalog Items
            try db.create(table: "catalog_items") { t in
                t.column("id", .text).primaryKey()
                t.column("title", .text).notNull()
                t.column("notes", .text).notNull().defaults(to: "")
                t.column("quantity", .text).notNull().defaults(to: "1")
                t.column("unit", .text).notNull().defaults(to: "")
                t.column("unitPrice", .text).notNull().defaults(to: "0")
                t.column("currencyCode", .text).notNull().defaults(to: "CHF")
                t.column("archived", .boolean).notNull().defaults(to: false)
                t.column("createdAt", .datetime).notNull()
                t.column("externalSource", .text)
                t.column("externalId", .text).unique()
                t.column("externalHash", .text)
                t.column("locallyModified", .boolean).notNull().defaults(to: false)
            }

            // 8. Documents (Estimates & Invoices)
            try db.create(table: "documents") { t in
                t.column("id", .text).primaryKey()
                t.column("kind", .text).notNull()
                t.column("number", .text).notNull().defaults(to: "")
                t.column("title", .text).notNull().defaults(to: "")
                t.column("notes", .text).notNull().defaults(to: "")
                t.column("status", .text).notNull().defaults(to: "draft")
                t.column("isLocked", .boolean).notNull().defaults(to: false)
                t.column("clientId", .text).references("clients", onDelete: .setNull)
                t.column("projectId", .text).references("projects", onDelete: .setNull)
                t.column("layoutId", .text).references("layouts", onDelete: .setNull)
                t.column("paymentMethodId", .text).references("payment_methods", onDelete: .setNull)
                t.column("sourceEstimateId", .text).references("documents", onDelete: .setNull)
                t.column("billingFraction", .text)
                t.column("issueDate", .datetime).notNull()
                t.column("sentDate", .datetime)
                t.column("dueDate", .datetime)
                t.column("paymentDays", .integer).notNull().defaults(to: 30)
                t.column("currencyCode", .text).notNull().defaults(to: "CHF")
                t.column("exchangeRateToCHF", .text).notNull().defaults(to: "1")
                t.column("vatEnabled", .boolean).notNull().defaults(to: false)
                t.column("vatRate", .text).notNull().defaults(to: "8.1")
                t.column("documentDiscountPercent", .text).notNull().defaults(to: "0")
                t.column("language", .text).notNull().defaults(to: "fr")
                t.column("frozenPdfRelPath", .text)
                t.column("cachedSubtotal", .text).notNull().defaults(to: "0")
                t.column("cachedDiscount", .text).notNull().defaults(to: "0")
                t.column("cachedTax", .text).notNull().defaults(to: "0")
                t.column("cachedTotal", .text).notNull().defaults(to: "0")
                t.column("cachedPaid", .text).notNull().defaults(to: "0")
                t.column("cachedBalance", .text).notNull().defaults(to: "0")
                t.column("archived", .boolean).notNull().defaults(to: false)
                t.column("createdAt", .datetime).notNull()
                t.column("updatedAt", .datetime).notNull()
                t.column("externalSource", .text)
                t.column("externalId", .text).unique()
                t.column("externalHash", .text)
                t.column("locallyModified", .boolean).notNull().defaults(to: false)
            }
            try db.create(index: "idx_documents_kind_status", on: "documents", columns: ["kind", "status"])
            try db.create(index: "idx_documents_client", on: "documents", columns: ["clientId"])
            try db.create(index: "idx_documents_project", on: "documents", columns: ["projectId"])
            try db.create(index: "idx_documents_issueDate", on: "documents", columns: ["issueDate"])

            // 9. Document Line Items
            try db.create(table: "document_items") { t in
                t.column("id", .text).primaryKey()
                t.column("documentId", .text).notNull().references("documents", onDelete: .cascade)
                t.column("parentItemId", .text).references("document_items", onDelete: .cascade)
                t.column("sortOrder", .integer).notNull().defaults(to: 0)
                t.column("kind", .text).notNull()
                t.column("title", .text).notNull().defaults(to: "")
                t.column("notes", .text).notNull().defaults(to: "")
                t.column("quantity", .text).notNull().defaults(to: "1")
                t.column("unit", .text).notNull().defaults(to: "")
                t.column("durationSeconds", .integer)
                t.column("unitPrice", .text).notNull().defaults(to: "0")
                t.column("discountPercent", .text).notNull().defaults(to: "0")
                t.column("percentage", .text).notNull().defaults(to: "0")
                t.column("percentageMode", .text).notNull().defaults(to: "subtract")
                t.column("percentageScope", .text).notNull().defaults(to: "preceding_section")
                t.column("isOptional", .boolean).notNull().defaults(to: false)
                t.column("createdAt", .datetime).notNull()
                t.column("externalSource", .text)
                t.column("externalId", .text).unique()
                t.column("externalHash", .text)
            }
            try db.create(index: "idx_doc_items_doc", on: "document_items", columns: ["documentId", "sortOrder"])

            // 10. Payments
            try db.create(table: "payments") { t in
                t.column("id", .text).primaryKey()
                t.column("documentId", .text).notNull().references("documents", onDelete: .cascade)
                t.column("paymentDate", .datetime).notNull()
                t.column("amount", .text).notNull()
                t.column("currencyCode", .text).notNull().defaults(to: "CHF")
                t.column("exchangeRateToCHF", .text).notNull().defaults(to: "1")
                t.column("paymentMethodName", .text).notNull().defaults(to: "")
                t.column("reference", .text).notNull().defaults(to: "")
                t.column("notes", .text).notNull().defaults(to: "")
                t.column("createdAt", .datetime).notNull()
                t.column("externalSource", .text)
                t.column("externalId", .text).unique()
                t.column("externalHash", .text)
                t.column("locallyModified", .boolean).notNull().defaults(to: false)
            }
            try db.create(index: "idx_payments_doc", on: "payments", columns: ["documentId"])
            try db.create(index: "idx_payments_date", on: "payments", columns: ["paymentDate"])

            // 11. Audit Logs
            try db.create(table: "document_audit_logs") { t in
                t.column("id", .text).primaryKey()
                t.column("documentId", .text).references("documents", onDelete: .setNull)
                t.column("documentNumber", .text).notNull().defaults(to: "")
                t.column("timestamp", .datetime).notNull()
                t.column("action", .text).notNull()
                t.column("details", .text).notNull().defaults(to: "")
                t.column("externalId", .text).unique()
            }

            // 12. Historical Follow-Ups (preserved from GrandTotal)
            try db.create(table: "historical_follow_ups") { t in
                t.column("id", .text).primaryKey()
                t.column("documentId", .text).references("documents", onDelete: .setNull)
                t.column("number", .text).notNull().defaults(to: "")
                t.column("kindName", .text).notNull().defaults(to: "Rappel")
                t.column("sentDate", .datetime)
                t.column("dueDate", .datetime)
                t.column("frozenPdfRelPath", .text)
                t.column("externalId", .text).unique()
            }

            // 13. Recurring Templates
            try db.create(table: "recurring_templates") { t in
                t.column("id", .text).primaryKey()
                t.column("name", .text).notNull()
                t.column("invoiceTitle", .text).notNull().defaults(to: "")
                t.column("clientId", .text).notNull().references("clients", onDelete: .cascade)
                t.column("projectId", .text).references("projects", onDelete: .setNull)
                t.column("layoutId", .text).references("layouts", onDelete: .setNull)
                t.column("paymentMethodId", .text).references("payment_methods", onDelete: .setNull)
                t.column("currencyCode", .text).notNull().defaults(to: "CHF")
                t.column("language", .text).notNull().defaults(to: "fr")
                t.column("interval", .text).notNull().defaults(to: "yearly")
                t.column("nextDueDate", .datetime).notNull()
                t.column("lastGeneratedAt", .datetime)
                t.column("paymentDays", .integer).notNull().defaults(to: 30)
                t.column("isActive", .boolean).notNull().defaults(to: true)
                t.column("itemsJson", .text).notNull().defaults(to: "[]")
                t.column("notes", .text).notNull().defaults(to: "")
                t.column("createdAt", .datetime).notNull()
                t.column("updatedAt", .datetime).notNull()
            }

            // 14. Time Entries
            try db.create(table: "time_entries") { t in
                t.column("id", .text).primaryKey()
                t.column("clientId", .text).notNull().references("clients", onDelete: .cascade)
                t.column("projectId", .text).references("projects", onDelete: .setNull)
                t.column("workDate", .datetime).notNull()
                t.column("durationSeconds", .integer).notNull()
                t.column("hourlyRate", .text).notNull().defaults(to: "120")
                t.column("description", .text).notNull().defaults(to: "")
                t.column("billedDocumentId", .text).references("documents", onDelete: .setNull)
                t.column("billedDocumentItemId", .text).references("document_items", onDelete: .setNull)
                t.column("createdAt", .datetime).notNull()
                t.column("updatedAt", .datetime).notNull()
            }
            try db.create(index: "idx_time_entries_client", on: "time_entries", columns: ["clientId", "workDate"])
            try db.create(index: "idx_time_entries_billed", on: "time_entries", columns: ["billedDocumentId"])

            // 15. Expense Categories & Expenses
            try db.create(table: "expense_categories") { t in
                t.column("id", .text).primaryKey()
                t.column("name", .text).notNull()
                t.column("sortOrder", .integer).notNull().defaults(to: 0)
                t.column("colorHex", .text).notNull().defaults(to: "#5E6AD2")
                t.column("archived", .boolean).notNull().defaults(to: false)
            }

            try db.create(table: "expenses") { t in
                t.column("id", .text).primaryKey()
                t.column("expenseDate", .datetime).notNull()
                t.column("label", .text).notNull()
                t.column("categoryId", .text).notNull().references("expense_categories", onDelete: .restrict)
                t.column("amountCHF", .text).notNull()
                t.column("notes", .text).notNull().defaults(to: "")
                t.column("createdAt", .datetime).notNull()
                t.column("updatedAt", .datetime).notNull()
            }
            try db.create(index: "idx_expenses_date", on: "expenses", columns: ["expenseDate"])
        }

        migrator.registerMigration("v2_swiss_chf_rounding") { db in
            // Recalculate all existing documents with exact unrounded Group summing + Swiss 0.05 CHF rounding,
            // fixing migrated paid invoices that previously had 0.01-0.04 CHF residual rounding balances.
            let docs = try Document.fetchAll(db)
            for var doc in docs {
                let items = try DocumentItem
                    .filter(Column("documentId") == doc.id)
                    .order(Column("sortOrder").asc)
                    .fetchAll(db)
                let payments = try Payment
                    .filter(Column("documentId") == doc.id)
                    .fetchAll(db)

                let calc = PricingEngine.calculate(
                    items: items,
                    documentDiscountPercent: doc.documentDiscountPercentDecimal,
                    vatEnabled: doc.vatEnabled,
                    vatRate: doc.vatRateDecimal,
                    roundToFiveCentimes: PricingEngine.shouldRoundToFiveCentimes(currencyCode: doc.currencyCode)
                )
                let paid = payments.reduce(Decimal.zero) { $0 + $1.amountDecimal }.rounded(scale: 2)
                let balance = max(Decimal.zero, (calc.grandTotal - paid).rounded(scale: 2))

                doc.cachedSubtotal = calc.subtotalBeforeDocDiscount.exactString
                doc.cachedDiscount = calc.documentDiscountAmount.exactString
                doc.cachedTax = calc.vatAmount.exactString
                doc.cachedTotal = calc.grandTotal.exactString
                doc.cachedPaid = paid.exactString
                doc.cachedBalance = balance.exactString

                if doc.kind == .invoice && doc.status != .cancelled && doc.status != .draft {
                    if !payments.isEmpty && (calc.grandTotal == 0 || balance <= Decimal(string: "0.01")!) {
                        doc.status = .paid
                        doc.isLocked = true
                    } else if paid > 0 {
                        doc.status = .partiallyPaid
                        doc.isLocked = true
                    }
                }
                try doc.save(db)
            }
        }

        migrator.registerMigration("v3_vouchers") { db in
            // 1. Extend business_profile with voucher & Stripe sync configuration
            try db.alter(table: "business_profile") { t in
                t.add(column: "includeVouchersInAccounting", .boolean).notNull().defaults(to: false)
                t.add(column: "voucherCodePrefix", .text).notNull().defaults(to: "BC")
                t.add(column: "nextVoucherNumber", .integer).notNull().defaults(to: 1)
                t.add(column: "defaultVoucherValidityMonths", .integer).notNull().defaults(to: 12)
                t.add(column: "defaultVoucherLayoutId", .text).defaults(to: DefaultVoucherLayouts.a5LandscapeId)
                t.add(column: "stripeAutoSyncOnLaunch", .boolean).notNull().defaults(to: false)
                t.add(column: "stripeLastSyncTimestamp", .integer)
            }

            // 2. Voucher Layouts table
            try db.create(table: "voucher_layouts") { t in
                t.column("id", .text).primaryKey()
                t.column("name", .text).notNull()
                t.column("isDefault", .boolean).notNull().defaults(to: false)
                t.column("archived", .boolean).notNull().defaults(to: false)
                t.column("configJson", .text).notNull()
                t.column("createdAt", .datetime).notNull()
                t.column("updatedAt", .datetime).notNull()
            }

            // Seed default voucher layouts for existing databases
            for vLayout in DefaultVoucherLayouts.seedTemplates() {
                try vLayout.insert(db)
            }

            // 3. Vouchers table
            try db.create(table: "vouchers") { t in
                t.column("id", .text).primaryKey()
                t.column("code", .text).notNull().defaults(to: "")
                t.column("source", .text).notNull().defaults(to: "manual")
                t.column("status", .text).notNull().defaults(to: "issued")
                t.column("voucherType", .text).notNull().defaults(to: "amount")
                t.column("deliveryType", .text).notNull().defaults(to: "print-at-home")
                t.column("buyerName", .text).notNull().defaults(to: "")
                t.column("buyerEmail", .text).notNull().defaults(to: "")
                t.column("recipientName", .text).notNull().defaults(to: "")
                t.column("serviceId", .text).notNull().defaults(to: "")
                t.column("serviceName", .text).notNull().defaults(to: "")
                t.column("serviceOriginalPriceCHF", .text)
                t.column("serviceVoucherPriceCHF", .text)
                t.column("voucherValueCHF", .text).notNull().defaults(to: "0")
                t.column("shippingFeeCHF", .text).notNull().defaults(to: "0")
                t.column("amountPaidCHF", .text).notNull().defaults(to: "0")
                t.column("metadataOriginalAmountCHF", .text)
                t.column("hasAmountDiscrepancy", .boolean).notNull().defaults(to: false)
                t.column("isPaid", .boolean).notNull().defaults(to: true)
                t.column("currencyCode", .text).notNull().defaults(to: "CHF")
                t.column("purchaseDate", .datetime).notNull()
                t.column("validUntil", .datetime)
                t.column("redeemedAt", .datetime)
                t.column("redemptionNotes", .text).notNull().defaults(to: "")
                t.column("layoutId", .text).references("voucher_layouts", onDelete: .setNull)
                t.column("language", .text).notNull().defaults(to: "fr")
                t.column("notes", .text).notNull().defaults(to: "")
                t.column("stripePaymentIntentId", .text).unique()
                t.column("stripeDescription", .text).notNull().defaults(to: "")
                t.column("stripeSyncedAt", .datetime)
                t.column("archived", .boolean).notNull().defaults(to: false)
                t.column("createdAt", .datetime).notNull()
                t.column("updatedAt", .datetime).notNull()
            }
            try db.create(index: "idx_vouchers_status", on: "vouchers", columns: ["status"])
            try db.create(index: "idx_vouchers_purchaseDate", on: "vouchers", columns: ["purchaseDate"])
        }

        migrator.registerMigration("v4_modern_voucher_card") { db in
            let legacyNoteFR = "Ce bon cadeau est valable sur rendez-vous. Merci de le présenter lors de votre visite."
            let legacyNoteEN = "This gift voucher is redeemable by appointment. Please present it during your visit."
            let legacyNoteDE = "Dieser Gutschein ist nach Terminvereinbarung einlösbar. Bitte bringen Sie ihn zu Ihrem Termin mit."

            let idsToUpgrade = [DefaultVoucherLayouts.a5LandscapeId, DefaultVoucherLayouts.a4PrintableId]
            for layoutId in idsToUpgrade {
                guard var layout = try VoucherLayout.fetchOne(db, key: layoutId) else { continue }
                var cfg = layout.config
                cfg.backgroundColorHex = "#0A1926"
                cfg.accentColorHex = "#2A4A5E"
                cfg.textColorHex = "#FFFFFF"
                cfg.mutedColorHex = "#8FA3B3"
                cfg.borderStyle = .none
                cfg.marginMm = (layoutId == DefaultVoucherLayouts.a4PrintableId) ? 16 : 8
                cfg.fontFamily = "Georgia"
                cfg.titleFontSizePt = (layoutId == DefaultVoucherLayouts.a4PrintableId) ? 32 : 34
                cfg.bodyFontSizePt = 11
                cfg.logoSizeMm = 22
                cfg.renderLogoInLightColor = true
                cfg.showBuyer = false
                if cfg.footerNoteFR == legacyNoteFR { cfg.footerNoteFR = "" }
                if cfg.footerNoteEN == legacyNoteEN { cfg.footerNoteEN = "" }
                if cfg.footerNoteDE == legacyNoteDE { cfg.footerNoteDE = "" }
                layout.config = cfg
                layout.updatedAt = Date()
                try layout.update(db)
            }
        }

        migrator.registerMigration("v5_time_entry_start") { db in
            try db.alter(table: "time_entries") { t in
                t.add(column: "startMinutes", .integer)
            }
        }

        migrator.registerMigration("v6_expense_receipts_and_inbox") { db in
            try db.alter(table: "expenses") { t in
                t.add(column: "status", .text).notNull().defaults(to: ExpenseStatus.complete.rawValue)
                t.add(column: "originalAmount", .text)
                t.add(column: "originalCurrency", .text)
            }

            try db.create(table: "expense_attachments") { t in
                t.column("id", .text).primaryKey()
                t.column("expenseId", .text).notNull().references("expenses", onDelete: .cascade)
                t.column("relativePath", .text).notNull()
                t.column("originalFilename", .text).notNull().defaults(to: "")
                t.column("mimeType", .text).notNull().defaults(to: "application/pdf")
                t.column("fileSizeBytes", .integer).notNull().defaults(to: 0)
                t.column("createdAt", .datetime).notNull()
            }
            try db.create(index: "idx_expense_attachments_expense", on: "expense_attachments", columns: ["expenseId"])

            try db.create(table: "applied_inbox_events") { t in
                t.column("eventId", .text).primaryKey()
                t.column("kind", .text).notNull()
                t.column("deviceName", .text).notNull().defaults(to: "")
                t.column("appliedAt", .datetime).notNull()
            }
        }

        migrator.registerMigration("v7_voucher_client_link") { db in
            try db.alter(table: "vouchers") { t in
                t.add(column: "clientId", .text).references("clients", onDelete: .setNull)
            }
            try db.create(index: "idx_vouchers_clientId", on: "vouchers", columns: ["clientId"])
        }

        migrator.registerMigration("v8_document_recurring_link") { db in
            try db.alter(table: "documents") { t in
                t.add(column: "recurringTemplateId", .text).references("recurring_templates", onDelete: .setNull)
            }
            try db.create(index: "idx_documents_recurringTemplateId", on: "documents", columns: ["recurringTemplateId"])
        }

        migrator.registerMigration("v9_repair_dangling_defaults") { db in
            try db.execute(sql: """
                UPDATE business_profile
                SET defaultEstimateLayoutId = (
                    SELECT id FROM layouts
                    WHERE archived = 0 AND documentKind = 'estimate'
                    ORDER BY isDefault DESC, name ASC
                    LIMIT 1
                )
                WHERE defaultEstimateLayoutId IS NOT NULL
                  AND defaultEstimateLayoutId NOT IN (SELECT id FROM layouts)
            """)
            try db.execute(sql: """
                UPDATE business_profile
                SET defaultInvoiceLayoutId = (
                    SELECT id FROM layouts
                    WHERE archived = 0 AND documentKind = 'invoice'
                    ORDER BY isDefault DESC, name ASC
                    LIMIT 1
                )
                WHERE defaultInvoiceLayoutId IS NOT NULL
                  AND defaultInvoiceLayoutId NOT IN (SELECT id FROM layouts)
            """)
            try db.execute(sql: """
                UPDATE business_profile
                SET defaultVoucherLayoutId = (
                    SELECT id FROM voucher_layouts
                    WHERE archived = 0
                    ORDER BY isDefault DESC, name ASC
                    LIMIT 1
                )
                WHERE defaultVoucherLayoutId IS NOT NULL
                  AND defaultVoucherLayoutId NOT IN (SELECT id FROM voucher_layouts)
            """)
            try db.execute(sql: """
                UPDATE clients
                SET defaultEstimateLayoutId = NULL
                WHERE defaultEstimateLayoutId IS NOT NULL
                  AND defaultEstimateLayoutId NOT IN (SELECT id FROM layouts)
            """)
            try db.execute(sql: """
                UPDATE clients
                SET defaultInvoiceLayoutId = NULL
                WHERE defaultInvoiceLayoutId IS NOT NULL
                  AND defaultInvoiceLayoutId NOT IN (SELECT id FROM layouts)
            """)
            try db.execute(sql: """
                UPDATE clients
                SET defaultPaymentMethodId = NULL
                WHERE defaultPaymentMethodId IS NOT NULL
                  AND defaultPaymentMethodId NOT IN (SELECT id FROM payment_methods)
            """)
        }

        migrator.registerMigration("v10_normalize_item_rich_html") { db in
            let itemRows = try Row.fetchAll(
                db,
                sql: "SELECT id, notes FROM document_items WHERE notes LIKE '%<%' OR notes LIKE '%&%'"
            )
            for row in itemRows {
                let id: String = row["id"]
                let raw: String = row["notes"]
                let clean = InlineMarkup.normalize(raw)
                if clean != raw {
                    try db.execute(
                        sql: "UPDATE document_items SET notes = ? WHERE id = ?",
                        arguments: [clean, id]
                    )
                }
            }

            let catalogRows = try Row.fetchAll(
                db,
                sql: "SELECT id, notes FROM catalog_items WHERE notes LIKE '%<%' OR notes LIKE '%&%'"
            )
            for row in catalogRows {
                let id: String = row["id"]
                let raw: String = row["notes"]
                let clean = InlineMarkup.normalize(raw)
                if clean != raw {
                    try db.execute(
                        sql: "UPDATE catalog_items SET notes = ? WHERE id = ?",
                        arguments: [clean, id]
                    )
                }
            }
        }

        migrator.registerMigration("v11_normalize_recurring_item_html") { db in
            let rows = try Row.fetchAll(db, sql: "SELECT id, itemsJson FROM recurring_templates")
            let decoder = JSONDecoder()
            let encoder = JSONEncoder()
            for row in rows {
                let id: String = row["id"]
                let rawJson: String = row["itemsJson"]
                guard let data = rawJson.data(using: .utf8),
                      var drafts = try? decoder.decode([RecurringItemDraft].self, from: data)
                else { continue }
                var changed = false
                for idx in drafts.indices {
                    let clean = InlineMarkup.normalize(drafts[idx].notes)
                    if clean != drafts[idx].notes {
                        drafts[idx].notes = clean
                        changed = true
                    }
                }
                if changed,
                   let updatedData = try? encoder.encode(drafts),
                   let updatedJson = String(data: updatedData, encoding: .utf8) {
                    try db.execute(
                        sql: "UPDATE recurring_templates SET itemsJson = ? WHERE id = ?",
                        arguments: [updatedJson, id]
                    )
                }
            }
        }

        return migrator
    }
}

private final class CommitTransactionObserver: TransactionObserver, @unchecked Sendable {
    private let onCommit: @Sendable () -> Void

    init(onCommit: @escaping @Sendable () -> Void) {
        self.onCommit = onCommit
    }

    func observes(eventsOfKind eventKind: DatabaseEventKind) -> Bool { true }
    func databaseDidChange(with event: DatabaseEvent) {}
    func databaseDidCommit(_ db: Database) { onCommit() }
    func databaseDidRollback(_ db: Database) {}
}

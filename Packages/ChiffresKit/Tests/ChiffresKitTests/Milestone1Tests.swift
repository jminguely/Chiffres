import Foundation
import Testing
@testable import ChiffresCore
@testable import ChiffresMigration

@Suite("Milestone 1 — Core, Package & GrandTotal Migration")
struct Milestone1Tests {

    @Test("PricingEngine computes grouped hours, subtotals, dynamic percentage discount, and VAT")
    func pricingEngineFullParity() {
        let docId = "doc-1"
        let groupId = "grp-1"

        let items: [DocumentItem] = [
            DocumentItem(id: groupId, documentId: docId, sortOrder: 0, kind: .group, title: "Développement web", unitPrice: 120),
            DocumentItem(id: "c1", documentId: docId, parentItemId: groupId, sortOrder: 0, kind: .cost, title: "Dev", notes: "- 29.05.26 - Fix", quantity: 2, unit: "h", durationSeconds: 7200, unitPrice: 120),
            DocumentItem(id: "c2", documentId: docId, parentItemId: groupId, sortOrder: 1, kind: .cost, title: "Dev", notes: "- 28.06.26 - Pagination", quantity: Decimal(string: "3.0")!, unit: "h", durationSeconds: 10800, unitPrice: 120),
            DocumentItem(id: "c3", documentId: docId, sortOrder: 1, kind: .cost, title: "Workshop", quantity: 1, unitPrice: 400),
            DocumentItem(id: "sub1", documentId: docId, sortOrder: 2, kind: .subtotal, title: "Sous-total"),
            DocumentItem(id: "dyn1", documentId: docId, sortOrder: 3, kind: .dynamicCost, title: "Rabais culturel (-40%)", quantity: 40, unit: "%", percentage: 40, percentageMode: .subtract, percentageScope: .precedingSection)
        ]

        let calc = PricingEngine.calculate(items: items, vatEnabled: false, vatRate: Decimal(string: "8.1")!)
        #expect(calc.lineAmountsById[groupId] == 600)
        #expect(calc.lineAmountsById["sub1"] == 1000)
        #expect(calc.lineAmountsById["dyn1"] == -400)
        #expect(calc.grandTotal == 600)
        #expect(SwissFormat.quantity(5, unit: "h", durationSeconds: 18000) == "05:00 h")
        #expect(SwissFormat.amount(Decimal(string: "7344")!, currency: "CHF") == "CHF 7'344.00")

        let calcVat = PricingEngine.calculate(items: items, vatEnabled: true, vatRate: Decimal(string: "8.1")!)
        #expect(calcVat.vatAmount == Decimal(string: "48.6")!)
        #expect(calcVat.grandTotal == Decimal(string: "648.6")!)
    }

    @Test("Portable .chiffres package uses DELETE journal mode and creates daily backup")
    func portablePackageAndBackup() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("TestBiz-\(UUID().uuidString).chiffres", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let pkg = try ChiffresPackage(rootURL: tempRoot)
        defer { pkg.releaseLock() }

        let journalMode = try pkg.database.dbQueue.read { db in
            try String.fetchOne(db, sql: "PRAGMA journal_mode")
        }
        #expect(journalMode?.lowercased() == "delete")
        #expect(FileManager.default.fileExists(atPath: pkg.manifestURL.path))

        let backups = try FileManager.default.contentsOfDirectory(at: pkg.backupsURL, includingPropertiesForKeys: nil)
        #expect(backups.contains(where: { $0.pathExtension == "sqlite" }))
    }

    @Test("Document lifecycle: draft, soft-lock, unlock audit, estimate deposit conversion, and partial/full payment")
    func documentLifecycleAndConversion() throws {
        let db = try ChiffresDatabase.inMemory()
        let store = ChiffresStore(database: db)

        let client = Client(organization: "Atelier Helvetia Sàrl", city: "Lausanne")
        try store.saveClient(client)
        let project = Project(clientId: client.id, name: "Refonte Web")
        try store.saveProject(project)

        let est = try store.createDraftDocument(kind: .estimate, clientId: client.id, projectId: project.id, title: "Refonte")
        #expect(est.number == "00001")

        let item = DocumentItem(documentId: est.id, sortOrder: 0, kind: .cost, title: "Dev", quantity: 10, unit: "h", unitPrice: 120)
        let savedEst = try store.saveDocument(est, items: [item])
        #expect(savedEst.totalDecimal == 1200)

        let locked = try store.markDocumentSent(documentId: est.id)
        #expect(locked.isLocked == true)
        #expect(locked.status == .sent)

        let unlocked = try store.unlockDocument(documentId: est.id, reason: "Adjust scope")
        #expect(unlocked.isLocked == false)
        let logs = try store.fetchAuditLogs(documentId: est.id)
        #expect(logs.count == 2)

        // 50% deposit invoice
        let deposit = try store.convertEstimateToInvoice(estimateId: est.id, fraction: Decimal(string: "0.5")!)
        #expect(deposit.sourceEstimateId == est.id)
        #expect(deposit.totalDecimal == 600)
        #expect(deposit.status == .draft)

        // Partial then full payment
        let (afterPartial, _) = try store.logPayment(documentId: deposit.id, amount: 250)
        #expect(afterPartial.status == .partiallyPaid)
        #expect(afterPartial.balanceDecimal == 350)
        let unlockedPartial = try store.unlockDocument(documentId: deposit.id, reason: "Correct amount")
        #expect(unlockedPartial.isLocked == false)
        let relockedPartial = try store.updateDocumentStatus(documentId: deposit.id, status: .partiallyPaid)
        #expect(relockedPartial.isLocked == true)

        let (afterFull, _) = try store.logPayment(documentId: deposit.id, amount: 350)
        #expect(afterFull.status == .paid)
        #expect(afterFull.balanceDecimal == 0)
    }

    @Test("Manual time log converts selected sessions into a grouped hourly invoice line without double-billing")
    func timeLogBillingWorkflow() throws {
        let db = try ChiffresDatabase.inMemory()
        let store = ChiffresStore(database: db)

        let client = Client(organization: "ScreenForm Sàrl")
        try store.saveClient(client)
        let project = Project(clientId: client.id, name: "Maintenance")
        try store.saveProject(project)

        let d1 = SwissFormat.parseISODay("2026-05-29")!
        let d2 = SwissFormat.parseISODay("2026-06-28")!
        let e1 = TimeEntry(clientId: client.id, projectId: project.id, workDate: d1, durationSeconds: 5400, hourlyRate: 120, description: "Bugs et petites modifications")
        let e2 = TimeEntry(clientId: client.id, projectId: project.id, workDate: d2, durationSeconds: 3600, hourlyRate: 120, description: "Pagination Agenda")
        try store.saveTimeEntry(e1)
        try store.saveTimeEntry(e2)

        let inv = try store.billTimeEntries(entryIds: [e1.id, e2.id], groupTitle: "Développement web", invoiceTitle: "Maintenance 2026")
        #expect(inv.totalDecimal == 300) // 2.5h * 120 = 300
        let invItems = try store.fetchItems(documentId: inv.id)
        let group = try #require(invItems.first(where: { $0.kind == .group }))
        let children = invItems.filter { $0.parentItemId == group.id }
        #expect(children.count == 2)
        #expect(children.map(\.notes).joined(separator: "\n").contains("- 29.05.26 - Bugs et petites modifications"))
        #expect(children.map(\.notes).joined(separator: "\n").contains("- 28.06.26 - Pagination Agenda"))

        let remainingUnbilled = try store.fetchTimeEntries(unbilledOnly: true)
        #expect(remainingUnbilled.isEmpty)
    }

    @Test("Expenses CSV import and cash-basis Grand Livre with EUR->CHF conversion")
    func grandLivreCashBasis() throws {
        let db = try ChiffresDatabase.inMemory()
        let store = ChiffresStore(database: db)

        let client = Client(organization: "EU Client", defaultCurrencyCode: "EUR")
        try store.saveClient(client)

        var inv = try store.createDraftDocument(kind: .invoice, clientId: client.id, title: "Web Dev")
        inv.currencyCode = "EUR"
        inv.exchangeRateToCHF = "0.95"
        let item = DocumentItem(documentId: inv.id, sortOrder: 0, kind: .cost, title: "Sprint", quantity: 1, unitPrice: 1000)
        _ = try store.saveDocument(inv, items: [item])
        _ = try store.logPayment(
            documentId: inv.id,
            amount: 1000,
            paymentDate: SwissFormat.parseISODay("2026-03-15")!
        )

        let cats = try store.fetchExpenseCategories()
        let csv = """
        Date;Label;Category;Amount;Notes
        2026-02-10;Infomaniak Hosting;Software & Hosting;150.00;Annual
        2026-04-01;CFF Half-Fare;Transport & Travel (CFF);190.00;
        """
        let parsed = GrandLivreEngine.parseExpensesCSV(csv, existingCategories: cats, defaultCategoryId: "cat-other")
        #expect(parsed.count == 2)
        for e in parsed { try store.saveExpense(e) }

        let report = try GrandLivreEngine.generateReport(store: store, year: 2026)
        #expect(report.totalIncomeCHF == 950)
        #expect(report.totalExpensesCHF == 340)
        #expect(report.netProfitCHF == 610)
        #expect(report.entries.count == 3)
        #expect(report.entries.last?.runningBalanceCHF == 610)
    }

    @Test("Live GrandTotal migration is lossless and idempotent when CHIFFRES_LIVE_GT_PATH is configured")
    func liveGrandTotalMigrationAndIdempotency() throws {
        guard let gtPath = ProcessInfo.processInfo.environment["CHIFFRES_LIVE_GT_PATH"], !gtPath.isEmpty else {
            return
        }
        let gtURL = URL(fileURLWithPath: gtPath)
        guard FileManager.default.fileExists(atPath: gtURL.path) else {
            return
        }

        let tempPkgURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("GTMigTest-\(UUID().uuidString).chiffres", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempPkgURL) }

        let pkg = try ChiffresPackage(rootURL: tempPkgURL)
        defer { pkg.releaseLock() }
        let store = ChiffresStore(package: pkg)

        // 1. Dry-run preview
        let dryRun = try GrandTotalMigrator.preview(from: gtURL, store: store)
        #expect(dryRun.clients.toInsert > 0)
        #expect(dryRun.invoices.toInsert > 0)

        // 2. First full import
        let report1 = try GrandTotalMigrator.apply(from: gtURL, package: pkg, store: store)
        #expect(report1.insertedClients == dryRun.clients.toInsert)
        #expect(report1.insertedEstimates == dryRun.estimates.toInsert)
        #expect(report1.insertedInvoices == dryRun.invoices.toInsert)

        // 3. Second re-import must be 100% idempotent
        let dryRun2 = try GrandTotalMigrator.preview(from: gtURL, store: store)
        #expect(dryRun2.totalNew == 0)
        #expect(dryRun2.totalUpdates == 0)
        #expect(dryRun2.conflicts.isEmpty)

        let report2 = try GrandTotalMigrator.apply(from: gtURL, package: pkg, store: store)
        #expect(report2.insertedClients == 0)
        #expect(report2.insertedInvoices == 0)
        #expect(report2.insertedEstimates == 0)
        #expect(report2.insertedPayments == 0)

        // 4. Local edit protection check
        var editedClient = try #require(try store.fetchClients(includeArchived: true).first)
        editedClient.notes = "Edited in Chiffres"
        try store.saveClient(editedClient, markLocallyModified: true)
        let reloaded = try #require(try store.fetchClient(id: editedClient.id))
        #expect(reloaded.locallyModified == true)

        // 5. Dashboard computation against migrated data
        let dash = try store.computeDashboard(year: Calendar.current.component(.year, from: Date()))
        #expect(dash.monthlySeries.count == 12)
    }

    @Test("GrandTotal migration extracts client phone/address/notes/language, survives missing default layouts, and supports selective import")
    func grandTotalClientFieldsFKGuardAndSelectiveImport() throws {
        let fm = FileManager.default
        let tmpBundle = fm.temporaryDirectory.appendingPathComponent("TestGT-\(UUID().uuidString).grandtotal", isDirectory: true)
        defer { try? fm.removeItem(at: tmpBundle) }

        func writeEntity(kind: String, uuid: String, payload: [String: Any]) throws {
            let dir = tmpBundle.appendingPathComponent("Entities/\(kind)/\(uuid)", isDirectory: true)
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let doc: [String: Any] = ["version": 1, "type": "insert", "payload": payload]
            let data = try JSONSerialization.data(withJSONObject: doc)
            try data.write(to: dir.appendingPathComponent("2026-01-01-10-00-00.000.json"))
        }

        let langUUID = "LANG-EN-1"
        let clientUUID = "CLIENT-1"
        let projectUUID = "PROJ-1"
        let invUUID = "INV-1"

        try writeEntity(kind: "Language", uuid: langUUID, payload: [
            "name": ["value": "English"],
            "languageCode": ["value": "en"]
        ])
        try writeEntity(kind: "Client", uuid: clientUUID, payload: [
            "firstName": ["value": "Claire"],
            "lastName": ["value": "Morel"],
            "organization": ["value": ""],
            "address": ["value": "Rue de Romont 12\r\n2e étage"],
            "zip": ["value": "1700"],
            "city": ["value": "Fribourg"],
            "countryCode": ["value": "CH"],
            "email": ["value": "claire@example.ch"],
            "phoneNumber": ["value": "+41 79 123 45 67"],
            "notes": ["value": "Prefers afternoon slots"],
            "language": ["value": "Language/\(langUUID)"]
        ])
        try writeEntity(kind: "Project", uuid: projectUUID, payload: [
            "name": ["value": "Wellness Series"],
            "contact": ["value": "Client/\(clientUUID)"]
        ])
        try writeEntity(kind: "Invoice", uuid: invUUID, payload: [
            "name": ["value": "2026001"],
            "lead": ["value": "Massage"],
            "contact": ["value": "Client/\(clientUUID)"],
            "parentDocument": ["value": "Project/\(projectUUID)"],
            "layout": ["value": "Layout/MISSING-LAYOUT-UUID"]
        ])

        let db = try ChiffresDatabase.inMemory()
        let store = ChiffresStore(database: db)

        // Delete all seeded default layouts to simulate a customized package where DefaultLayouts.factureId is gone
        try db.dbQueue.write { db in
            _ = try LayoutTemplate.deleteAll(db)
        }

        // 1. Selective import: Clients only
        let clientsOnlyReport = try GrandTotalMigrator.apply(
            from: tmpBundle,
            package: nil,
            store: store,
            includedKinds: [.clients]
        )
        #expect(clientsOnlyReport.insertedClients == 1)
        #expect(clientsOnlyReport.insertedProjects == 0)
        #expect(clientsOnlyReport.insertedInvoices == 0)

        let clients = try store.fetchClients()
        #expect(clients.count == 1)
        let claire = try #require(clients.first)
        #expect(claire.firstName == "Claire")
        #expect(claire.lastName == "Morel")
        #expect(claire.organization == "")
        #expect(claire.address == "Rue de Romont 12\n2e étage")
        #expect(claire.zip == "1700")
        #expect(claire.city == "Fribourg")
        #expect(claire.email == "claire@example.ch")
        #expect(claire.phone == "+41 79 123 45 67")
        #expect(claire.notes == "Prefers afternoon slots")
        #expect(claire.defaultLanguage == .en)
        #expect(try store.fetchProjects().isEmpty)
        #expect(try store.fetchDocuments().isEmpty)

        // 2. Import Invoices even with zero layouts in DB (must NOT fail with SQLite error 19 FK constraint!)
        let invReport = try GrandTotalMigrator.apply(
            from: tmpBundle,
            package: nil,
            store: store,
            includedKinds: [.invoices]
        )
        #expect(invReport.insertedInvoices == 1)
        let inv = try #require(try store.fetchDocuments().first)
        #expect(inv.clientId == claire.id)
        #expect(inv.projectId == nil) // Project was not imported yet -> safely nil instead of FK crash
        #expect(inv.layoutId == nil)  // No layouts exist -> safely nil instead of FK crash
    }

    @Test("Convert invoice to recurring template, auto-link generated invoices, and manually link/unlink historical documents")
    func recurringConversionAndDocumentLinking() throws {
        let db = try ChiffresDatabase.inMemory()
        let store = ChiffresStore(database: db)

        let client = Client(organization: "Atelier Nord", email: "info@nord.ch")
        try store.saveClient(client, markLocallyModified: false)

        // Create an invoice for 2026 with a line item
        let issue2026 = SwissFormat.parseISODay("2026-03-15")!
        var inv2026 = try store.createDraftDocument(kind: .invoice, clientId: client.id)
        inv2026.title = "Hébergement 2026"
        inv2026.issueDate = issue2026
        let line = DocumentItem(
            documentId: inv2026.id,
            sortOrder: 0,
            kind: .cost,
            title: "Serveur annuel 2026",
            quantity: 1,
            unit: "an",
            unitPrice: 240
        )
        _ = try store.saveDocument(inv2026, items: [line])

        // Older 2025 invoice to link manually later
        var inv2025 = try store.createDraftDocument(kind: .invoice, clientId: client.id)
        inv2025.title = "Hébergement 2025"
        inv2025.issueDate = SwissFormat.parseISODay("2025-03-15")!
        _ = try store.saveDocument(inv2025, items: [])

        // 1. Convert 2026 invoice to RecurringTemplate
        let tpl = try store.createRecurringTemplate(fromDocumentId: inv2026.id, interval: .yearly)
        #expect(tpl.clientId == client.id)
        #expect(tpl.invoiceTitle == "Hébergement {YYYY}")
        #expect(tpl.items.count == 1)
        #expect(tpl.items.first?.title == "Serveur annuel {YYYY}")
        #expect(tpl.items.first?.unitPriceDecimal == 240)
        #expect(Calendar.current.component(.year, from: tpl.nextDueDate) == 2027)

        // Originating invoice is automatically linked
        let reloaded2026 = try #require(try store.fetchDocuments().first(where: { $0.id == inv2026.id }))
        #expect(reloaded2026.recurringTemplateId == tpl.id)

        // 2. Generate next invoice (2027) -> automatically linked with resolved year
        let issue2027 = SwissFormat.parseISODay("2027-03-15")!
        let inv2027 = try store.generateInvoice(fromRecurringId: tpl.id, issueDate: issue2027)
        #expect(inv2027.recurringTemplateId == tpl.id)
        #expect(inv2027.title == "Hébergement 2027")

        // 3. Manually link & unlink 2025 invoice
        try store.setDocumentRecurringLink(documentId: inv2025.id, recurringTemplateId: tpl.id)
        let linked = try store.fetchDocuments().filter { $0.recurringTemplateId == tpl.id }
        #expect(linked.count == 3)

        try store.setDocumentRecurringLink(documentId: inv2025.id, recurringTemplateId: nil)
        let afterUnlink = try store.fetchDocuments().filter { $0.recurringTemplateId == tpl.id }
        #expect(afterUnlink.count == 2)

        // 4. Deleting template sets recurringTemplateId to nil without deleting documents
        try store.deleteRecurringTemplate(id: tpl.id)
        let remainingDocs = try store.fetchDocuments()
        #expect(remainingDocs.count == 3)
        #expect(remainingDocs.allSatisfy { $0.recurringTemplateId == nil })
    }

    @Test("Creating, converting, and billing documents survives deleted layouts and dangling default FKs")
    func danglingForeignKeysResilience() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("FKResilience-\(UUID().uuidString).chiffres", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let pkg = try ChiffresPackage(rootURL: tempRoot)
        defer { pkg.releaseLock() }
        let store = ChiffresStore(package: pkg)

        // Create a custom invoice layout first, then delete the seeded default layout referenced by profile & client
        var customInv = LayoutTemplate(name: "Custom Invoice", documentKind: .invoice, isDefault: true)
        try store.saveLayout(customInv)

        let seededInvId = DefaultLayouts.factureId
        let client = Client(
            organization: "Acme SA",
            defaultPaymentMethodId: "missing-pm-id",
            defaultEstimateLayoutId: "missing-est-layout",
            defaultInvoiceLayoutId: seededInvId
        )
        try store.saveClient(client, markLocallyModified: false)

        // Deleting a layout clears dangling defaults from business_profile and clients
        try store.deleteLayout(id: seededInvId)
        let repairedClient = try #require(try store.fetchClient(id: client.id))
        #expect(repairedClient.defaultInvoiceLayoutId == nil)
        let repairedProfile = try store.fetchProfile()
        #expect(repairedProfile.defaultInvoiceLayoutId == customInv.id)

        // Now force dangling FKs directly and delete ALL layouts, voucher layouts, and payment methods
        var badProfile = try store.fetchProfile()
        badProfile.defaultEstimateLayoutId = "deleted-est"
        badProfile.defaultInvoiceLayoutId = "deleted-inv"
        badProfile.defaultVoucherLayoutId = "deleted-voucher-layout"
        try store.saveProfile(badProfile)

        for l in try store.fetchLayouts(includeArchived: true) {
            try store.deleteLayout(id: l.id)
        }
        for vl in try store.fetchVoucherLayouts(includeArchived: true) {
            try store.deleteVoucherLayout(id: vl.id)
        }
        for pm in try store.fetchPaymentMethods() {
            try store.deletePaymentMethod(id: pm.id)
        }

        // Creating estimate & invoice with dangling client/profile defaults must not fail with SQLite error 19
        let est = try store.createDraftDocument(kind: .estimate, clientId: client.id, title: "Offre test")
        #expect(est.layoutId == nil)
        #expect(est.paymentMethodId == nil)

        var inv = try store.createDraftDocument(kind: .invoice, clientId: client.id, title: "Facture test")
        #expect(inv.layoutId == nil)
        #expect(inv.paymentMethodId == nil)

        let converted = try store.convertEstimateToInvoice(estimateId: est.id)
        #expect(converted.layoutId == nil)
        #expect(converted.paymentMethodId == nil)

        let duplicated = try store.duplicateDocument(documentId: converted.id)
        #expect(duplicated.layoutId == nil)
        #expect(duplicated.paymentMethodId == nil)

        inv.layoutId = "nonexistent-layout"
        inv.paymentMethodId = "nonexistent-pm"
        inv.projectId = "nonexistent-project"
        let saved = try store.saveDocument(inv, items: [])
        #expect(saved.layoutId == nil)
        #expect(saved.paymentMethodId == nil)
        #expect(saved.projectId == nil)

        let voucher = try store.createManualVoucher(clientId: client.id)
        #expect(voucher.layoutId == nil)

        // With one remaining valid custom layout, creation falls back to that valid layout
        customInv.isDefault = false
        try store.saveLayout(customInv)
        let fallbackInv = try store.createDraftDocument(kind: .invoice, clientId: client.id, title: "Fallback")
        #expect(fallbackInv.layoutId == customInv.id)
    }
}

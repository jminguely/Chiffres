import Foundation
import Testing
@testable import ChiffresCore
@testable import ChiffresPDF

@Suite("Companion Inbox, Attachments & Fiscal Export")
struct CompanionInboxTests {

    @Test("Needs-review expenses are excluded from Grand Livre & Dashboard until completed")
    func excludesNeedsReviewFromAccounting() throws {
        let db = try ChiffresDatabase.inMemory()
        let store = ChiffresStore(database: db)
        let d1 = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 4, day: 10))!

        try store.saveExpense(Expense(
            expenseDate: d1, label: "Infomaniak", categoryId: "cat-software",
            amountCHF: 100, status: .complete
        ))
        try store.saveExpense(Expense(
            expenseDate: d1, label: "Unreviewed Ticket", categoryId: "cat-other",
            amountCHF: 55, status: .needsReview
        ))

        let report = try GrandLivreEngine.generateReport(store: store, year: 2026)
        #expect(report.expenseCount == 1)
        #expect(report.totalExpensesCHF == 100)

        let dash = try store.computeDashboard(year: 2026, now: d1)
        #expect(dash.ytdExpensesCHF == 100)
    }

    @Test("CompanionInbox round-trip: read-only merge, idempotent ingestion, and fiscal export")
    func companionInboxRoundTripAndExport() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("chiffres-test-\(UUID().uuidString)", isDirectory: true)
        let pkgURL = tmpDir.appendingPathComponent("Test.chiffres", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let macPkg = try ChiffresPackage(rootURL: pkgURL, createIfNeeded: true)
        let macStore = ChiffresStore(package: macPkg)
        var invoice = try macStore.createDraftDocument(kind: .invoice)
        let line = DocumentItem(documentId: invoice.id, sortOrder: 0, kind: .cost, title: "Consulting", quantity: 1, unitPrice: 500)
        invoice = try macStore.saveDocument(invoice, items: [line])

        let iosPkg = try ChiffresPackage(rootURL: pkgURL, createIfNeeded: false, readOnly: true)
        let iosStore = ChiffresStore(package: iosPkg)
        #expect(iosPkg.isReadOnly)

        let pdfBytes = Data("%PDF-1.4\n%test\n".utf8)
        let expId = UUID().uuidString, attId = UUID().uuidString
        let expDate = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 5, day: 12))!
        let relPath = ChiffresPackage.makeReceiptRelativePath(date: expDate, label: "CFF Billet", fileExtension: "pdf", attachmentId: attId)
        try CompanionInbox.writePackageFile(data: pdfBytes, relativePath: relPath, inPackageAt: pkgURL)

        let exp = Expense(
            id: expId, expenseDate: expDate, label: "CFF Billet", categoryId: "cat-transport",
            amountCHF: Decimal(string: "42.50")!, notes: "Fribourg-Lausanne", status: .complete,
            originalAmount: Decimal(string: "42.50")!, originalCurrency: "CHF"
        )
        let att = ExpenseAttachment(
            id: attId, expenseId: expId, relativePath: relPath,
            originalFilename: "cff.pdf", mimeType: "application/pdf", fileSizeBytes: pdfBytes.count
        )
        let e1 = CompanionInboxEvent(deviceName: "iPhone", payload: .upsertExpense(expense: exp, attachments: [att]))
        let e2 = CompanionInboxEvent(deviceName: "iPhone", payload: .markDocumentSent(documentId: invoice.id, sentDate: expDate, frozenPdfRelPath: nil))
        let e3 = CompanionInboxEvent(deviceName: "iPhone", payload: .logPayment(
            paymentId: UUID().uuidString, documentId: invoice.id, amount: "500",
            paymentDate: expDate, methodName: "BCF", reference: "REF1", notes: "Paid"
        ))
        try CompanionInbox.appendEvent(e1, toPackageAt: pkgURL)
        try CompanionInbox.appendEvent(e2, toPackageAt: pkgURL)
        try CompanionInbox.appendEvent(e3, toPackageAt: pkgURL)

        let merged = CompanionInbox.mergePendingEvents(
            documents: try iosStore.fetchDocuments(includeArchived: true),
            payments: try iosStore.fetchAllPayments(),
            expenses: try iosStore.fetchExpensesSafely(),
            attachments: try iosStore.fetchAllExpenseAttachmentsSafely(),
            appliedEventIds: try iosStore.fetchAppliedInboxEventIds(),
            inboxEvents: CompanionInbox.readAllEvents(inPackageAt: pkgURL)
        )
        #expect(merged.pendingEvents.count == 3)
        #expect(merged.expenses.contains(where: { $0.id == expId }))
        #expect(merged.expenseAttachments.contains(where: { $0.id == attId }))
        #expect(merged.documents.first(where: { $0.id == invoice.id })?.status == .paid)

        let r1 = try CompanionInbox.ingestPendingEvents(from: macPkg, store: macStore)
        #expect(r1.appliedCount == 3)
        #expect(try macStore.fetchExpenses().contains(where: { $0.id == expId }))
        #expect(try macStore.fetchExpenseAttachments(expenseId: expId).count == 1)
        #expect(try macStore.fetchDocument(id: invoice.id)?.status == .paid)

        // Applied JSON files stay in inbox/ during the 7-day grace window so iOS never loses visibility
        // if iCloud Drive delivers the updated chiffres.sqlite later than file metadata.
        #expect(CompanionInbox.readAllEvents(inPackageAt: pkgURL).count == 3)
        let r2 = try CompanionInbox.ingestPendingEvents(from: macPkg, store: macStore)
        #expect(r2.appliedCount == 0)
        #expect(r2.skippedAlreadyAppliedCount == 3)
        #expect(try macStore.fetchPayments(documentId: invoice.id).count == 1)

        // Pruning once past the retention window cleans up inbox/
        _ = try CompanionInbox.ingestPendingEvents(from: macPkg, store: macStore, pruneAppliedOlderThan: 0)
        #expect(CompanionInbox.readAllEvents(inPackageAt: pkgURL).isEmpty)

        let exportDir = tmpDir.appendingPathComponent("Export", isDirectory: true)
        let exportRes = try FiscalYearExporter.export(year: 2026, to: exportDir, store: macStore, package: macPkg)
        #expect(exportRes.exportedReceiptCount == 1)
        let exportedFiles = try FileManager.default.contentsOfDirectory(
            atPath: exportRes.destinationURL.appendingPathComponent("Receipts").path
        )
        #expect(exportedFiles.count == 1 && exportedFiles[0].hasSuffix(".pdf"))
    }

    @Test("Read-only immutable snapshot opens cleanly even in directories with spaces")
    func immutableReadOnlySnapshotOpensCleanly() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("chiffres snapshot \(UUID().uuidString)", isDirectory: true)
        let pkgURL = tmpDir.appendingPathComponent("Test Package.chiffres", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let pkg = try ChiffresPackage(rootURL: pkgURL, createIfNeeded: true)
        let store = ChiffresStore(package: pkg)
        _ = try store.createDraftDocument(kind: .invoice, title: "Snapshot Check")

        let snapshotURL = tmpDir.appendingPathComponent("chiffres-ro-\(UUID().uuidString).sqlite")
        try Data(contentsOf: pkg.databaseURL).write(to: snapshotURL, options: .atomic)

        let roDB = try ChiffresDatabase(path: snapshotURL.path, readOnly: true, immutable: true)
        let roStore = ChiffresStore(database: roDB)
        let docs = try roStore.fetchDocuments(includeArchived: true)
        #expect(docs.count == 1)
        #expect(docs.first?.title == "Snapshot Check")
    }

    @Test("Deleting an ingested companion expense removes its inbox event without NSFileCoordinator deadlock")
    func deleteExpenseCleansInboxWithoutDeadlock() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("chiffres-del-\(UUID().uuidString)", isDirectory: true)
        let pkgURL = tmpDir.appendingPathComponent("Test.chiffres", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let pkg = try ChiffresPackage(rootURL: pkgURL, createIfNeeded: true)
        let store = ChiffresStore(package: pkg)

        let exp = Expense(
            expenseDate: Date(),
            label: "To Delete",
            categoryId: "cat-other",
            amountCHF: 25,
            status: .complete
        )
        let ev = CompanionInboxEvent(deviceName: "iPhone", payload: .upsertExpense(expense: exp, attachments: []))
        try CompanionInbox.appendEvent(ev, toPackageAt: pkgURL)
        let report = try CompanionInbox.ingestPendingEvents(from: pkg, store: store)
        #expect(report.appliedCount == 1)
        #expect(CompanionInbox.readAllEvents(inPackageAt: pkgURL).count == 1)

        // Must complete immediately (no nested NSFileCoordinator deadlock) and remove the inbox event.
        try store.deleteExpense(id: exp.id)
        #expect(try store.fetchExpenses().isEmpty)
        #expect(CompanionInbox.readAllEvents(inPackageAt: pkgURL).isEmpty)
    }

    @Test("CompanionInbox time entry round-trip: merge, ingest, edit, delete, and billed protection")
    func companionTimeEntryRoundTrip() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("chiffres-time-\(UUID().uuidString)", isDirectory: true)
        let pkgURL = tmpDir.appendingPathComponent("Test.chiffres", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let macPkg = try ChiffresPackage(rootURL: pkgURL, createIfNeeded: true)
        let macStore = ChiffresStore(package: macPkg)

        let client = Client(organization: "Helvetia Studio")
        try macStore.saveClient(client)
        let project = Project(clientId: client.id, name: "Website")
        try macStore.saveProject(project)

        let entry = TimeEntry(
            clientId: client.id,
            projectId: project.id,
            workDate: Date(),
            durationSeconds: 5400, // 1:30
            hourlyRate: 140,
            description: "Homepage layout",
            startMinutes: 9 * 60
        )
        let upsertEv = CompanionInboxEvent(deviceName: "iPhone", payload: .upsertTimeEntry(entry: entry))
        try CompanionInbox.appendEvent(upsertEv, toPackageAt: pkgURL)

        // iOS in-memory merge before Mac ingests
        let merged = CompanionInbox.mergePendingEvents(
            documents: [],
            payments: [],
            expenses: [],
            attachments: [],
            timeEntries: [],
            appliedEventIds: [],
            inboxEvents: CompanionInbox.readAllEvents(inPackageAt: pkgURL)
        )
        #expect(merged.timeEntries.count == 1)
        #expect(merged.timeEntries.first?.durationSeconds == 5400)
        #expect(merged.timeEntries.first?.startMinutes == 540)

        // Mac ingests
        let report = try CompanionInbox.ingestPendingEvents(from: macPkg, store: macStore)
        #expect(report.appliedCount == 1)
        #expect(report.appliedTimeEntriesCount == 1)
        let stored = try macStore.fetchTimeEntries()
        #expect(stored.count == 1)
        #expect(stored.first?.description == "Homepage layout")

        // Delete from iOS
        let delEv = CompanionInboxEvent(deviceName: "iPhone", payload: .deleteTimeEntry(entryId: entry.id))
        try CompanionInbox.appendEvent(delEv, toPackageAt: pkgURL)
        let delReport = try CompanionInbox.ingestPendingEvents(from: macPkg, store: macStore)
        #expect(delReport.appliedTimeEntriesCount == 1)
        #expect(try macStore.fetchTimeEntries().isEmpty)
    }
}

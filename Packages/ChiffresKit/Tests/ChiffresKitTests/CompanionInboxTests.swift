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

        try CompanionInbox.appendEvent(e3, toPackageAt: pkgURL)
        let r2 = try CompanionInbox.ingestPendingEvents(from: macPkg, store: macStore)
        #expect(r2.appliedCount == 0)
        #expect(r2.skippedAlreadyAppliedCount == 1)
        #expect(try macStore.fetchPayments(documentId: invoice.id).count == 1)

        let exportDir = tmpDir.appendingPathComponent("Export", isDirectory: true)
        let exportRes = try FiscalYearExporter.export(year: 2026, to: exportDir, store: macStore, package: macPkg)
        #expect(exportRes.exportedReceiptCount == 1)
        let exportedFiles = try FileManager.default.contentsOfDirectory(
            atPath: exportRes.destinationURL.appendingPathComponent("Receipts").path
        )
        #expect(exportedFiles.count == 1 && exportedFiles[0].hasSuffix(".pdf"))
    }
}

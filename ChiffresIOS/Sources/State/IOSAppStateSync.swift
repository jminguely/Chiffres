import Foundation
import UIKit
import ChiffresCore

extension IOSAppState {
    func connectPackage(at url: URL) {
        do {
            try IOSPackageCoordinator.saveBookmark(for: url)
            self.packageURL = url
            reload()
            showToast("Connected \(url.lastPathComponent)")
        } catch {
            self.errorMessage = "Could not open package: \(error.localizedDescription)"
        }
    }

    func createAndConnectLocalDemo() {
        do {
            let url = try IOSPackageCoordinator.createLocalSandboxPackage()
            self.packageURL = url
            reload()
            showToast("Created local demo package")
        } catch {
            self.errorMessage = "Could not create local package: \(error.localizedDescription)"
        }
    }

    func disconnectPackage() {
        IOSPackageCoordinator.clearBookmark()
        packageURL = nil; store = nil
        documents = []; payments = []; expenses = []
        expenseAttachments = []; pendingInboxEvents = []
    }

    func reload() {
        guard let packageURL else { return }
        isLoading = true
        defer { isLoading = false }

        do {
            let flushedCount = try flushShareExtensionStaging(into: packageURL)

            try IOSPackageCoordinator.withAccess(to: packageURL) { url in
                let (_, roStore) = try IOSPackageCoordinator.openReadOnlySnapshot(of: url)
                self.store = roStore

                self.profile = try roStore.fetchProfile()
                self.clients = try roStore.fetchClients(includeArchived: true)
                self.projects = try roStore.fetchProjects(includeArchived: true)
                self.paymentMethods = try roStore.fetchPaymentMethods()
                self.layouts = try roStore.fetchLayouts(includeArchived: true)
                self.expenseCategories = try roStore.fetchExpenseCategories(includeArchived: true)

                let merged = CompanionInbox.mergePendingEvents(
                    documents: try roStore.fetchDocuments(includeArchived: true),
                    payments: try roStore.fetchAllPayments(),
                    expenses: try roStore.fetchExpensesSafely(),
                    attachments: try roStore.fetchAllExpenseAttachmentsSafely(),
                    appliedEventIds: try roStore.fetchAppliedInboxEventIds(),
                    inboxEvents: CompanionInbox.readAllEvents(inPackageAt: url)
                )

                self.documents = merged.documents
                self.payments = merged.payments
                self.expenses = merged.expenses
                self.expenseAttachments = merged.expenseAttachments
                self.pendingInboxEvents = merged.pendingEvents

                let cal = Calendar.current
                var yrs: Set<Int> = [cal.component(.year, from: Date())]
                for d in merged.documents { yrs.insert(cal.component(.year, from: d.issueDate)) }
                for p in merged.payments { yrs.insert(cal.component(.year, from: p.paymentDate)) }
                for e in merged.expenses { yrs.insert(cal.component(.year, from: e.expenseDate)) }
                self.availableYears = yrs.sorted(by: >)
                self.lastRefreshedAt = Date()
            }

            if flushedCount > 0 { showToast("Imported \(flushedCount) shared receipt(s)") }
        } catch {
            self.errorMessage = error.localizedDescription
        }
    }

    @discardableResult
    func flushShareExtensionStaging(into packageURL: URL) throws -> Int {
        let pending = AppGroupStaging.loadPendingItems()
        guard !pending.isEmpty else { return 0 }

        var count = 0
        try IOSPackageCoordinator.withAccess(to: packageURL) { url in
            let fallbackCat = expenseCategories.first(where: { $0.id == "cat-other" && !$0.archived })?.id
                ?? expenseCategories.first(where: { !$0.archived })?.id ?? "cat-other"

            for (meta, fileData) in pending {
                let ext = URL(fileURLWithPath: meta.stagedFileName).pathExtension
                let attId = UUID().uuidString
                let relPath = ChiffresPackage.makeReceiptRelativePath(
                    date: meta.expenseDate, label: meta.label.isEmpty ? "Receipt" : meta.label,
                    fileExtension: ext.isEmpty ? "pdf" : ext, attachmentId: attId
                )
                try CompanionInbox.writePackageFile(data: fileData, relativePath: relPath, inPackageAt: url)

                let exp = Expense(
                    id: meta.id, expenseDate: meta.expenseDate,
                    label: meta.label.isEmpty ? "Shared Receipt" : meta.label,
                    categoryId: meta.categoryId ?? fallbackCat,
                    amountCHF: Decimal.parse(meta.amountCHF), notes: meta.notes, status: meta.status,
                    originalAmount: meta.originalAmount.map { Decimal.parse($0) },
                    originalCurrency: meta.originalCurrency, createdAt: meta.createdAt, updatedAt: Date()
                )
                let att = ExpenseAttachment(
                    id: attId, expenseId: exp.id, relativePath: relPath,
                    originalFilename: meta.originalFilename, mimeType: meta.mimeType, fileSizeBytes: fileData.count
                )
                let event = CompanionInboxEvent(
                    deviceName: UIDevice.current.name,
                    payload: .upsertExpense(expense: exp, attachments: [att])
                )
                try CompanionInbox.appendEvent(event, toPackageAt: url)
                AppGroupStaging.removeStagedItem(id: meta.id, stagedFileName: meta.stagedFileName)
                count += 1
            }
        }
        return count
    }
}

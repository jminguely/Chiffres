import Foundation
import UIKit
import ChiffresCore

extension IOSAppState {
    func saveExpense(
        _ expense: Expense,
        newAttachments: [(data: Data, filename: String, mimeType: String)] = []
    ) {
        guard let packageURL else { return }
        var filesToWrite: [(data: Data, relativePath: String)] = []
        var createdAtts: [ExpenseAttachment] = []
        for item in newAttachments {
            let ext = (item.filename as NSString).pathExtension
            let finalExt = ext.isEmpty ? (item.mimeType.contains("pdf") ? "pdf" : "jpg") : ext
            let attId = UUID().uuidString
            let relPath = ChiffresPackage.makeReceiptRelativePath(
                date: expense.expenseDate,
                label: expense.label.isEmpty ? "Receipt" : expense.label,
                fileExtension: finalExt,
                attachmentId: attId
            )
            filesToWrite.append((item.data, relPath))
            createdAtts.append(ExpenseAttachment(
                id: attId, expenseId: expense.id, relativePath: relPath,
                originalFilename: item.filename, mimeType: item.mimeType, fileSizeBytes: item.data.count
            ))
        }
        var copy = expense
        copy.updatedAt = Date()
        let event = CompanionInboxEvent(
            deviceName: UIDevice.current.name,
            payload: .upsertExpense(expense: copy, attachments: createdAtts)
        )
        let files = filesToWrite
        let needsReview = expense.needsReview
        let presenter = packageFilePresenter

        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try CompanionInbox.writeEventWithFiles(event, files: files, toPackageAt: packageURL, filePresenter: presenter)
                }.value
                self.iCloudStatusLabel = IOSPackageCoordinator.iCloudStatusSummary(for: packageURL)
                self.showToast(needsReview ? "Saved to Needs Review" : "Expense saved")
                await self.reloadAsync()
            } catch {
                self.errorMessage = "Could not save expense: \(error.localizedDescription)"
            }
        }
    }

    func deleteExpense(_ expense: Expense) {
        guard let packageURL else { return }
        let event = CompanionInboxEvent(
            deviceName: UIDevice.current.name,
            payload: .deleteExpense(expenseId: expense.id)
        )
        let presenter = packageFilePresenter
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try CompanionInbox.writeEventWithFiles(event, toPackageAt: packageURL, filePresenter: presenter)
                }.value
                self.iCloudStatusLabel = IOSPackageCoordinator.iCloudStatusSummary(for: packageURL)
                self.showToast("Expense removed")
                await self.reloadAsync()
            } catch {
                self.errorMessage = "Could not remove expense: \(error.localizedDescription)"
            }
        }
    }

    func logPayment(
        for document: BillingDocument,
        amount: Decimal,
        paymentDate: Date,
        methodName: String,
        reference: String,
        notes: String
    ) {
        guard let packageURL else { return }
        let event = CompanionInboxEvent(
            deviceName: UIDevice.current.name,
            payload: .logPayment(
                paymentId: UUID().uuidString,
                documentId: document.id,
                amount: amount.rounded(scale: 2).exactString,
                paymentDate: paymentDate,
                methodName: methodName,
                reference: reference,
                notes: notes
            )
        )
        let currency = document.currencyCode
        let presenter = packageFilePresenter
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try CompanionInbox.writeEventWithFiles(event, toPackageAt: packageURL, filePresenter: presenter)
                }.value
                self.iCloudStatusLabel = IOSPackageCoordinator.iCloudStatusSummary(for: packageURL)
                self.showToast("Payment logged (\(SwissFormat.amount(amount, currency: currency)))")
                await self.reloadAsync()
            } catch {
                self.errorMessage = "Could not log payment: \(error.localizedDescription)"
            }
        }
    }

    func markDocumentSent(_ document: BillingDocument) {
        guard let packageURL else { return }
        let pdfData = resolvedPDFData(for: document, preferFrozen: false)
        var files: [(data: Data, relativePath: String)] = []
        var frozenRel: String?
        if let pdfData {
            let rel = "pdfs/sent/\(document.id).pdf"
            files.append((pdfData, rel))
            frozenRel = rel
        }
        let event = CompanionInboxEvent(
            deviceName: UIDevice.current.name,
            payload: .markDocumentSent(documentId: document.id, sentDate: Date(), frozenPdfRelPath: frozenRel)
        )
        let filesToWrite = files
        let docNumber = document.number
        let presenter = packageFilePresenter
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try CompanionInbox.writeEventWithFiles(event, files: filesToWrite, toPackageAt: packageURL, filePresenter: presenter)
                }.value
                self.iCloudStatusLabel = IOSPackageCoordinator.iCloudStatusSummary(for: packageURL)
                self.showToast("Marked \(docNumber) as Sent")
                await self.reloadAsync()
            } catch {
                self.errorMessage = "Could not mark sent: \(error.localizedDescription)"
            }
        }
    }

    func saveTimeEntry(_ entry: TimeEntry) {
        guard let packageURL else { return }
        var copy = entry
        copy.updatedAt = Date()
        let event = CompanionInboxEvent(
            deviceName: UIDevice.current.name,
            payload: .upsertTimeEntry(entry: copy)
        )
        let presenter = packageFilePresenter
        let durationLabel = SwissFormat.duration(copy.durationSeconds)

        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try CompanionInbox.writeEventWithFiles(event, toPackageAt: packageURL, filePresenter: presenter)
                }.value
                self.iCloudStatusLabel = IOSPackageCoordinator.iCloudStatusSummary(for: packageURL)
                self.showToast("Logged \(durationLabel)")
                await self.reloadAsync()
            } catch {
                self.errorMessage = "Could not save time entry: \(error.localizedDescription)"
            }
        }
    }

    func deleteTimeEntry(_ entry: TimeEntry) {
        guard let packageURL, !entry.isBilled else { return }
        let event = CompanionInboxEvent(
            deviceName: UIDevice.current.name,
            payload: .deleteTimeEntry(entryId: entry.id)
        )
        let presenter = packageFilePresenter
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try CompanionInbox.writeEventWithFiles(event, toPackageAt: packageURL, filePresenter: presenter)
                }.value
                self.iCloudStatusLabel = IOSPackageCoordinator.iCloudStatusSummary(for: packageURL)
                self.showToast("Time entry removed")
                await self.reloadAsync()
            } catch {
                self.errorMessage = "Could not remove time entry: \(error.localizedDescription)"
            }
        }
    }
}

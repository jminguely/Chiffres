import Foundation
import UIKit
import ChiffresCore

extension IOSAppState {
    func saveExpense(
        _ expense: Expense,
        newAttachments: [(data: Data, filename: String, mimeType: String)] = []
    ) {
        guard let packageURL else { return }
        do {
            try IOSPackageCoordinator.withAccess(to: packageURL) { url in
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
                    try CompanionInbox.writePackageFile(data: item.data, relativePath: relPath, inPackageAt: url)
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
                try CompanionInbox.appendEvent(event, toPackageAt: url)
            }
            reload()
            showToast(expense.needsReview ? "Saved to Needs Review" : "Expense saved")
        } catch {
            self.errorMessage = "Could not save expense: \(error.localizedDescription)"
        }
    }

    func deleteExpense(_ expense: Expense) {
        guard let packageURL else { return }
        do {
            try IOSPackageCoordinator.withAccess(to: packageURL) { url in
                let event = CompanionInboxEvent(
                    deviceName: UIDevice.current.name,
                    payload: .deleteExpense(expenseId: expense.id)
                )
                try CompanionInbox.appendEvent(event, toPackageAt: url)
            }
            reload()
            showToast("Expense removed")
        } catch {
            self.errorMessage = "Could not remove expense: \(error.localizedDescription)"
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
        do {
            try IOSPackageCoordinator.withAccess(to: packageURL) { url in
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
                try CompanionInbox.appendEvent(event, toPackageAt: url)
            }
            reload()
            showToast("Payment logged (\(SwissFormat.amount(amount, currency: document.currencyCode)))")
        } catch {
            self.errorMessage = "Could not log payment: \(error.localizedDescription)"
        }
    }

    func markDocumentSent(_ document: BillingDocument) {
        guard let packageURL else { return }
        do {
            let pdfData = resolvedPDFData(for: document, preferFrozen: false)
            try IOSPackageCoordinator.withAccess(to: packageURL) { url in
                var frozenRel: String?
                if let pdfData {
                    let rel = "pdfs/sent/\(document.id).pdf"
                    try CompanionInbox.writePackageFile(data: pdfData, relativePath: rel, inPackageAt: url)
                    frozenRel = rel
                }
                let event = CompanionInboxEvent(
                    deviceName: UIDevice.current.name,
                    payload: .markDocumentSent(documentId: document.id, sentDate: Date(), frozenPdfRelPath: frozenRel)
                )
                try CompanionInbox.appendEvent(event, toPackageAt: url)
            }
            reload()
            showToast("Marked \(document.number) as Sent")
        } catch {
            self.errorMessage = "Could not mark sent: \(error.localizedDescription)"
        }
    }
}

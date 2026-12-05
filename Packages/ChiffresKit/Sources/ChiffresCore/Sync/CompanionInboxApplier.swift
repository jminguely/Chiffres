import Foundation
import GRDB

extension CompanionInbox {
    static func applyInboxEvent(_ ev: CompanionInboxEvent, in db: Database) throws -> (exp: Int, pay: Int, sent: Int, time: Int) {
        switch ev.payload {
        case .upsertExpense(var expense, let attachments):
            if try ExpenseCategory.fetchOne(db, key: expense.categoryId) == nil {
                if let fallback = try ExpenseCategory.fetchOne(db, key: "cat-other")
                    ?? (try ExpenseCategory.filter(Column("archived") == false).order(Column("sortOrder").asc).fetchOne(db)) {
                    expense.categoryId = fallback.id
                }
            }
            try expense.save(db)
            for var att in attachments {
                att.expenseId = expense.id
                try att.save(db)
            }
            return (1, 0, 0, 0)

        case .deleteExpense(let expenseId):
            _ = try Expense.deleteOne(db, key: expenseId)
            return (1, 0, 0, 0)

        case .logPayment(let paymentId, let documentId, let amountStr, let paymentDate, let methodName, let reference, let notes):
            guard var doc = try Document.fetchOne(db, key: documentId) else { return (0, 0, 0, 0) }
            if try Payment.fetchOne(db, key: paymentId) == nil {
                let amt = Decimal.parse(amountStr)
                try Payment(
                    id: paymentId, documentId: documentId, paymentDate: paymentDate,
                    amount: amt, currencyCode: doc.currencyCode, exchangeRateToCHF: doc.exchangeRateDecimal,
                    paymentMethodName: methodName, reference: reference, notes: notes, createdAt: ev.createdAt
                ).insert(db)
                let paidSum = try Payment.filter(Column("documentId") == documentId).fetchAll(db)
                    .reduce(Decimal.zero) { $0 + $1.amountDecimal }.rounded(scale: 2)
                let balance = max(Decimal.zero, (doc.totalDecimal - paidSum).rounded(scale: 2))
                doc.cachedPaid = paidSum.exactString
                doc.cachedBalance = balance.exactString
                if balance <= Decimal(string: "0.01")! { doc.status = .paid; doc.isLocked = true }
                else if paidSum > 0 { doc.status = .partiallyPaid; doc.isLocked = true }
                doc.updatedAt = Date()
                if doc.externalSource != nil { doc.locallyModified = true }
                try doc.save(db)
                try DocumentAuditLog(
                    documentId: doc.id, documentNumber: doc.number, action: "Payment Logged (Companion)",
                    details: "\(SwissFormat.amount(amt, currency: doc.currencyCode)) via \(methodName) from \(ev.deviceName)"
                ).insert(db)
            }
            return (0, 1, 0, 0)

        case .markDocumentSent(let documentId, let sentDate, let frozenPdfRelPath):
            guard var doc = try Document.fetchOne(db, key: documentId) else { return (0, 0, 0, 0) }
            if doc.status == .draft { doc.status = .sent }
            doc.isLocked = true
            doc.sentDate = doc.sentDate ?? sentDate
            if doc.kind == .invoice {
                doc.dueDate = Calendar.current.date(byAdding: .day, value: doc.paymentDays, to: sentDate)
            }
            if let frozenPdfRelPath { doc.frozenPdfRelPath = frozenPdfRelPath }
            doc.updatedAt = Date()
            if doc.externalSource != nil { doc.locallyModified = true }
            try doc.save(db)
            try DocumentAuditLog(
                documentId: doc.id, documentNumber: doc.number,
                action: "Sent & Locked (Companion)", details: "Marked sent from \(ev.deviceName)."
            ).insert(db)
            return (0, 0, 1, 0)

        case .upsertTimeEntry(var entry):
            guard try Client.fetchOne(db, key: entry.clientId) != nil else { return (0, 0, 0, 0) }
            if let existing = try TimeEntry.fetchOne(db, key: entry.id), existing.isBilled {
                return (0, 0, 0, 0)
            }
            if let projectId = entry.projectId {
                if let project = try Project.fetchOne(db, key: projectId), project.clientId == entry.clientId {
                    // valid
                } else {
                    entry.projectId = nil
                }
            }
            entry.billedDocumentId = nil
            entry.billedDocumentItemId = nil
            try entry.save(db)
            return (0, 0, 0, 1)

        case .deleteTimeEntry(let entryId):
            guard let existing = try TimeEntry.fetchOne(db, key: entryId), !existing.isBilled else {
                return (0, 0, 0, 0)
            }
            _ = try TimeEntry.deleteOne(db, key: entryId)
            return (0, 0, 0, 1)
        }
    }
}

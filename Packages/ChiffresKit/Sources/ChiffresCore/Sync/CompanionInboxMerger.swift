import Foundation

public extension CompanionInbox {
    /// Overlays unapplied `inbox/` events in memory on top of the read-only SQLite snapshot.
    static func mergePendingEvents(
        documents: [Document],
        payments: [Payment],
        expenses: [Expense],
        attachments: [ExpenseAttachment],
        timeEntries: [TimeEntry] = [],
        appliedEventIds: Set<String>,
        inboxEvents: [CompanionInboxEvent]
    ) -> CompanionMergedState {
        let pending = inboxEvents.filter { !appliedEventIds.contains($0.eventId) }
        guard !pending.isEmpty else {
            return CompanionMergedState(
                documents: documents,
                payments: payments,
                expenses: expenses,
                expenseAttachments: attachments,
                timeEntries: timeEntries,
                pendingEvents: []
            )
        }

        var docsById = Dictionary(uniqueKeysWithValues: documents.map { ($0.id, $0) })
        var paymentsList = payments
        var expensesById = Dictionary(uniqueKeysWithValues: expenses.map { ($0.id, $0) })
        var attachmentsById = Dictionary(uniqueKeysWithValues: attachments.map { ($0.id, $0) })
        var timeEntriesById = Dictionary(uniqueKeysWithValues: timeEntries.map { ($0.id, $0) })

        for event in pending {
            switch event.payload {
            case .upsertExpense(let expense, let newAttachments):
                expensesById[expense.id] = expense
                for att in newAttachments {
                    attachmentsById[att.id] = att
                }

            case .deleteExpense(let expenseId):
                expensesById.removeValue(forKey: expenseId)
                attachmentsById = attachmentsById.filter { $0.value.expenseId != expenseId }

            case .logPayment(let paymentId, let documentId, let amountStr, let paymentDate, let methodName, let reference, let notes):
                guard var doc = docsById[documentId] else { continue }
                if !paymentsList.contains(where: { $0.id == paymentId }) {
                    paymentsList.append(Payment(
                        id: paymentId,
                        documentId: documentId,
                        paymentDate: paymentDate,
                        amount: Decimal.parse(amountStr),
                        currencyCode: doc.currencyCode,
                        exchangeRateToCHF: doc.exchangeRateDecimal,
                        paymentMethodName: methodName,
                        reference: reference,
                        notes: notes,
                        createdAt: event.createdAt
                    ))
                }
                let paidSum = paymentsList.filter { $0.documentId == documentId }
                    .reduce(Decimal.zero) { $0 + $1.amountDecimal }.rounded(scale: 2)
                let balance = max(Decimal.zero, (doc.totalDecimal - paidSum).rounded(scale: 2))
                doc.cachedPaid = paidSum.exactString
                doc.cachedBalance = balance.exactString
                if balance <= Decimal(string: "0.01")! {
                    doc.status = .paid; doc.isLocked = true
                } else if paidSum > 0 {
                    doc.status = .partiallyPaid; doc.isLocked = true
                }
                doc.updatedAt = max(doc.updatedAt, event.createdAt)
                docsById[documentId] = doc

            case .markDocumentSent(let documentId, let sentDate, let frozenRelPath):
                guard var doc = docsById[documentId] else { continue }
                if doc.status == .draft { doc.status = .sent }
                doc.isLocked = true
                doc.sentDate = doc.sentDate ?? sentDate
                if doc.kind == .invoice {
                    doc.dueDate = Calendar.current.date(byAdding: .day, value: doc.paymentDays, to: sentDate)
                }
                if let frozenRelPath { doc.frozenPdfRelPath = frozenRelPath }
                doc.updatedAt = max(doc.updatedAt, event.createdAt)
                docsById[documentId] = doc

            case .upsertTimeEntry(let entry):
                if let existing = timeEntriesById[entry.id], existing.isBilled { continue }
                timeEntriesById[entry.id] = entry

            case .deleteTimeEntry(let entryId):
                if let existing = timeEntriesById[entryId], existing.isBilled { continue }
                timeEntriesById.removeValue(forKey: entryId)
            }
        }

        return CompanionMergedState(
            documents: docsById.values.sorted { $0.issueDate != $1.issueDate ? $0.issueDate > $1.issueDate : $0.number > $1.number },
            payments: paymentsList,
            expenses: expensesById.values.sorted { $0.expenseDate != $1.expenseDate ? $0.expenseDate > $1.expenseDate : $0.createdAt > $1.createdAt },
            expenseAttachments: attachmentsById.values.sorted { $0.createdAt < $1.createdAt },
            timeEntries: timeEntriesById.values.sorted { $0.workDate != $1.workDate ? $0.workDate > $1.workDate : $0.createdAt > $1.createdAt },
            pendingEvents: pending
        )
    }
}

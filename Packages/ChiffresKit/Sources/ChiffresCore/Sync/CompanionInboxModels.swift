import Foundation

/// Immutable append-only event written by the iOS/iPadOS companion into `<package>/inbox/`.
public struct CompanionInboxEvent: Codable, Hashable, Sendable, Identifiable {
    public var id: String { eventId }

    public var eventId: String
    public var schemaVersion: Int
    public var createdAt: Date
    public var deviceName: String
    public var payload: Payload

    public enum Payload: Codable, Hashable, Sendable {
        case upsertExpense(expense: Expense, attachments: [ExpenseAttachment])
        case deleteExpense(expenseId: String)
        case logPayment(
            paymentId: String,
            documentId: String,
            amount: String,
            paymentDate: Date,
            methodName: String,
            reference: String,
            notes: String
        )
        case markDocumentSent(
            documentId: String,
            sentDate: Date,
            frozenPdfRelPath: String?
        )
        case upsertTimeEntry(entry: TimeEntry)
        case deleteTimeEntry(entryId: String)

        public var kindName: String {
            switch self {
            case .upsertExpense: return "upsert_expense"
            case .deleteExpense: return "delete_expense"
            case .logPayment: return "log_payment"
            case .markDocumentSent: return "mark_document_sent"
            case .upsertTimeEntry: return "upsert_time_entry"
            case .deleteTimeEntry: return "delete_time_entry"
            }
        }
    }

    public init(
        eventId: String = UUID().uuidString,
        schemaVersion: Int = 1,
        createdAt: Date = Date(),
        deviceName: String = ChiffresDeviceInfo.currentHostName,
        payload: Payload
    ) {
        self.eventId = eventId
        self.schemaVersion = schemaVersion
        self.createdAt = createdAt
        self.deviceName = deviceName
        self.payload = payload
    }
}

public struct CompanionInboxIngestionReport: Sendable, Hashable {
    public let appliedCount: Int
    public let skippedAlreadyAppliedCount: Int
    public let failedCount: Int
    public let appliedExpensesCount: Int
    public let appliedPaymentsCount: Int
    public let appliedSentDocsCount: Int
    public let appliedTimeEntriesCount: Int

    public init(
        appliedCount: Int,
        skippedAlreadyAppliedCount: Int,
        failedCount: Int,
        appliedExpensesCount: Int,
        appliedPaymentsCount: Int,
        appliedSentDocsCount: Int,
        appliedTimeEntriesCount: Int = 0
    ) {
        self.appliedCount = appliedCount
        self.skippedAlreadyAppliedCount = skippedAlreadyAppliedCount
        self.failedCount = failedCount
        self.appliedExpensesCount = appliedExpensesCount
        self.appliedPaymentsCount = appliedPaymentsCount
        self.appliedSentDocsCount = appliedSentDocsCount
        self.appliedTimeEntriesCount = appliedTimeEntriesCount
    }

    public var hasChanges: Bool { appliedCount > 0 }

    public static let empty = CompanionInboxIngestionReport(
        appliedCount: 0,
        skippedAlreadyAppliedCount: 0,
        failedCount: 0,
        appliedExpensesCount: 0,
        appliedPaymentsCount: 0,
        appliedSentDocsCount: 0,
        appliedTimeEntriesCount: 0
    )
}

/// Merged in-memory snapshot used by the read-only iOS companion app so changes written to `inbox/`
/// appear immediately on-device before macOS ingests them into `chiffres.sqlite`.
public struct CompanionMergedState: Sendable {
    public var documents: [Document]
    public var payments: [Payment]
    public var expenses: [Expense]
    public var expenseAttachments: [ExpenseAttachment]
    public var timeEntries: [TimeEntry]
    public var pendingEvents: [CompanionInboxEvent]

    public init(
        documents: [Document],
        payments: [Payment],
        expenses: [Expense],
        expenseAttachments: [ExpenseAttachment],
        timeEntries: [TimeEntry] = [],
        pendingEvents: [CompanionInboxEvent]
    ) {
        self.documents = documents
        self.payments = payments
        self.expenses = expenses
        self.expenseAttachments = expenseAttachments
        self.timeEntries = timeEntries
        self.pendingEvents = pendingEvents
    }
}

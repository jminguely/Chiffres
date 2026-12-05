import SwiftUI
import UIKit
import ChiffresCore
import ChiffresPDF

/// Disambiguate our billing model from SwiftUI's `Document` protocol.
typealias BillingDocument = ChiffresCore.Document

@MainActor
@Observable
final class IOSAppState {
    var packageURL: URL?
    var hasActiveSecurityScope: Bool = false
    var iCloudStatusLabel: String = "—"
    var store: ChiffresStore?
    var activeSnapshotURL: URL?
    var packageFilePresenter: PackageFilePresenter?
    var activeReloadTask: Task<Void, Never>?
    var pendingReload: Bool = false
    var isLoading: Bool = false
    var lastRefreshedAt: Date?
    var databaseModifiedAt: Date?

    var selectedYear: Int = Calendar.current.component(.year, from: Date())
    var availableYears: [Int] = [Calendar.current.component(.year, from: Date())]

    // Loaded & merged data (read-only SQLite + pending inbox/ overlay)
    var profile: BusinessProfile = BusinessProfile()
    var clients: [Client] = []
    var projects: [Project] = []
    var paymentMethods: [PaymentMethod] = []
    var layouts: [LayoutTemplate] = []
    var documents: [BillingDocument] = []
    var payments: [Payment] = []
    var expenseCategories: [ExpenseCategory] = []
    var expenses: [Expense] = []
    var expenseAttachments: [ExpenseAttachment] = []
    var timeEntries: [TimeEntry] = []
    var pendingInboxEvents: [CompanionInboxEvent] = []

    // UI feedback
    var errorMessage: String?
    var toastMessage: String?

    init() {
        if let saved = IOSPackageCoordinator.resolveSavedPackageURL() {
            activatePackageSession(saved)
            reload()
        }
    }

    var isConnected: Bool { packageURL != nil }

    var needsReviewCount: Int {
        expenses.filter(\.needsReview).count
    }

    var unbilledTimeEntries: [TimeEntry] {
        timeEntries.filter { !$0.isBilled }
    }

    var unbilledTimeSeconds: Int {
        unbilledTimeEntries.reduce(0) { $0 + $1.durationSeconds }
    }

    var unbilledTimeEstimatedCHF: Decimal {
        unbilledTimeEntries.reduce(Decimal.zero) { $0 + $1.estimatedAmount }.rounded(scale: 2)
    }

    var openInvoicesCount: Int {
        documents.filter {
            $0.kind == .invoice && !$0.archived && ($0.status == .sent || $0.status == .partiallyPaid) && $0.balanceDecimal > 0
        }.count
    }

    var overdueInvoices: [BillingDocument] {
        documents
            .filter { $0.kind == .invoice && !$0.archived && ($0.status == .sent || $0.status == .partiallyPaid) && $0.balanceDecimal > 0 && $0.isOverdue() }
            .sorted { ($0.dueDate ?? .distantPast) < ($1.dueDate ?? .distantPast) }
    }

    var pendingInvoices: [BillingDocument] {
        documents
            .filter { $0.kind == .invoice && !$0.archived && ($0.status == .sent || $0.status == .partiallyPaid) && $0.balanceDecimal > 0 }
            .sorted { ($0.dueDate ?? $0.issueDate) < ($1.dueDate ?? $1.issueDate) }
    }

    var ytdIncomeCHF: Decimal {
        let cal = Calendar.current
        return payments
            .filter { cal.component(.year, from: $0.paymentDate) == selectedYear }
            .reduce(Decimal.zero) { $0 + $1.amountInCHF }
            .rounded(scale: 2)
    }

    var ytdExpensesCHF: Decimal {
        let cal = Calendar.current
        return expenses
            .filter { $0.countsInAccounting && cal.component(.year, from: $0.expenseDate) == selectedYear }
            .reduce(Decimal.zero) { $0 + $1.amountDecimal }
            .rounded(scale: 2)
    }

    var ytdNetProfitCHF: Decimal {
        (ytdIncomeCHF - ytdExpensesCHF).rounded(scale: 2)
    }

    func clientName(for id: String?) -> String {
        guard let id else { return "—" }
        return clients.first(where: { $0.id == id })?.displayName ?? "—"
    }

    func projectName(for id: String?) -> String {
        guard let id else { return "" }
        return projects.first(where: { $0.id == id })?.name ?? ""
    }

    func category(for id: String) -> ExpenseCategory? {
        expenseCategories.first(where: { $0.id == id })
    }

    func attachments(for expenseId: String) -> [ExpenseAttachment] {
        expenseAttachments.filter { $0.expenseId == expenseId }
    }

    func activeProjects(for clientId: String?) -> [Project] {
        guard let clientId else { return [] }
        return projects.filter { $0.clientId == clientId && !$0.archived }
    }

    func defaultHourlyRate(clientId: String?, projectId: String?) -> Decimal {
        if let projectId,
           let proj = projects.first(where: { $0.id == projectId }),
           let rate = proj.defaultHourlyRateDecimal, rate > 0 {
            return rate
        }
        if let clientId,
           let cli = clients.first(where: { $0.id == clientId }),
           let rate = cli.defaultHourlyRateDecimal, rate > 0 {
            return rate
        }
        return profile.defaultHourlyRateDecimal > 0 ? profile.defaultHourlyRateDecimal : 120
    }

    func showToast(_ msg: String) {
        toastMessage = msg
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            if self.toastMessage == msg { self.toastMessage = nil }
        }
    }
}

import Foundation
import UIKit
import ChiffresCore

extension IOSAppState {
    func activatePackageSession(_ url: URL) {
        releasePackageSession()
        hasActiveSecurityScope = url.startAccessingSecurityScopedResource()
        packageURL = url
        iCloudStatusLabel = IOSPackageCoordinator.iCloudStatusSummary(for: url)
        let presenter = PackageFilePresenter(packageURL: url) { [weak self] in
            Task { @MainActor [weak self] in
                self?.reload()
            }
        }
        presenter.start()
        packageFilePresenter = presenter
    }

    func releasePackageSession() {
        packageFilePresenter?.stop()
        packageFilePresenter = nil
        if hasActiveSecurityScope, let old = packageURL {
            old.stopAccessingSecurityScopedResource()
        }
        hasActiveSecurityScope = false
    }

    func connectPackage(at url: URL) {
        do {
            try IOSPackageCoordinator.saveBookmark(for: url)
            activatePackageSession(url)
            reload()
            showToast("Connected \(url.lastPathComponent)")
        } catch {
            self.errorMessage = "Could not open package: \(error.localizedDescription)"
        }
    }

    func createAndConnectLocalDemo() {
        do {
            let url = try IOSPackageCoordinator.createLocalSandboxPackage()
            activatePackageSession(url)
            reload()
            showToast("Created local demo package")
        } catch {
            self.errorMessage = "Could not create local package: \(error.localizedDescription)"
        }
    }

    func disconnectPackage() {
        activeReloadTask?.cancel()
        activeReloadTask = nil
        pendingReload = false
        releasePackageSession()
        IOSPackageCoordinator.clearBookmark()
        packageURL = nil; store = nil; activeSnapshotURL = nil; databaseModifiedAt = nil; iCloudStatusLabel = "—"
        IOSPackageCoordinator.cleanupStaleSnapshots(keeping: nil)
        documents = []; payments = []; expenses = []
        expenseAttachments = []; timeEntries = []; pendingInboxEvents = []
    }

    func reload() {
        Task { await reloadAsync() }
    }

    func reloadAsync() async {
        if let activeTask = activeReloadTask {
            pendingReload = true
            await activeTask.value
            return
        }
        let task = Task { @MainActor in
            repeat {
                pendingReload = false
                await performReloadOnce()
            } while pendingReload && !Task.isCancelled
            activeReloadTask = nil
        }
        activeReloadTask = task
        await task.value
    }

    private func performReloadOnce() async {
        guard let packageURL else { return }
        isLoading = true
        defer { isLoading = false }

        let fallbackCat = expenseCategories.first(where: { $0.id == "cat-other" && !$0.archived })?.id
            ?? expenseCategories.first(where: { !$0.archived })?.id ?? "cat-other"
        let deviceName = UIDevice.current.name
        let presenter = packageFilePresenter

        struct LoadedBundle: Sendable {
            let store: ChiffresStore
            let snapshotURL: URL
            let sqliteModifiedAt: Date?
            let profile: BusinessProfile
            let clients: [Client]
            let projects: [Project]
            let paymentMethods: [PaymentMethod]
            let layouts: [LayoutTemplate]
            let expenseCategories: [ExpenseCategory]
            let merged: CompanionMergedState
            let flushedCount: Int
        }

        do {
            let loaded: LoadedBundle = try await Task.detached(priority: .userInitiated) {
                let flushed = try Self.flushShareExtensionStagingSync(
                    into: packageURL,
                    fallbackCategoryId: fallbackCat,
                    deviceName: deviceName,
                    filePresenter: presenter
                )
                let (_, roStore, snapshotURL, inboxEvents, sqliteModifiedAt) = try await IOSPackageCoordinator.openReadOnlySnapshot(
                    of: packageURL,
                    filePresenter: presenter
                )
                let merged = CompanionInbox.mergePendingEvents(
                    documents: try roStore.fetchDocuments(includeArchived: true),
                    payments: try roStore.fetchAllPayments(),
                    expenses: try roStore.fetchExpensesSafely(),
                    attachments: try roStore.fetchAllExpenseAttachmentsSafely(),
                    timeEntries: (try? roStore.fetchTimeEntries()) ?? [],
                    appliedEventIds: try roStore.fetchAppliedInboxEventIds(),
                    inboxEvents: inboxEvents
                )
                return LoadedBundle(
                    store: roStore,
                    snapshotURL: snapshotURL,
                    sqliteModifiedAt: sqliteModifiedAt,
                    profile: try roStore.fetchProfile(),
                    clients: try roStore.fetchClients(includeArchived: true),
                    projects: try roStore.fetchProjects(includeArchived: true),
                    paymentMethods: try roStore.fetchPaymentMethods(),
                    layouts: try roStore.fetchLayouts(includeArchived: true),
                    expenseCategories: try roStore.fetchExpenseCategories(includeArchived: true),
                    merged: merged,
                    flushedCount: flushed
                )
            }.value

            self.store = loaded.store
            self.activeSnapshotURL = loaded.snapshotURL
            self.databaseModifiedAt = loaded.sqliteModifiedAt
            IOSPackageCoordinator.cleanupStaleSnapshots(keeping: loaded.snapshotURL)
            self.profile = loaded.profile
            self.clients = loaded.clients
            self.projects = loaded.projects
            self.paymentMethods = loaded.paymentMethods
            self.layouts = loaded.layouts
            self.expenseCategories = loaded.expenseCategories
            self.documents = loaded.merged.documents
            self.payments = loaded.merged.payments
            self.expenses = loaded.merged.expenses
            self.expenseAttachments = loaded.merged.expenseAttachments
            self.timeEntries = loaded.merged.timeEntries
            self.pendingInboxEvents = loaded.merged.pendingEvents
            self.iCloudStatusLabel = IOSPackageCoordinator.iCloudStatusSummary(for: packageURL)

            let cal = Calendar.current
            var yrs: Set<Int> = [cal.component(.year, from: Date())]
            for d in loaded.merged.documents { yrs.insert(cal.component(.year, from: d.issueDate)) }
            for p in loaded.merged.payments { yrs.insert(cal.component(.year, from: p.paymentDate)) }
            for e in loaded.merged.expenses { yrs.insert(cal.component(.year, from: e.expenseDate)) }
            for t in loaded.merged.timeEntries { yrs.insert(cal.component(.year, from: t.workDate)) }
            self.availableYears = yrs.sorted(by: >)
            self.lastRefreshedAt = Date()

            if loaded.flushedCount > 0 { showToast("Imported \(loaded.flushedCount) shared receipt(s)") }
        } catch {
            self.errorMessage = error.localizedDescription
        }
    }

    nonisolated private static func flushShareExtensionStagingSync(
        into packageURL: URL,
        fallbackCategoryId: String,
        deviceName: String,
        filePresenter: PackageFilePresenter?
    ) throws -> Int {
        let pending = AppGroupStaging.loadPendingItems()
        guard !pending.isEmpty else { return 0 }

        var count = 0
        for (meta, fileData) in pending {
            let ext = URL(fileURLWithPath: meta.stagedFileName).pathExtension
            let attId = UUID().uuidString
            let relPath = ChiffresPackage.makeReceiptRelativePath(
                date: meta.expenseDate, label: meta.label.isEmpty ? "Receipt" : meta.label,
                fileExtension: ext.isEmpty ? "pdf" : ext, attachmentId: attId
            )
            let exp = Expense(
                id: meta.id, expenseDate: meta.expenseDate,
                label: meta.label.isEmpty ? "Shared Receipt" : meta.label,
                categoryId: meta.categoryId ?? fallbackCategoryId,
                amountCHF: Decimal.parse(meta.amountCHF), notes: meta.notes, status: meta.status,
                originalAmount: meta.originalAmount.map { Decimal.parse($0) },
                originalCurrency: meta.originalCurrency, createdAt: meta.createdAt, updatedAt: Date()
            )
            let att = ExpenseAttachment(
                id: attId, expenseId: exp.id, relativePath: relPath,
                originalFilename: meta.originalFilename, mimeType: meta.mimeType, fileSizeBytes: fileData.count
            )
            let event = CompanionInboxEvent(
                deviceName: deviceName,
                payload: .upsertExpense(expense: exp, attachments: [att])
            )
            try CompanionInbox.writeEventWithFiles(
                event,
                files: [(fileData, relPath)],
                toPackageAt: packageURL,
                filePresenter: filePresenter
            )
            AppGroupStaging.removeStagedItem(id: meta.id, stagedFileName: meta.stagedFileName)
            count += 1
        }
        return count
    }
}

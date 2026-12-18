import SwiftUI
import AppKit
import UniformTypeIdentifiers
import ChiffresCore
import ChiffresPDF
import ChiffresMigration

/// Disambiguate our billing model from macOS 26's `SwiftUI.Document` protocol across the App target.
typealias Document = ChiffresCore.Document

enum SidebarSection: String, CaseIterable, Identifiable {
    case dashboard
    case revenue
    case estimates
    case invoices
    case recurring
    case vouchers
    case timeLog
    case clients
    case expenses
    case grandLivre
    case layouts
    case catalog
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: return "Dashboard"
        case .revenue: return "Revenue"
        case .estimates: return "Estimates"
        case .invoices: return "Invoices"
        case .recurring: return "Recurring"
        case .vouchers: return "Vouchers"
        case .timeLog: return "Time Log"
        case .clients: return "Clients & Projects"
        case .expenses: return "Expenses"
        case .grandLivre: return "Grand Livre"
        case .layouts: return "Layouts"
        case .catalog: return "Catalog"
        case .settings: return "Settings & Migration"
        }
    }

    var systemImage: String {
        switch self {
        case .dashboard: return "square.grid.2x2"
        case .revenue: return "chart.line.uptrend.xyaxis"
        case .estimates: return "doc.text"
        case .invoices: return "doc.plaintext"
        case .recurring: return "arrow.triangle.2.circlepath"
        case .vouchers: return "giftcard"
        case .timeLog: return "clock"
        case .clients: return "person.2"
        case .expenses: return "receipt"
        case .grandLivre: return "book.pages"
        case .layouts: return "rectangle.3.group"
        case .catalog: return "shippingbox"
        case .settings: return "gearshape"
        }
    }
}

@MainActor
@Observable
final class AppState {
    private static let lastPackagePathKey = "Chiffres.LastPackagePath"

    var package: ChiffresPackage?
    var store: ChiffresStore?
    var packageURL: URL?

    var selectedSection: SidebarSection = .dashboard
    var selectedYear: Int = Calendar.current.component(.year, from: Date())
    var selectedDocumentId: String?
    var selectedVoucherId: String?
    var selectedRecurringTemplateId: String?
    var globalSearchText: String = ""

    // Loaded state
    var profile: BusinessProfile = BusinessProfile()
    var currencies: [CurrencyRecord] = []
    var paymentMethods: [PaymentMethod] = []
    var clients: [Client] = []
    var projects: [Project] = []
    var documents: [Document] = []
    var layouts: [LayoutTemplate] = []
    var voucherLayouts: [VoucherLayout] = []
    var vouchers: [Voucher] = []
    var catalogItems: [CatalogItem] = []
    var recurringTemplates: [RecurringTemplate] = []
    var timeEntries: [TimeEntry] = []
    var expenseCategories: [ExpenseCategory] = []
    var expenses: [Expense] = []
    var expenseAttachments: [ExpenseAttachment] = []
    var dashboard: DashboardSnapshot?

    // Stripe sync state
    var isSyncingStripe: Bool = false
    var lastStripeSyncReport: StripeVoucherSyncReport?

    // UI feedback & sheets
    var showMigrationSheet: Bool = false
    var showForeignLockAlert: Bool = false
    var foreignLockMessage: String = ""
    var errorAlertMessage: String?
    var toastMessage: String?

    /// In-app updater (Sparkle): daily check, silent download, install on quit.
    let updates = UpdateController()

    /// Periodic live watcher task that polls `<package>/inbox/` for incoming iCloud Drive companion events.
    private var inboxWatchTask: Task<Void, Never>?
    /// Active `NSFilePresenter` so iCloud Drive prioritizes syncing this package and pushes live updates.
    private var packageFilePresenter: PackageFilePresenter?
    /// Debounced background task that notifies FileProvider after local SQLite writes.
    private var syncNotifyTask: Task<Void, Never>?
    private var isIngestingInbox: Bool = false

    init() {
        updates.beforeInstall = { [weak self] in
            // Snapshot the database and release the package lock before the app is replaced.
            self?.package?.performPreUpdateBackup()
            self?.shutdown()
        }
        openDefaultOrLastPackage()
    }

    // MARK: - Package Management

    func openDefaultOrLastPackage() {
        if let saved = UserDefaults.standard.string(forKey: Self.lastPackagePathKey) {
            let url = URL(fileURLWithPath: saved)
            if FileManager.default.fileExists(atPath: url.path) {
                openPackage(at: url)
                return
            }
        }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let defaultURL = docs.appendingPathComponent("Work/Chiffres.chiffres", isDirectory: true)
        openPackage(at: defaultURL)
    }

    func openPackage(at url: URL) {
        packageFilePresenter?.stop()
        packageFilePresenter = nil
        syncNotifyTask?.cancel()
        syncNotifyTask = nil
        package?.releaseLock()
        do {
            let pkg = try ChiffresPackage(rootURL: url, createIfNeeded: true)
            self.package = pkg
            self.store = ChiffresStore(package: pkg)
            self.packageURL = url
            UserDefaults.standard.set(url.path, forKey: Self.lastPackagePathKey)

            let presenter = PackageFilePresenter(packageURL: url) { [weak self] in
                Task { @MainActor [weak self] in
                    self?.ingestCompanionInbox(silentIfEmpty: true)
                }
            }
            presenter.start()
            self.packageFilePresenter = presenter

            pkg.database.observeCommits { [weak self] in
                Task { @MainActor [weak self] in
                    self?.schedulePackageSyncNotification()
                }
            }

            if let warn = pkg.foreignLockWarning {
                self.foreignLockMessage = "This package appears to be open on '\(warn.hostName)' (since \(SwissFormat.date(warn.openedAt))). Avoid editing simultaneously across synced Macs."
                self.showForeignLockAlert = true
            }
            reloadAll()
            ingestCompanionInbox(silentIfEmpty: true)
            startInboxWatcher()
            schedulePackageSyncNotification()

            if profile.stripeAutoSyncOnLaunch && hasConfiguredStripeKey {
                Task { await syncStripeVouchers(fullBackfill: false, silentIfEmpty: true) }
            }
        } catch {
            self.errorAlertMessage = "Failed to open package at \(url.path): \(error.localizedDescription)"
        }
    }

    func chooseExistingPackage() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.message = "Select a .chiffres package folder"
        if panel.runModal() == .OK, let url = panel.url {
            openPackage(at: url)
        }
    }

    func createNewPackage() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Business.chiffres"
        panel.message = "Choose where to create your portable .chiffres package (e.g. ~/Documents/Work or iCloud Drive)"
        if panel.runModal() == .OK, let url = panel.url {
            let finalURL = url.pathExtension == "chiffres" ? url : url.appendingPathExtension("chiffres")
            openPackage(at: finalURL)
            showToast("Created package \(finalURL.lastPathComponent)")
        }
    }

    func shutdown() {
        inboxWatchTask?.cancel()
        inboxWatchTask = nil
        syncNotifyTask?.cancel()
        syncNotifyTask = nil
        if let pkg = package {
            CompanionInbox.publishCompanionSnapshot(from: pkg, filePresenter: packageFilePresenter)
        }
        packageFilePresenter?.stop()
        packageFilePresenter = nil
        package?.releaseLock()
    }

    private func schedulePackageSyncNotification() {
        guard let pkg = package else { return }
        let presenter = packageFilePresenter
        syncNotifyTask?.cancel()
        syncNotifyTask = Task {
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            await Task.detached(priority: .utility) {
                CompanionInbox.publishCompanionSnapshot(from: pkg, filePresenter: presenter)
            }.value
        }
    }

    private func startInboxWatcher() {
        inboxWatchTask?.cancel()
        inboxWatchTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                guard !Task.isCancelled, let self else { break }
                self.ingestCompanionInbox(silentIfEmpty: true)
            }
        }
    }

    // MARK: - Reload

    func reloadAll() {
        guard let store else { return }
        do {
            self.profile = try store.fetchProfile()
            self.currencies = try store.fetchCurrencies()
            self.paymentMethods = try store.fetchPaymentMethods()
            self.clients = try store.fetchClients(includeArchived: true)
            self.projects = try store.fetchProjects(includeArchived: true)
            self.documents = try store.fetchDocuments(includeArchived: true)
            self.layouts = try store.fetchLayouts(includeArchived: true)
            self.voucherLayouts = try store.fetchVoucherLayouts(includeArchived: true)
            self.vouchers = try store.fetchVouchers(includeArchived: true)
            self.catalogItems = try store.fetchCatalogItems(includeArchived: true)
            self.recurringTemplates = try store.fetchRecurringTemplates()
            self.timeEntries = try store.fetchTimeEntries()
            self.expenseCategories = try store.fetchExpenseCategories(includeArchived: true)
            self.expenses = try store.fetchExpenses()
            self.expenseAttachments = try store.fetchAllExpenseAttachments()
            self.dashboard = try store.computeDashboard(year: selectedYear)
        } catch {
            self.errorAlertMessage = "Database reload error: \(error.localizedDescription)"
        }
    }

    func selectYear(_ year: Int) {
        self.selectedYear = year
        if let store {
            self.dashboard = try? store.computeDashboard(year: year)
        }
    }

    func showToast(_ message: String) {
        toastMessage = message
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            if self.toastMessage == message {
                self.toastMessage = nil
            }
        }
    }

    // MARK: - Lookups & Sidebar Badges

    func clientName(for id: String?) -> String {
        guard let id else { return "—" }
        return clients.first(where: { $0.id == id })?.displayName ?? "—"
    }

    func projectName(for id: String?) -> String {
        guard let id else { return "" }
        return projects.first(where: { $0.id == id })?.name ?? ""
    }

    var estimatesBadgeCount: Int {
        documents.filter { $0.kind == .estimate && !$0.archived && ($0.status == .draft || $0.status == .sent) }.count
    }

    var invoicesBadgeCount: Int {
        documents.filter { $0.kind == .invoice && !$0.archived && ($0.status == .sent || $0.status == .partiallyPaid) && $0.balanceDecimal > 0 }.count
    }

    var recurringDueBadgeCount: Int {
        dashboard?.upcomingRecurring.count ?? 0
    }

    var unbilledHoursBadge: String? {
        guard let secs = dashboard?.unbilledTotalSeconds, secs > 0 else { return nil }
        return SwissFormat.duration(secs)
    }

    var activeVouchersBadgeCount: Int {
        vouchers.filter { !$0.archived && ($0.effectiveStatus == .pending || $0.effectiveStatus == .issued) }.count
    }

    var needsReviewExpensesCount: Int {
        expenses.filter(\.needsReview).count
    }

    func attachments(for expenseId: String) -> [ExpenseAttachment] {
        expenseAttachments.filter { $0.expenseId == expenseId }
    }

    /// Ingests any append-only companion events sitting in `<package>/inbox/` into `chiffres.sqlite`.
    func ingestCompanionInbox(silentIfEmpty: Bool = true) {
        guard let pkg = package, let store, !isIngestingInbox else { return }
        isIngestingInbox = true
        let presenter = packageFilePresenter
        Task {
            defer { self.isIngestingInbox = false }
            do {
                let report = try await Task.detached(priority: .userInitiated) {
                    try CompanionInbox.ingestPendingEvents(from: pkg, store: store, filePresenter: presenter)
                }.value
                if report.hasChanges {
                    self.reloadAll()
                    let noun = report.appliedCount == 1 ? "item" : "items"
                    self.showToast("Imported \(report.appliedCount) \(noun) from companion")
                } else if !silentIfEmpty {
                    self.showToast("Companion inbox is up to date")
                }
            } catch {
                if !silentIfEmpty {
                    self.errorAlertMessage = "Companion inbox sync failed: \(error.localizedDescription)"
                }
            }
        }
    }

    var currentPackageKeychainId: String {
        if let pkg = package,
           let data = try? Data(contentsOf: pkg.manifestURL),
           let manifest = try? JSONDecoder.chiffresISO.decode(PackageManifest.self, from: data) {
            return manifest.packageId
        }
        return packageURL?.path ?? "default"
    }

    var hasConfiguredStripeKey: Bool {
        guard let key = KeychainSecretStore.loadStripeAPIKey(forPackageId: currentPackageKeychainId) else { return false }
        return !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: - Vouchers & Read-Only Stripe Sync

    func renderVoucherPDF(for voucher: Voucher, customLayout: VoucherLayoutConfig? = nil) -> Data? {
        let layoutCfg = customLayout
            ?? voucherLayouts.first(where: { $0.id == voucher.layoutId })?.config
            ?? voucherLayouts.first(where: { $0.isDefault })?.config
            ?? VoucherLayoutConfig()
        let logoData = package?.readAsset(relativePath: layoutCfg.logoAssetRelPath ?? profile.logoAssetRelPath)
        let bgData = package?.readAsset(relativePath: layoutCfg.backgroundImageRelPath)
        let pkg = self.package
        let ctx = VoucherRenderContext(
            voucher: voucher,
            profile: profile,
            layout: layoutCfg,
            logoData: logoData,
            backgroundImageData: bgData,
            assetLoader: { rel in pkg?.readAsset(relativePath: rel) }
        )
        return VoucherPDFRenderer.renderPDFData(context: ctx)
    }

    func exportVoucherPDF(_ voucher: Voucher) {
        guard let data = renderVoucherPDF(for: voucher) else {
            errorAlertMessage = "Could not render voucher PDF."
            return
        }
        let recipientSlug = voucher.recipientName.isEmpty ? voucher.buyerName : voucher.recipientName
        let cleanSlug = recipientSlug.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        let baseName = [voucher.code.isEmpty ? "BonCadeau" : voucher.code, cleanSlug.isEmpty ? nil : cleanSlug]
            .compactMap { $0 }
            .joined(separator: "_")

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = "\(baseName).pdf"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try data.write(to: url, options: .atomic)
                showToast("Exported \(url.lastPathComponent)")
            } catch {
                errorAlertMessage = "Export failed: \(error.localizedDescription)"
            }
        }
    }

    func createQuickVoucher() {
        guard let store else { return }
        do {
            let created = try store.createManualVoucher()
            reloadAll()
            selectedVoucherId = created.id
            selectedSection = .vouchers
            showToast("Created voucher \(created.code)")
        } catch {
            errorAlertMessage = error.localizedDescription
        }
    }

    func syncStripeVouchers(fullBackfill: Bool = false, silentIfEmpty: Bool = false) async {
        guard let store, !isSyncingStripe else { return }
        guard let apiKey = KeychainSecretStore.loadStripeAPIKey(forPackageId: currentPackageKeychainId),
              !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            if !silentIfEmpty {
                errorAlertMessage = StripeSyncError.missingAPIKey.localizedDescription
            }
            return
        }

        isSyncingStripe = true
        defer { isSyncingStripe = false }

        do {
            let report = try await StripeVoucherSyncService.sync(apiKey: apiKey, store: store, fullBackfill: fullBackfill)
            lastStripeSyncReport = report
            reloadAll()
            if report.insertedVouchersCount > 0 {
                showToast("Stripe sync: imported \(report.insertedVouchersCount) new voucher(s)")
            } else if !silentIfEmpty {
                showToast("Stripe is up to date (\(report.existingSkippedCount) existing)")
            }
        } catch {
            if !silentIfEmpty {
                errorAlertMessage = error.localizedDescription
            }
        }
    }

    // MARK: - PDF Rendering & Export Helpers

    func renderLivePDF(for document: Document, customItems: [DocumentItem]? = nil, customLayout: LayoutConfig? = nil) -> Data? {
        guard let store else { return nil }
        let items = customItems ?? ((try? store.fetchItems(documentId: document.id)) ?? [])
        let client = clients.first(where: { $0.id == document.clientId })
        let project = projects.first(where: { $0.id == document.projectId })
        let pm = paymentMethods.first(where: { $0.id == document.paymentMethodId })
        let layoutCfg = customLayout
            ?? layouts.first(where: { $0.id == document.layoutId })?.config
            ?? layouts.first(where: { $0.documentKind == document.kind && $0.isDefault })?.config
            ?? LayoutConfig()

        let logoData = package?.readAsset(relativePath: layoutCfg.logoAssetRelPath ?? profile.logoAssetRelPath)
        let sigData = package?.readAsset(relativePath: layoutCfg.signatureAssetRelPath ?? profile.signatureAssetRelPath)

        let pkg = self.package
        let ctx = DocumentRenderContext(
            document: document,
            items: items,
            profile: profile,
            client: client,
            project: project,
            paymentMethod: pm,
            layout: layoutCfg,
            logoData: logoData,
            signatureData: sigData,
            assetLoader: { rel in pkg?.readAsset(relativePath: rel) }
        )
        return DocumentPDFRenderer.renderPDFData(context: ctx)
    }

    /// Returns the immutable frozen PDF snapshot if locked & archived, otherwise renders live.
    func resolvedPDFData(for document: Document, preferFrozen: Bool = true) -> Data? {
        if preferFrozen, document.isLocked, let rel = document.frozenPdfRelPath, let frozen = package?.readAsset(relativePath: rel) {
            return frozen
        }
        return renderLivePDF(for: document)
    }

    func exportDocumentPDF(_ document: Document, preferFrozen: Bool = true) {
        guard let data = resolvedPDFData(for: document, preferFrozen: preferFrozen) else {
            errorAlertMessage = "Could not render PDF."
            return
        }
        let client = clients.first(where: { $0.id == document.clientId })
        let project = projects.first(where: { $0.id == document.projectId })
        let suggestedName = GrandLivreEngine.exportFilename(
            document: document,
            projectName: project?.name,
            clientName: client?.displayName,
            pattern: profile.pdfExportPattern
        )

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = suggestedName
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try data.write(to: url, options: .atomic)
                showToast("Exported \(url.lastPathComponent)")
            } catch {
                errorAlertMessage = "Export failed: \(error.localizedDescription)"
            }
        }
    }

    func createQuickDocument(kind: DocumentKind) {
        guard let store else { return }
        do {
            let doc = try store.createDraftDocument(kind: kind)
            reloadAll()
            selectedSection = (kind == .estimate) ? .estimates : .invoices
            selectedDocumentId = doc.id
            showToast("Created \(kind.displayName) \(doc.number)")
        } catch {
            errorAlertMessage = error.localizedDescription
        }
    }
}

private extension JSONDecoder {
    static var chiffresISO: JSONDecoder {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dec
    }
}

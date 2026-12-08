import SwiftUI
import AppKit
import UniformTypeIdentifiers
import ChiffresCore
import ChiffresPDF

/// Master–detail macOS Expenses workspace:
/// Left pane = Pending review queue + Reviewed ledger; Right pane = Live editable Inspector + Receipt PDF preview (no modal).
struct ExpensesWorkspaceView: View {
    @Environment(AppState.self) private var appState

    @State private var selectedExpenseId: String?
    @State private var filter: ExpenseListFilter = .all
    @State private var searchText: String = ""
    @State private var showCategoriesSheet: Bool = false
    @State private var isDropTargeted: Bool = false
    @State private var isImportingReceipts: Bool = false

    // Compact quick-add bar
    @State private var quickLabel: String = ""
    @State private var quickAmountText: String = ""
    @State private var quickCategoryId: String = ""
    @State private var quickDate: Date = Date()

    enum ExpenseListFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case pending = "Pending"
        case reviewed = "Reviewed"
        var id: String { rawValue }
    }

    private var pendingExpenses: [Expense] {
        appState.expenses.filter { exp in
            exp.needsReview && matchesSearch(exp)
        }
    }

    private var reviewedYearExpenses: [Expense] {
        let cal = Calendar.current
        return appState.expenses.filter { exp in
            !exp.needsReview
                && cal.component(.year, from: exp.expenseDate) == appState.selectedYear
                && matchesSearch(exp)
        }
    }

    private var reviewedYearTotal: Decimal {
        reviewedYearExpenses
            .filter(\.countsInAccounting)
            .reduce(Decimal.zero) { $0 + $1.amountDecimal }
            .rounded(scale: 2)
    }

    private var selectedExpense: Expense? {
        guard let id = selectedExpenseId else { return nil }
        return appState.expenses.first(where: { $0.id == id })
    }

    private func matchesSearch(_ exp: Expense) -> Bool {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return true }
        let catName = appState.expenseCategories.first(where: { $0.id == exp.categoryId })?.name.lowercased() ?? ""
        return exp.label.lowercased().contains(q)
            || exp.notes.lowercased().contains(q)
            || catName.contains(q)
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider().overlay(ChiffresTheme.hairline)

            ResizableSplitView(
                initialLeadingWidth: 380,
                minLeadingWidth: 310,
                maxLeadingWidth: 520,
                minTrailingWidth: 540
            ) {
                leftListPane
            } trailing: {
                if let exp = selectedExpense {
                    ExpenseInspectorPane(
                        expense: exp,
                        onMarkedReviewed: { reviewedId in
                            // Auto-advance to the next pending receipt for rapid triage
                            if let nextPending = appState.expenses.first(where: { $0.needsReview && $0.id != reviewedId }) {
                                selectedExpenseId = nextPending.id
                            }
                        },
                        onDeleted: { deletedId in
                            if selectedExpenseId == deletedId {
                                selectedExpenseId = pendingExpenses.first(where: { $0.id != deletedId })?.id
                                    ?? reviewedYearExpenses.first(where: { $0.id != deletedId })?.id
                            }
                        }
                    )
                    .id(exp.id)
                } else {
                    ContentUnavailableView(
                        "Select an Expense",
                        systemImage: "doc.text.magnifyingglass",
                        description: Text("Choose a pending receipt or reviewed expense on the left to inspect and edit it side-by-side with its PDF.")
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(ChiffresTheme.canvas)
                }
            }
        }
        .background(ChiffresTheme.canvas)
        .onAppear {
            if quickCategoryId.isEmpty {
                quickCategoryId = appState.expenseCategories.first(where: { !$0.archived })?.id ?? ""
            }
            autoSelectIfNeeded()
        }
        .onChange(of: appState.expenses) { _, _ in
            autoSelectIfNeeded()
        }
        .sheet(isPresented: $showCategoriesSheet) {
            ExpenseCategoriesSheet()
                .environment(appState)
        }
    }

    // MARK: - Top Header

    private var headerBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text("Expenses")
                        .font(.title2.weight(.semibold))
                    if appState.needsReviewExpensesCount > 0 {
                        Text("\(appState.needsReviewExpensesCount) Pending")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(ChiffresTheme.warning)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(ChiffresTheme.warning.opacity(0.14), in: Capsule())
                    }
                }
                Text("\(reviewedYearExpenses.count) reviewed in \(String(appState.selectedYear)) • \(SwissFormat.amount(reviewedYearTotal, currency: "CHF"))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if let years = appState.dashboard?.availableYears, !years.isEmpty {
                Picker("Fiscal Year", selection: Binding(
                    get: { appState.selectedYear },
                    set: { appState.selectYear($0) }
                )) {
                    ForEach(years, id: \.self) { yr in Text("FY \(String(yr))").tag(yr) }
                }
                .labelsHidden()
                .frame(width: 96)
            }

            Button { showCategoriesSheet = true } label: {
                Label("Categories", systemImage: "tag")
            }

            Button { appState.ingestCompanionInbox(silentIfEmpty: false) } label: {
                Label("Sync Inbox", systemImage: "iphone.and.arrow.forward")
            }

            Button { importExpensesCSV() } label: {
                Label("Import CSV…", systemImage: "square.and.arrow.down")
            }

            if isImportingReceipts {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Analyzing…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 8)
            } else {
                Button { importReceiptPDFs() } label: {
                    Label("Import PDF…", systemImage: "doc.badge.plus")
                }
                .buttonStyle(.chiffresPrimary)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(ChiffresTheme.surface)
    }

    // MARK: - Left Master Pane

    private var leftListPane: some View {
        VStack(spacing: 0) {
            // Search & Filter bar
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                    TextField("Search supplier, category, notes…", text: $searchText)
                        .textFieldStyle(.plain)
                    if !searchText.isEmpty {
                        Button { searchText = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(ChiffresTheme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(ChiffresTheme.hairline, lineWidth: 1))

                Picker("Filter", selection: $filter) {
                    Text("All").tag(ExpenseListFilter.all)
                    Text("Pending (\(pendingExpenses.count))").tag(ExpenseListFilter.pending)
                    Text("Reviewed (\(reviewedYearExpenses.count))").tag(ExpenseListFilter.reviewed)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            .padding(12)

            Divider().overlay(ChiffresTheme.hairline)

            // Quick-add row
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    TextField("Quick add supplier…", text: $quickLabel)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { quickAddExpense() }
                    TextField("CHF", text: $quickAmountText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 76)
                        .onSubmit { quickAddExpense() }
                    Button { quickAddExpense() } label: {
                        Image(systemName: "plus")
                            .fontWeight(.semibold)
                    }
                    .buttonStyle(.chiffresPrimary)
                    .disabled(quickLabel.trimmingCharacters(in: .whitespaces).isEmpty || Decimal.parse(quickAmountText) <= 0)
                    .help("Add reviewed expense")
                }
                HStack(spacing: 8) {
                    DatePicker("", selection: $quickDate, displayedComponents: .date)
                        .labelsHidden()
                        .controlSize(.small)
                    ChiffresMenuPicker(
                        selection: $quickCategoryId,
                        options: appState.expenseCategories
                            .filter { !$0.archived }
                            .map { ($0.id, $0.name) },
                        placeholder: "Category",
                        compact: true
                    )
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(ChiffresTheme.surfaceSubtle.opacity(0.45))

            Divider().overlay(ChiffresTheme.hairline)

            // Expense rows
            let showPending = (filter == .all || filter == .pending) && !pendingExpenses.isEmpty
            let showReviewed = (filter == .all || filter == .reviewed) && !reviewedYearExpenses.isEmpty

            if !showPending && !showReviewed {
                ContentUnavailableView(
                    filter == .pending ? "No Pending Receipts" : "No Expenses",
                    systemImage: filter == .pending ? "checkmark.circle" : "receipt",
                    description: Text(filter == .pending
                        ? "Drop a PDF here, click Import PDF…, or scan from iPhone."
                        : "Add an expense above, drop a PDF, scan from iPhone, or import a CSV.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(selection: $selectedExpenseId) {
                    if showPending {
                        Section {
                            ForEach(pendingExpenses) { exp in
                                expenseListRow(exp)
                                    .tag(exp.id)
                            }
                        } header: {
                            HStack(spacing: 6) {
                                Circle().fill(ChiffresTheme.warning).frame(width: 6, height: 6)
                                Text("Pending Review (\(pendingExpenses.count))")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(ChiffresTheme.warning)
                            }
                        }
                    }

                    if showReviewed {
                        Section {
                            ForEach(reviewedYearExpenses) { exp in
                                expenseListRow(exp)
                                    .tag(exp.id)
                            }
                        } header: {
                            Text("Reviewed • \(String(appState.selectedYear)) (\(reviewedYearExpenses.count))")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
        .background(ChiffresTheme.canvas)
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(ChiffresTheme.vermilion.opacity(0.08))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(
                                ChiffresTheme.vermilion,
                                style: StrokeStyle(lineWidth: 2, dash: [7, 5])
                            )
                    )
                    .overlay {
                        VStack(spacing: 8) {
                            Image(systemName: "doc.badge.plus")
                                .font(.system(size: 28, weight: .medium))
                                .foregroundStyle(ChiffresTheme.vermilion)
                            Text("Drop PDF or image")
                                .font(.headline)
                            Text("Creates a Pending Review expense with QR-bill & OCR")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(20)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .padding(10)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDroppedFileProviders(providers)
        }
    }

    private func expenseListRow(_ exp: Expense) -> some View {
        let cat = appState.expenseCategories.first(where: { $0.id == exp.categoryId })
        let attCount = appState.attachments(for: exp.id).count
        return HStack(spacing: 10) {
            Circle()
                .fill(exp.needsReview ? ChiffresTheme.warning : Color(hex: cat?.colorHex ?? "#94A3B8"))
                .frame(width: 8, height: 8)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(exp.label.isEmpty ? "Untitled Receipt" : exp.label)
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                    if attCount > 0 {
                        Image(systemName: "paperclip")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 5) {
                    Text(SwissFormat.date(exp.expenseDate))
                        .monospacedDigit()
                    if let cat {
                        Text("• \(cat.name)")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }

            Spacer(minLength: 6)

            VStack(alignment: .trailing, spacing: 2) {
                Text(exp.amountDecimal > 0 ? SwissFormat.amount(exp.amountDecimal, currency: "CHF") : "—")
                    .font(.callout.weight(.semibold).monospacedDigit())
                if exp.needsReview {
                    Text("Pending")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(ChiffresTheme.warning)
                }
            }
        }
        .padding(.vertical, 3)
        .contextMenu {
            if exp.needsReview && !exp.label.trimmingCharacters(in: .whitespaces).isEmpty && exp.amountDecimal > 0 {
                Button {
                    var reviewed = exp
                    reviewed.status = .complete
                    try? appState.store?.saveExpense(reviewed)
                    appState.reloadAll()
                    appState.showToast("Marked Reviewed")
                } label: {
                    Label("Mark Reviewed", systemImage: "checkmark.circle")
                }
            }
            Button(role: .destructive) {
                try? appState.store?.deleteExpense(id: exp.id)
                appState.reloadAll()
            } label: {
                Label("Delete Expense", systemImage: "trash")
            }
        }
    }

    // MARK: - Actions

    private func autoSelectIfNeeded() {
        if let id = selectedExpenseId, appState.expenses.contains(where: { $0.id == id }) {
            return
        }
        selectedExpenseId = pendingExpenses.first?.id ?? reviewedYearExpenses.first?.id
    }

    private func quickAddExpense() {
        guard let store = appState.store else { return }
        let amt = Decimal.parse(quickAmountText)
        let lbl = quickLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        let catId = quickCategoryId.isEmpty ? (appState.expenseCategories.first(where: { !$0.archived })?.id ?? "cat-other") : quickCategoryId
        guard amt > 0, !lbl.isEmpty else { return }
        let created = Expense(expenseDate: quickDate, label: lbl, categoryId: catId, amountCHF: amt, status: .complete)
        do {
            try store.saveExpense(created)
            quickLabel = ""
            quickAmountText = ""
            appState.reloadAll()
            selectedExpenseId = created.id
            appState.showToast("Added expense")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func importExpensesCSV() {
        guard let store = appState.store else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText, .plainText]
        if panel.runModal() == .OK, let url = panel.url, let content = try? String(contentsOf: url, encoding: .utf8) {
            let fallbackCat = appState.expenseCategories.last(where: { !$0.archived })?.id ?? quickCategoryId
            let parsed = GrandLivreEngine.parseExpensesCSV(content, existingCategories: appState.expenseCategories, defaultCategoryId: fallbackCat)
            guard !parsed.isEmpty else {
                appState.errorAlertMessage = "No valid rows found. Expected CSV columns: Date;Label;Category;Amount"
                return
            }
            do {
                for e in parsed { try store.saveExpense(e) }
                appState.reloadAll()
                appState.showToast("Imported \(parsed.count) expense(s)")
            } catch {
                appState.errorAlertMessage = error.localizedDescription
            }
        }
    }

    private func importReceiptPDFs() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf, .png, .jpeg, .heic, .tiff]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.prompt = "Import"
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            importReceiptURLs(panel.urls)
        }
    }

    private func handleDroppedFileProviders(_ providers: [NSItemProvider]) -> Bool {
        let fileProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !fileProviders.isEmpty else { return false }

        Task {
            var urls: [URL] = []
            for provider in fileProviders {
                if let url = await loadFileURL(from: provider), Self.isSupportedReceiptURL(url) {
                    urls.append(url)
                }
            }
            if !urls.isEmpty {
                importReceiptURLs(urls)
            } else {
                appState.showToast("Only PDF and image files are supported")
            }
        }
        return true
    }

    private func loadFileURL(from provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                    continuation.resume(returning: url)
                } else if let url = item as? URL {
                    continuation.resume(returning: url)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private static func isSupportedReceiptURL(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        return type.conforms(to: .pdf) || type.conforms(to: .image)
    }

    private struct PreparedReceiptImport: Sendable {
        let pdfData: Data
        let filename: String
        let suggestion: ReceiptExtractionSuggestion
    }

    private func importReceiptURLs(_ urls: [URL]) {
        guard let store = appState.store else { return }
        let supportedURLs = urls.filter(Self.isSupportedReceiptURL)
        guard !supportedURLs.isEmpty else { return }

        let categories = appState.expenseCategories
        let historical = appState.expenses
        let fallbackCategoryId = categories.first(where: { $0.id == "cat-other" && !$0.archived })?.id
            ?? categories.first(where: { !$0.archived })?.id
            ?? "cat-other"

        isImportingReceipts = true

        Task {
            let prepared: [PreparedReceiptImport] = await Task.detached(priority: .userInitiated) {
                var results: [PreparedReceiptImport] = []
                for url in supportedURLs {
                    guard let rawData = try? Data(contentsOf: url) else { continue }
                    let type = UTType(filenameExtension: url.pathExtension)
                    let pdfData: Data
                    let filename: String
                    if type?.conforms(to: .pdf) == true {
                        pdfData = rawData
                        filename = url.lastPathComponent
                    } else if let converted = ReceiptPDFAnalyzer.pdfData(fromImageData: rawData) {
                        pdfData = converted
                        filename = "\(url.deletingPathExtension().lastPathComponent).pdf"
                    } else {
                        continue
                    }

                    let suggestion = ReceiptPDFAnalyzer.analyzePDF(
                        data: pdfData,
                        categories: categories,
                        historicalExpenses: historical
                    )
                    results.append(PreparedReceiptImport(pdfData: pdfData, filename: filename, suggestion: suggestion))
                }
                return results
            }.value

            isImportingReceipts = false

            guard !prepared.isEmpty else {
                appState.errorAlertMessage = "Could not read or convert the selected file(s)."
                return
            }

            var createdIds: [String] = []
            var qrCount = 0
            do {
                for item in prepared {
                    let s = item.suggestion
                    if s.fromSwissQR { qrCount += 1 }
                    let date = s.date ?? Date()
                    let supplier = s.supplierLabel?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    let catId = s.suggestedCategoryId ?? fallbackCategoryId

                    var amountCHF: Decimal = 0
                    var origAmount: Decimal?
                    var origCurrency: String?
                    if let amt = s.amount, amt > 0 {
                        let curr = (s.currency ?? "CHF").uppercased()
                        if curr == "CHF" {
                            amountCHF = amt.rounded(scale: 2)
                        } else {
                            origAmount = amt.rounded(scale: 2)
                            origCurrency = curr
                        }
                    }

                    let created = Expense(
                        expenseDate: date,
                        label: supplier,
                        categoryId: catId,
                        amountCHF: amountCHF,
                        notes: s.notes ?? "",
                        status: .needsReview,
                        originalAmount: origAmount,
                        originalCurrency: origCurrency
                    )
                    try store.saveExpense(created)
                    _ = try store.addAttachment(
                        toExpense: created,
                        data: item.pdfData,
                        originalFilename: item.filename,
                        mimeType: "application/pdf"
                    )
                    createdIds.append(created.id)
                }

                appState.reloadAll()
                if filter == .reviewed {
                    filter = .all
                }
                if let firstId = createdIds.first {
                    selectedExpenseId = firstId
                }

                if createdIds.count == 1 {
                    appState.showToast(qrCount > 0 ? "Imported receipt (Swiss QR-bill detected)" : "Imported receipt to Pending Review")
                } else if qrCount > 0 {
                    appState.showToast("Imported \(createdIds.count) receipts (\(qrCount) QR-bill)")
                } else {
                    appState.showToast("Imported \(createdIds.count) receipts to Pending Review")
                }
            } catch {
                appState.errorAlertMessage = error.localizedDescription
            }
        }
    }
}

import SwiftUI
import AppKit
import UniformTypeIdentifiers
import ChiffresCore
import ChiffresPDF

struct AccountingAndGrandLivreView: View {
    @Environment(AppState.self) private var appState

    @State private var selectedTab: AccountingTab = .grandLivre
    @State private var report: GrandLivreReport?
    @State private var showPDFPreview: Bool = false
    @State private var previewPDFData: Data?

    // Quick-add expense
    @State private var expDate: Date = Date()
    @State private var expLabel: String = ""
    @State private var expCategoryId: String = ""
    @State private var expAmountText: String = ""
    @State private var expNotes: String = ""
    @State private var showNeedsReviewOnly: Bool = false
    @State private var editingExpense: Expense?

    // Category management
    @State private var newCategoryName: String = ""
    @State private var newCategoryHex: String = "#3B82F6"

    enum AccountingTab: String, CaseIterable, Identifiable {
        case grandLivre = "Grand Livre"
        case expenses = "Expenses"
        case categories = "Categories"
        var id: String { rawValue }
    }

    private var yearExpenses: [Expense] {
        if showNeedsReviewOnly {
            return allNeedsReviewExpenses
        }
        let cal = Calendar.current
        return appState.expenses.filter {
            $0.needsReview || cal.component(.year, from: $0.expenseDate) == appState.selectedYear
        }
    }

    private var allNeedsReviewExpenses: [Expense] {
        appState.expenses.filter(\.needsReview)
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top bar
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Expenses & Grand Livre")
                        .font(.title2.weight(.semibold))
                    Text("Cash-basis Swiss simplified accounting (Recettes from paid invoices + Dépenses)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()

                if let years = appState.dashboard?.availableYears, !years.isEmpty {
                    Picker("Fiscal Year", selection: Binding(
                        get: { appState.selectedYear },
                        set: {
                            appState.selectYear($0)
                            refreshReport()
                        }
                    )) {
                        ForEach(years, id: \.self) { yr in Text(String(yr)).tag(yr) }
                    }
                    .frame(width: 100)
                }

                Picker("", selection: $selectedTab) {
                    ForEach(AccountingTab.allCases) { tab in Text(tab.rawValue).tag(tab) }
                }
                .pickerStyle(.segmented)
                .frame(width: 280)
            }
            .padding(16)

            Divider()

            switch selectedTab {
            case .grandLivre:
                grandLivreTab
            case .expenses:
                expensesTab
            case .categories:
                categoriesTab
            }
        }
        .onAppear {
            if expCategoryId.isEmpty {
                expCategoryId = appState.expenseCategories.first(where: { !$0.archived })?.id ?? ""
            }
            refreshReport()
        }
        .onChange(of: appState.expenses) { _, _ in refreshReport() }
        .onChange(of: appState.documents) { _, _ in refreshReport() }
        .onChange(of: showPDFPreview) { _, _ in refreshPreview() }
        .sheet(item: $editingExpense) { exp in
            ExpenseEditorSheet(expense: exp) {
                refreshReport()
            }
            .environment(appState)
        }
    }

    // MARK: - Tab 1: Grand Livre

    private var grandLivreTab: some View {
        Group {
            if showPDFPreview {
                ResizableSplitView(
                    initialLeadingWidth: 580,
                    minLeadingWidth: 460,
                    maxLeadingWidth: 820,
                    minTrailingWidth: 340
                ) {
                    grandLivreMainScroll
                } trailing: {
                    VStack(spacing: 0) {
                        HStack {
                            Label("Grand Livre \(String(appState.selectedYear)) PDF Preview", systemImage: "doc.richtext")
                                .font(.caption.weight(.semibold))
                            Spacer()
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(.bar)
                        Divider()
                        PDFPreviewView(pdfData: previewPDFData)
                    }
                }
            } else {
                grandLivreMainScroll
            }
        }
    }

    private var grandLivreMainScroll: some View {
        ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let report {
                        // P&L Summary Cards + Export buttons
                        HStack(spacing: 12) {
                            KPICardView(
                                title: "Recettes (\(report.incomeCount))",
                                value: SwissFormat.amount(report.totalIncomeCHF, currency: "CHF"),
                                icon: "arrow.down.left.circle",
                                tint: .green
                            )
                            KPICardView(
                                title: "Dépenses (\(report.expenseCount))",
                                value: SwissFormat.amount(report.totalExpensesCHF, currency: "CHF"),
                                icon: "arrow.up.right.circle",
                                tint: .red
                            )
                            KPICardView(
                                title: "Bénéfice Net (\(String(report.year)))",
                                value: SwissFormat.amount(report.netProfitCHF, currency: "CHF"),
                                icon: "equal.circle",
                                tint: .blue
                            )
                        }

                        HStack(spacing: 10) {
                            Button { exportGrandLivrePDF(report) } label: {
                                Label("Export Grand Livre PDF", systemImage: "doc.richtext")
                            }
                            .buttonStyle(.borderedProminent)

                            Button { exportGrandLivreCSV(report) } label: {
                                Label("Export CSV", systemImage: "tablecells")
                            }

                            Button { exportFullFiscalFolder() } label: {
                                Label("Export Full \(String(report.year)) Folder...", systemImage: "folder.badge.plus")
                            }

                            Spacer()

                            Toggle(isOn: $showPDFPreview) {
                                Label("Preview PDF", systemImage: "eye")
                            }
                            .toggleStyle(.button)
                        }

                        if !report.categorySummaries.isEmpty {
                            GroupBox("Expenses by Category") {
                                VStack(spacing: 6) {
                                    ForEach(report.categorySummaries) { cat in
                                        HStack {
                                            Circle().fill(Color(hex: cat.colorHex)).frame(width: 8, height: 8)
                                            Text(cat.categoryName)
                                            Text("(\(cat.count))").font(.caption).foregroundStyle(.secondary)
                                            Spacer()
                                            Text(String(format: "%.1f%%", cat.sharePercent)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                            Text(SwissFormat.amount(cat.totalCHF, currency: "CHF")).fontWeight(.semibold).monospacedDigit().frame(width: 110, alignment: .trailing)
                                        }
                                        .font(.callout)
                                    }
                                }
                                .padding(6)
                            }
                        }

                        GroupBox("Chronological Journal (\(report.entries.count) entries)") {
                            if report.entries.isEmpty {
                                Text("No paid invoices or expenses recorded for \(String(report.year)).")
                                    .font(.callout).foregroundStyle(.secondary).padding(12)
                            } else {
                                VStack(spacing: 0) {
                                    HStack {
                                        Text("Date").frame(width: 78, alignment: .leading)
                                        Text("Ref").frame(width: 58, alignment: .leading)
                                        Text("Description").frame(maxWidth: .infinity, alignment: .leading)
                                        Text("Category").frame(width: 130, alignment: .leading)
                                        Text("Recette").frame(width: 88, alignment: .trailing)
                                        Text("Dépense").frame(width: 88, alignment: .trailing)
                                        Text("Solde").frame(width: 96, alignment: .trailing)
                                    }
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.vertical, 6)
                                    Divider()

                                    ForEach(report.entries) { entry in
                                        HStack {
                                            Text(SwissFormat.date(entry.date)).monospacedDigit().frame(width: 78, alignment: .leading)
                                            Text(entry.reference).font(.caption).foregroundStyle(.secondary).frame(width: 58, alignment: .leading)
                                            Text(entry.description).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                                            Text(entry.categoryName).font(.caption).foregroundStyle(.secondary).lineLimit(1).frame(width: 130, alignment: .leading)
                                            Text(entry.incomeCHF > 0 ? SwissFormat.amount(entry.incomeCHF) : "")
                                                .foregroundStyle(.green).monospacedDigit().frame(width: 88, alignment: .trailing)
                                            Text(entry.expenseCHF > 0 ? SwissFormat.amount(entry.expenseCHF) : "")
                                                .foregroundStyle(.red).monospacedDigit().frame(width: 88, alignment: .trailing)
                                            Text(SwissFormat.amount(entry.runningBalanceCHF))
                                                .fontWeight(.medium).monospacedDigit().frame(width: 96, alignment: .trailing)
                                        }
                                        .font(.callout)
                                        .padding(.vertical, 5)
                                        Divider()
                                    }
                                }
                                .padding(4)
                            }
                        }
                    }
                }
                .padding(16)
        }
    }

    // MARK: - Tab 2: Expenses Ledger

    private var expensesTab: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                GroupBox("Add Expense (CHF)") {
                    HStack(spacing: 10) {
                        DatePicker("", selection: $expDate, displayedComponents: .date)
                            .labelsHidden().frame(width: 115)
                        TextField("Label / Supplier (e.g. Infomaniak Hosting)", text: $expLabel)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { addExpense() }
                        Picker("Category", selection: $expCategoryId) {
                            ForEach(appState.expenseCategories.filter { !$0.archived }) { cat in
                                Text(cat.name).tag(cat.id)
                            }
                        }
                        .labelsHidden().frame(width: 180)
                        TextField("Amount CHF", text: $expAmountText)
                            .textFieldStyle(.roundedBorder).frame(width: 96)
                            .onSubmit { addExpense() }
                        Button("Add") { addExpense() }
                            .buttonStyle(.borderedProminent)
                            .disabled(expLabel.trimmingCharacters(in: .whitespaces).isEmpty || Decimal.parse(expAmountText) <= 0 || expCategoryId.isEmpty)
                    }
                    .padding(6)
                }

                if !allNeedsReviewExpenses.isEmpty {
                    HStack(spacing: 10) {
                        Image(systemName: "tray.full.fill")
                            .foregroundStyle(.orange)
                        Text("\(allNeedsReviewExpenses.count) companion receipt(s) need review before inclusion in the Grand Livre.")
                            .font(.callout.weight(.medium))
                        Spacer()
                        Toggle("Show Needs Review Only", isOn: $showNeedsReviewOnly)
                            .toggleStyle(.button)
                            .controlSize(.small)
                    }
                    .padding(10)
                    .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.orange.opacity(0.28), lineWidth: 1))
                }

                HStack {
                    let completeList = yearExpenses.filter(\.countsInAccounting)
                    let sum = completeList.reduce(Decimal.zero) { $0 + $1.amountDecimal }
                    Text("\(completeList.count) validated expense(s) in \(String(appState.selectedYear)) • Total: \(SwissFormat.amount(sum, currency: "CHF"))")
                        .font(.callout.weight(.medium).monospacedDigit())
                    Spacer()
                    Button { appState.ingestCompanionInbox(silentIfEmpty: false) } label: {
                        Label("Sync Companion Inbox", systemImage: "iphone.and.arrow.forward")
                    }
                    Button { importExpensesCSV() } label: {
                        Label("Import Expenses CSV...", systemImage: "square.and.arrow.down")
                    }
                }
            }
            .padding(16)

            Divider()

            if yearExpenses.isEmpty {
                ContentUnavailableView(
                    "No Expenses in \(String(appState.selectedYear))",
                    systemImage: "creditcard",
                    description: Text("Add expenses above or import a CSV (`Date;Label;Category;Amount`).")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(yearExpenses) { exp in
                        let cat = appState.expenseCategories.first(where: { $0.id == exp.categoryId })
                        let atts = appState.attachments(for: exp.id)
                        HStack(spacing: 12) {
                            Text(SwissFormat.date(exp.expenseDate))
                                .font(.callout.monospacedDigit())
                                .frame(width: 82, alignment: .leading)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(exp.label.isEmpty ? "Untitled Receipt" : exp.label)
                                        .fontWeight(.medium)
                                    if exp.needsReview {
                                        Text("Needs Review")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(.orange)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1)
                                            .background(Color.orange.opacity(0.14), in: Capsule())
                                    }
                                    if !atts.isEmpty {
                                        Label("\(atts.count)", systemImage: "paperclip")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                if let origAmt = exp.originalAmountDecimal, let origCur = exp.originalCurrency, origCur.uppercased() != "CHF" {
                                    Text("Original: \(SwissFormat.amount(origAmt, currency: origCur))")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if let cat {
                                HStack(spacing: 5) {
                                    Circle().fill(Color(hex: cat.colorHex)).frame(width: 7, height: 7)
                                    Text(cat.name)
                                }
                                .font(.caption)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(Color(hex: cat.colorHex).opacity(0.12), in: Capsule())
                            }
                            Text(exp.amountDecimal > 0 ? SwissFormat.amount(exp.amountDecimal, currency: "CHF") : "—")
                                .font(.callout.weight(.semibold).monospacedDigit())
                                .frame(width: 110, alignment: .trailing)
                            Button { editingExpense = exp } label: {
                                Image(systemName: atts.isEmpty ? "pencil" : "doc.text.magnifyingglass")
                            }
                            .buttonStyle(.borderless)
                            .help("Edit expense & view receipts")
                            Button(role: .destructive) { deleteExpense(exp) } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                        .padding(.vertical, 2)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { editingExpense = exp }
                    }
                }
                .listStyle(.inset)
            }
        }
    }

    // MARK: - Tab 3: Customizable Categories

    private var categoriesTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                GroupBox("Add New Category") {
                    HStack {
                        TextField("Category Name", text: $newCategoryName).textFieldStyle(.roundedBorder)
                        TextField("#3B82F6", text: $newCategoryHex).textFieldStyle(.roundedBorder).frame(width: 90)
                        Button("Add Category") { addCategory() }
                            .buttonStyle(.borderedProminent)
                            .disabled(newCategoryName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    .padding(6)
                }

                GroupBox("Active Categories (\(appState.expenseCategories.filter { !$0.archived }.count))") {
                    VStack(spacing: 8) {
                        ForEach(appState.expenseCategories.filter { !$0.archived }) { cat in
                            HStack {
                                Circle().fill(Color(hex: cat.colorHex)).frame(width: 10, height: 10)
                                Text(cat.name).fontWeight(.medium)
                                Spacer()
                                let usedCount = appState.expenses.filter { $0.categoryId == cat.id }.count
                                Text("\(usedCount) expense(s)").font(.caption).foregroundStyle(.secondary)
                                Button(role: .destructive) {
                                    archiveOrDeleteCategory(cat, usedCount: usedCount)
                                } label: {
                                    Image(systemName: usedCount > 0 ? "archivebox" : "trash")
                                }
                                .buttonStyle(.borderless)
                                .help(usedCount > 0 ? "Archive category" : "Delete category")
                            }
                            Divider()
                        }
                    }
                    .padding(6)
                }
            }
            .padding(20)
        }
    }

    // MARK: - Actions

    private func refreshReport() {
        guard let store = appState.store else { return }
        report = try? GrandLivreEngine.generateReport(store: store, year: appState.selectedYear)
        refreshPreview()
    }

    private func refreshPreview() {
        guard showPDFPreview, let report else {
            previewPDFData = nil
            return
        }
        previewPDFData = GrandLivrePDFRenderer.renderPDFData(report: report, profile: appState.profile)
    }

    private func addExpense() {
        guard let store = appState.store else { return }
        let amt = Decimal.parse(expAmountText)
        let lbl = expLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard amt > 0, !lbl.isEmpty, !expCategoryId.isEmpty else { return }
        do {
            try store.saveExpense(Expense(expenseDate: expDate, label: lbl, categoryId: expCategoryId, amountCHF: amt, notes: expNotes))
            expLabel = ""
            expAmountText = ""
            expNotes = ""
            appState.reloadAll()
            refreshReport()
            appState.showToast("Added expense")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func deleteExpense(_ exp: Expense) {
        try? appState.store?.deleteExpense(id: exp.id)
        appState.reloadAll()
        refreshReport()
    }

    private func addCategory() {
        guard let store = appState.store else { return }
        let name = newCategoryName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let nextOrder = (appState.expenseCategories.map(\.sortOrder).max() ?? 0) + 1
        do {
            try store.saveExpenseCategory(ExpenseCategory(name: name, sortOrder: nextOrder, colorHex: newCategoryHex))
            newCategoryName = ""
            appState.reloadAll()
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func archiveOrDeleteCategory(_ cat: ExpenseCategory, usedCount: Int) {
        guard let store = appState.store else { return }
        do {
            if usedCount > 0 {
                var c = cat; c.archived = true
                try store.saveExpenseCategory(c)
            } else {
                try store.deleteExpenseCategory(id: cat.id)
            }
            appState.reloadAll()
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func importExpensesCSV() {
        guard let store = appState.store else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText, .plainText]
        if panel.runModal() == .OK, let url = panel.url, let content = try? String(contentsOf: url, encoding: .utf8) {
            let fallbackCat = appState.expenseCategories.last(where: { !$0.archived })?.id ?? expCategoryId
            let parsed = GrandLivreEngine.parseExpensesCSV(content, existingCategories: appState.expenseCategories, defaultCategoryId: fallbackCat)
            guard !parsed.isEmpty else {
                appState.errorAlertMessage = "No valid rows found. Expected CSV columns: Date;Label;Category;Amount"
                return
            }
            do {
                for e in parsed { try store.saveExpense(e) }
                appState.reloadAll()
                refreshReport()
                appState.showToast("Imported \(parsed.count) expense(s)")
            } catch {
                appState.errorAlertMessage = error.localizedDescription
            }
        }
    }

    private func exportGrandLivrePDF(_ report: GrandLivreReport) {
        let data = GrandLivrePDFRenderer.renderPDFData(report: report, profile: appState.profile)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = "grand_livre_\(report.year).pdf"
        if panel.runModal() == .OK, let url = panel.url {
            try? data.write(to: url, options: .atomic)
            appState.showToast("Exported \(url.lastPathComponent)")
        }
    }

    private func exportGrandLivreCSV(_ report: GrandLivreReport) {
        let csv = GrandLivreEngine.grandLivreCSV(report: report)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "grand_livre_\(report.year).csv"
        if panel.runModal() == .OK, let url = panel.url {
            try? csv.write(to: url, atomically: true, encoding: .utf8)
            appState.showToast("Exported \(url.lastPathComponent)")
        }
    }

    private func exportFullFiscalFolder() {
        guard let store = appState.store else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let dest = panel.url {
            do {
                let res = try FiscalYearExporter.export(year: appState.selectedYear, to: dest, store: store, package: appState.package)
                let receiptsSuffix = res.exportedReceiptCount > 0 ? " + \(res.exportedReceiptCount) receipts" : ""
                appState.showToast("Exported \(res.exportedInvoicePDFCount) PDFs\(receiptsSuffix) + Grand Livre to \(res.destinationURL.lastPathComponent)/")
                NSWorkspace.shared.open(res.destinationURL)
            } catch {
                appState.errorAlertMessage = error.localizedDescription
            }
        }
    }
}

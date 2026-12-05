import SwiftUI
import PhotosUI
import ChiffresCore

struct IOSExpensesView: View {
    @Environment(IOSAppState.self) private var appState
    let onScanReceipt: () -> Void
    let onImportPDF: () -> Void

    @State private var filter: ExpenseFilter = .pending
    @State private var searchText: String = ""
    @State private var editingExpense: Expense?
    @State private var showManualAdd: Bool = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var photoCapturePayload: CapturedReceiptPayload?

    enum ExpenseFilter: String, CaseIterable, Identifiable {
        case pending = "Pending"
        case recent = "Recent"
        var id: String { rawValue }
    }

    private var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var pendingExpenses: [Expense] {
        appState.expenses.filter(\.needsReview)
    }

    private var recentCutoff: Date {
        Calendar.current.date(byAdding: .day, value: -60, to: Date()) ?? Date()
    }

    private var recentReviewedExpenses: [Expense] {
        appState.expenses.filter { !$0.needsReview && $0.expenseDate >= recentCutoff }
    }

    private var searchResults: [Expense] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return [] }
        return appState.expenses.filter { exp in
            let catName = appState.category(for: exp.categoryId)?.name.lowercased() ?? ""
            return exp.label.lowercased().contains(q)
                || exp.notes.lowercased().contains(q)
                || catName.contains(q)
        }
    }

    private var groupedRecentByMonth: [(key: Date, title: String, items: [Expense])] {
        let cal = Calendar.current
        let grouped = Dictionary(grouping: recentReviewedExpenses) { exp -> Date in
            let comps = cal.dateComponents([.year, .month], from: exp.expenseDate)
            return cal.date(from: comps) ?? exp.expenseDate
        }
        return grouped
            .map { (monthStart, items) in
                let title = monthStart.formatted(.dateTime.month(.wide).year())
                return (monthStart, title, items)
            }
            .sorted { $0.key > $1.key }
    }

    var body: some View {
        NavigationStack {
            List {
                if !isSearching {
                    Section {
                        Picker("Filter", selection: $filter) {
                            Text("Pending (\(pendingExpenses.count))").tag(ExpenseFilter.pending)
                            Text("Recent (\(recentReviewedExpenses.count))").tag(ExpenseFilter.recent)
                        }
                        .pickerStyle(.segmented)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                    }
                }

                if isSearching {
                    if searchResults.isEmpty {
                        ContentUnavailableView.search(text: searchText)
                            .listRowBackground(Color.clear)
                    } else {
                        Section("All History (\(searchResults.count))") {
                            ForEach(searchResults) { exp in
                                expenseRow(exp)
                            }
                        }
                    }
                } else if filter == .pending {
                    if pendingExpenses.isEmpty {
                        ContentUnavailableView(
                            "No Pending Receipts",
                            systemImage: "checkmark.circle",
                            description: Text("Scanned receipts land here until reviewed on iPhone or Desktop.")
                        )
                        .listRowBackground(Color.clear)
                    } else {
                        Section {
                            ForEach(pendingExpenses) { exp in
                                expenseRow(exp)
                            }
                        } footer: {
                            Text("Pending receipts are excluded from Net Profit and Grand Livre until marked Reviewed.")
                        }
                    }
                } else {
                    if groupedRecentByMonth.isEmpty {
                        ContentUnavailableView(
                            "No Recent Expenses",
                            systemImage: "receipt",
                            description: Text("Reviewed expenses from the last 60 days appear here. Use Search to find older history.")
                        )
                        .listRowBackground(Color.clear)
                    } else {
                        ForEach(groupedRecentByMonth, id: \.key) { group in
                            Section(group.title) {
                                ForEach(group.items) { exp in
                                    expenseRow(exp)
                                }
                            }
                        }
                        Section {
                            Text("Showing the last 60 days. Use Search to browse older expenses.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .listRowBackground(Color.clear)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(ChiffresTheme.canvas)
            .searchable(text: $searchText, prompt: "Search all expenses, categories, notes")
            .navigationTitle("Expenses")
            .refreshable { await appState.reloadAsync() }
            .onAppear {
                if pendingExpenses.isEmpty && !recentReviewedExpenses.isEmpty {
                    filter = .recent
                }
            }
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button(action: onScanReceipt) { Image(systemName: "doc.viewfinder") }
                    Menu {
                        Button(action: onScanReceipt) { Label("Scan Receipt (Camera)", systemImage: "doc.viewfinder") }
                        Button(action: onImportPDF) { Label("Import PDF / File", systemImage: "doc.badge.plus") }
                        PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                            Label("Import from Photos", systemImage: "photo")
                        }
                        Divider()
                        Button { showManualAdd = true } label: { Label("Add Manual Expense", systemImage: "square.and.pencil") }
                    } label: { Image(systemName: "plus.circle.fill") }
                }
            }
            .onChange(of: selectedPhotoItem) { _, newItem in
                guard let newItem else { return }
                Task {
                    if let data = try? await newItem.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                        photoCapturePayload = CapturedReceiptPayload(
                            pdfData: ReceiptPDFBuilder.pdfData(from: [img]),
                            originalFilename: "Photo_\(Date.now.formatted(.iso8601.year().month().day())).pdf"
                        )
                    }
                    selectedPhotoItem = nil
                }
            }
            .sheet(item: $editingExpense) { IOSExpenseFormSheet(existingExpense: $0).environment(appState) }
            .sheet(isPresented: $showManualAdd) { IOSExpenseFormSheet().environment(appState) }
            .sheet(item: $photoCapturePayload) { IOSExpenseFormSheet(capturedPayload: $0).environment(appState) }
        }
    }

    @ViewBuilder
    private func expenseRow(_ exp: Expense) -> some View {
        IOSExpenseRow(expense: exp) { editingExpense = exp }
            .listRowBackground(ChiffresTheme.surface)
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                if exp.needsReview && !exp.label.trimmingCharacters(in: .whitespaces).isEmpty && exp.amountDecimal > 0 {
                    Button {
                        var reviewed = exp
                        reviewed.status = .complete
                        appState.saveExpense(reviewed)
                    } label: {
                        Label("Reviewed", systemImage: "checkmark.circle.fill")
                    }
                    .tint(ChiffresTheme.positive)
                }
            }
            .swipeActions(edge: .trailing) {
                Button(role: .destructive) { appState.deleteExpense(exp) } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
    }
}

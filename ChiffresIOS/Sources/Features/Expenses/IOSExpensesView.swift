import SwiftUI
import PhotosUI
import ChiffresCore

struct IOSExpensesView: View {
    @Environment(IOSAppState.self) private var appState
    let onScanReceipt: () -> Void
    let onImportPDF: () -> Void

    @State private var filter: ExpenseFilter = .all
    @State private var searchText: String = ""
    @State private var editingExpense: Expense?
    @State private var showManualAdd: Bool = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var photoCapturePayload: CapturedReceiptPayload?

    enum ExpenseFilter: String, CaseIterable, Identifiable {
        case all = "All", needsReview = "Needs Review"
        var id: String { rawValue }
    }

    private var filteredExpenses: [Expense] {
        let cal = Calendar.current
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return appState.expenses.filter { exp in
            if filter == .needsReview && !exp.needsReview { return false }
            if filter == .all && cal.component(.year, from: exp.expenseDate) != appState.selectedYear && !exp.needsReview { return false }
            if !q.isEmpty {
                let catName = appState.category(for: exp.categoryId)?.name.lowercased() ?? ""
                return exp.label.lowercased().contains(q) || exp.notes.lowercased().contains(q) || catName.contains(q)
            }
            return true
        }
    }

    private var yearAllCount: Int {
        let cal = Calendar.current
        return appState.expenses.filter {
            $0.needsReview || cal.component(.year, from: $0.expenseDate) == appState.selectedYear
        }.count
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Filter", selection: $filter) {
                        Text("\(String(appState.selectedYear)) (\(yearAllCount))").tag(ExpenseFilter.all)
                        Text("Needs Review (\(appState.needsReviewCount))").tag(ExpenseFilter.needsReview)
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                }

                if filteredExpenses.isEmpty {
                    ContentUnavailableView(
                        filter == .needsReview ? "All Caught Up" : "No Expenses",
                        systemImage: filter == .needsReview ? "checkmark.circle" : "receipt",
                        description: Text("Scan a receipt, import a PDF, or share a supplier invoice from Mail.")
                    )
                    .listRowBackground(Color.clear)
                } else {
                    ForEach(filteredExpenses) { exp in
                        IOSExpenseRow(expense: exp) { editingExpense = exp }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) { appState.deleteExpense(exp) } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                    }
                }
            }
            .searchable(text: $searchText, prompt: "Search supplier, category, notes")
            .navigationTitle("Expenses")
            .refreshable { await appState.reloadAsync() }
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
}

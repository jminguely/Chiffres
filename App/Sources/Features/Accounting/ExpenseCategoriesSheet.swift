import SwiftUI
import ChiffresCore

/// Clean sheet for managing expense categories from the Expenses workspace.
struct ExpenseCategoriesSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var newName: String = ""
    @State private var selectedHex: String = "#E54328"

    private let paletteHexes: [String] = [
        "#E54328", "#3B82F6", "#8B5CF6", "#06B6D4",
        "#F59E0B", "#10B981", "#64748B", "#EC4899", "#14B8A6"
    ]

    private var activeCategories: [ExpenseCategory] {
        appState.expenseCategories.filter { !$0.archived }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Expense Categories")
                        .font(.headline)
                    Text("Used for expense tracking, receipt suggestions, and Grand Livre summaries.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(16)

            Divider().overlay(ChiffresTheme.hairline)

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    TextField("New category name…", text: $newName)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { addCategory() }
                    Button("Add") { addCategory() }
                        .buttonStyle(.borderedProminent)
                        .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                }

                HStack(spacing: 8) {
                    ForEach(paletteHexes, id: \.self) { hex in
                        Button {
                            selectedHex = hex
                        } label: {
                            Circle()
                                .fill(Color(hex: hex))
                                .frame(width: 20, height: 20)
                                .overlay(
                                    Circle()
                                        .strokeBorder(Color.primary, lineWidth: selectedHex == hex ? 2 : 0)
                                        .padding(-2)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
            }
            .padding(16)
            .background(ChiffresTheme.surfaceSubtle.opacity(0.45))

            Divider().overlay(ChiffresTheme.hairline)

            List {
                ForEach(activeCategories) { cat in
                    let usedCount = appState.expenses.filter { $0.categoryId == cat.id }.count
                    HStack(spacing: 10) {
                        Circle().fill(Color(hex: cat.colorHex)).frame(width: 10, height: 10)
                        Text(cat.name).fontWeight(.medium)
                        Spacer()
                        Text("\(usedCount)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(ChiffresTheme.surfaceSubtle, in: Capsule())
                        Button(role: .destructive) {
                            archiveOrDelete(cat, usedCount: usedCount)
                        } label: {
                            Image(systemName: usedCount > 0 ? "archivebox" : "trash")
                        }
                        .buttonStyle(.borderless)
                        .help(usedCount > 0 ? "Archive category" : "Delete category")
                    }
                    .padding(.vertical, 2)
                }
            }
            .listStyle(.inset)
        }
        .frame(width: 460, height: 480)
    }

    private func addCategory() {
        guard let store = appState.store else { return }
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let nextOrder = (appState.expenseCategories.map(\.sortOrder).max() ?? 0) + 1
        do {
            try store.saveExpenseCategory(ExpenseCategory(name: trimmed, sortOrder: nextOrder, colorHex: selectedHex))
            newName = ""
            appState.reloadAll()
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func archiveOrDelete(_ cat: ExpenseCategory, usedCount: Int) {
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
}

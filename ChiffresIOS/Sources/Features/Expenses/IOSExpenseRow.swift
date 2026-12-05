import SwiftUI
import ChiffresCore

struct IOSExpenseRow: View {
    @Environment(IOSAppState.self) private var appState
    let expense: Expense
    let onTap: () -> Void

    var body: some View {
        let cat = appState.category(for: expense.categoryId)
        let atts = appState.attachments(for: expense.id)
        Button(action: onTap) {
            HStack(spacing: 12) {
                Circle().fill(Color(hex: cat?.colorHex ?? "#94A3B8")).frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(expense.label.isEmpty ? "Untitled Receipt" : expense.label)
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
                        if expense.needsReview {
                            Text("Pending").font(.caption2.weight(.semibold)).foregroundStyle(ChiffresTheme.warning)
                                .padding(.horizontal, 6).padding(.vertical, 1)
                                .background(ChiffresTheme.warning.opacity(0.14), in: Capsule())
                        }
                    }
                    HStack(spacing: 6) {
                        Text(SwissFormat.date(expense.expenseDate))
                        if let cat { Text("• \(cat.name)") }
                        if !atts.isEmpty { Label("\(atts.count)", systemImage: "paperclip") }
                    }.font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(expense.amountDecimal > 0 ? SwissFormat.amount(expense.amountDecimal, currency: "CHF") : "—")
                        .font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(.primary)
                    if let oa = expense.originalAmountDecimal, let oc = expense.originalCurrency, oc.uppercased() != "CHF" {
                        Text(SwissFormat.amount(oa, currency: oc)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

import SwiftUI
import ChiffresCore

struct IOSDashboardOpenInvoicesCard: View {
    @Environment(IOSAppState.self) private var appState
    let onSeeAll: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Open Invoices (\(appState.pendingInvoices.count))").font(.headline)
                Spacer()
                Button("See All", action: onSeeAll).font(.subheadline)
            }
            if appState.pendingInvoices.isEmpty {
                Text("All invoices are paid.")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(14)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                VStack(spacing: 0) {
                    let top = Array(appState.pendingInvoices.prefix(5))
                    ForEach(Array(top.enumerated()), id: \.element.id) { idx, doc in
                        NavigationLink { IOSDocumentDetailView(documentId: doc.id) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(appState.clientName(for: doc.clientId))
                                        .font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                                    Text("\(doc.number) • Due \(doc.dueDate.map { SwissFormat.date($0) } ?? "—")")
                                        .font(.caption).foregroundStyle(doc.isOverdue() ? .red : .secondary)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 3) {
                                    Text(SwissFormat.amount(doc.balanceDecimal, currency: doc.currencyCode))
                                        .font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(.primary)
                                    DocumentStatusPill(document: doc)
                                }
                            }.padding(14)
                        }
                        if idx < top.count - 1 { Divider().padding(.leading, 14) }
                    }
                }
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }
}

import SwiftUI
import ChiffresCore

struct IOSDashboardOpenInvoicesCard: View {
    @Environment(IOSAppState.self) private var appState
    let onSeeAll: () -> Void

    private var openTotalCHF: Decimal {
        appState.pendingInvoices.reduce(Decimal.zero) { $0 + $1.balanceInCHF }.rounded(scale: 2)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Open Invoices")
                    .font(.headline)
                if !appState.pendingInvoices.isEmpty {
                    Text(SwissFormat.amount(openTotalCHF, currency: "CHF"))
                        .font(.subheadline.weight(.medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("See All", action: onSeeAll)
                    .font(.subheadline.weight(.medium))
            }

            if appState.pendingInvoices.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(ChiffresTheme.positive)
                    Text("All invoices are paid.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .chiffresSurface(cornerRadius: 16)
            } else {
                VStack(spacing: 0) {
                    let top = Array(appState.pendingInvoices.prefix(5))
                    ForEach(Array(top.enumerated()), id: \.element.id) { idx, doc in
                        NavigationLink { IOSDocumentDetailView(documentId: doc.id) } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(appState.clientName(for: doc.clientId))
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    let metaParts = [
                                        doc.number.isEmpty ? nil : doc.number,
                                        doc.dueDate.map { "Due \(SwissFormat.date($0))" }
                                    ].compactMap { $0 }
                                    Text(metaParts.joined(separator: " • "))
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(doc.isOverdue() ? ChiffresTheme.critical : .secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 8)
                                VStack(alignment: .trailing, spacing: 4) {
                                    Text(SwissFormat.amount(doc.balanceDecimal, currency: doc.currencyCode))
                                        .font(.subheadline.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(.primary)
                                    DocumentStatusPill(document: doc)
                                }
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if idx < top.count - 1 {
                            Divider()
                                .overlay(ChiffresTheme.hairline)
                                .padding(.leading, 16)
                        }
                    }
                }
                .chiffresSurface(cornerRadius: 16)
            }
        }
    }
}

import SwiftUI
import ChiffresCore

struct IOSDashboardView: View {
    @Environment(IOSAppState.self) private var appState
    let onScanReceipt: () -> Void
    let onImportPDF: () -> Void
    let onLogTime: () -> Void
    let onOpenNeedsReview: () -> Void
    let onOpenInvoices: () -> Void

    private let gridCols = [GridItem(.adaptive(minimum: 155), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 10) {
                        Button(action: onScanReceipt) {
                            Label("Scan", systemImage: "doc.viewfinder.fill")
                                .fontWeight(.semibold).frame(maxWidth: .infinity).padding(.vertical, 12)
                        }
                        .buttonStyle(.borderedProminent)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                        Button(action: onLogTime) {
                            Label("Log Time", systemImage: "clock.badge.plus")
                                .fontWeight(.semibold).frame(maxWidth: .infinity).padding(.vertical, 12)
                        }
                        .buttonStyle(.bordered)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .disabled(appState.clients.filter { !$0.archived }.isEmpty)

                        Button(action: onImportPDF) {
                            Image(systemName: "square.and.arrow.down")
                                .fontWeight(.semibold).padding(.vertical, 12).padding(.horizontal, 4)
                        }
                        .buttonStyle(.bordered)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .accessibilityLabel("Import PDF")
                    }

                    if appState.needsReviewCount > 0 {
                        Button(action: onOpenNeedsReview) {
                            HStack(spacing: 12) {
                                Image(systemName: "tray.full.fill").font(.title3).foregroundStyle(.orange)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(appState.needsReviewCount) Receipt(s) Need Review")
                                        .font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                                    Text("Tap to fill missing amount or category").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                            }
                            .padding(14)
                            .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Fiscal Year \(String(appState.selectedYear))").font(.headline)
                            Spacer()
                            if appState.availableYears.count > 1 {
                                Picker("Year", selection: Binding(get: { appState.selectedYear }, set: { appState.selectedYear = $0 })) {
                                    ForEach(appState.availableYears, id: \.self) { Text(String($0)).tag($0) }
                                }.pickerStyle(.menu)
                            }
                        }
                        LazyVGrid(columns: gridCols, spacing: 12) {
                            IOSMetricCard(title: "Recettes", value: SwissFormat.amount(appState.ytdIncomeCHF, currency: "CHF"), icon: "arrow.down.left.circle.fill", tint: .green)
                            IOSMetricCard(title: "Dépenses", value: SwissFormat.amount(appState.ytdExpensesCHF, currency: "CHF"), icon: "arrow.up.right.circle.fill", tint: .red)
                            IOSMetricCard(title: "Bénéfice Net", value: SwissFormat.amount(appState.ytdNetProfitCHF, currency: "CHF"), icon: "equal.circle.fill", tint: .blue)
                            IOSMetricCard(
                                title: "Open Invoices",
                                value: SwissFormat.amount(appState.pendingInvoices.reduce(Decimal.zero) { $0 + $1.balanceInCHF }, currency: "CHF"),
                                icon: "clock.badge.exclamationmark",
                                tint: appState.overdueInvoices.isEmpty ? .orange : .red
                            )
                        }
                    }

                    IOSDashboardOpenInvoicesCard(onSeeAll: onOpenInvoices)
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(appState.profile.displayName.isEmpty ? "Chiffres" : appState.profile.displayName)
            .refreshable { await appState.reloadAsync() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    if !appState.pendingInboxEvents.isEmpty {
                        Label("\(appState.pendingInboxEvents.count) queued", systemImage: "icloud.and.arrow.up")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

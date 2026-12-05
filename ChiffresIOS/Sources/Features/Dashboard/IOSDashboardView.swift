import SwiftUI
import ChiffresCore

struct IOSDashboardView: View {
    @Environment(IOSAppState.self) private var appState
    let onScanReceipt: () -> Void
    let onImportPDF: () -> Void
    let onLogTime: () -> Void
    let onOpenTimeLog: () -> Void
    let onOpenNeedsReview: () -> Void
    let onOpenInvoices: () -> Void

    private var hasActiveClients: Bool {
        appState.clients.contains(where: { !$0.archived })
    }

    private var expenseRatio: Double {
        let inc = NSDecimalNumber(decimal: max(0, appState.ytdIncomeCHF)).doubleValue
        let exp = NSDecimalNumber(decimal: max(0, appState.ytdExpensesCHF)).doubleValue
        let total = inc + exp
        guard total > 0 else { return 0 }
        return min(1, max(0, exp / total))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    actionDock

                    if appState.needsReviewCount > 0 {
                        needsReviewBanner
                    }

                    ledgerSummaryCard

                    IOSDashboardOpenInvoicesCard(onSeeAll: onOpenInvoices)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(ChiffresTheme.canvas)
            .navigationTitle(appState.profile.displayName.isEmpty ? "Chiffres" : appState.profile.displayName)
            .refreshable { await appState.reloadAsync() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    if !appState.pendingInboxEvents.isEmpty {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(ChiffresTheme.vermilion)
                                .frame(width: 6, height: 6)
                            Text("\(appState.pendingInboxEvents.count) syncing")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(ChiffresTheme.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(ChiffresTheme.hairline, lineWidth: 0.5))
                    }
                }
            }
        }
    }

    private var actionDock: some View {
        HStack(spacing: 10) {
            Button(action: onScanReceipt) {
                Label("Scan Receipt", systemImage: "doc.viewfinder")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 48)
                    .background(ChiffresTheme.vermilion, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)

            Button(action: onLogTime) {
                Label("Log Time", systemImage: "clock")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(hasActiveClients ? .primary : .tertiary)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 48)
                    .chiffresSurface(cornerRadius: 14)
            }
            .buttonStyle(.plain)
            .disabled(!hasActiveClients)

            Button(action: onImportPDF) {
                Image(systemName: "square.and.arrow.down")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 48, height: 48)
                    .chiffresSurface(cornerRadius: 14)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Import PDF")
        }
    }

    private var needsReviewBanner: some View {
        Button(action: onOpenNeedsReview) {
            HStack(spacing: 12) {
                Image(systemName: "tray.full.fill")
                    .font(.body)
                    .foregroundStyle(ChiffresTheme.warning)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(appState.needsReviewCount) Pending Receipt\(appState.needsReviewCount == 1 ? "" : "s")")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text("Review and approve for Grand Livre")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(14)
            .background(ChiffresTheme.warning.opacity(0.11), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(ChiffresTheme.warning.opacity(0.28), lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
    }

    private var ledgerSummaryCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Net Profit")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                if appState.availableYears.count > 1 {
                    Menu {
                        ForEach(appState.availableYears, id: \.self) { yr in
                            Button {
                                appState.selectedYear = yr
                            } label: {
                                if yr == appState.selectedYear {
                                    Label(String(yr), systemImage: "checkmark")
                                } else {
                                    Text(String(yr))
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text("FY \(String(appState.selectedYear))")
                                .font(.caption.weight(.semibold).monospacedDigit())
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.caption2.weight(.semibold))
                        }
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(ChiffresTheme.surfaceSubtle, in: Capsule())
                    }
                } else {
                    Text("FY \(String(appState.selectedYear))")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(ChiffresTheme.surfaceSubtle, in: Capsule())
                }
            }

            Text(SwissFormat.amount(appState.ytdNetProfitCHF, currency: "CHF"))
                .font(.system(.largeTitle, design: .default, weight: .bold).monospacedDigit())
                .foregroundStyle(.primary)
                .minimumScaleFactor(0.75)
                .lineLimit(1)

            // Proportional Revenue vs Expense Swiss ledger rule
            if appState.ytdIncomeCHF > 0 || appState.ytdExpensesCHF > 0 {
                GeometryReader { geo in
                    let w = geo.size.width
                    let expW = max(appState.ytdExpensesCHF > 0 ? 4 : 0, w * expenseRatio)
                    let incW = max(0, w - expW - (expW > 0 ? 3 : 0))
                    HStack(spacing: 3) {
                        if incW > 0 {
                            Capsule()
                                .fill(ChiffresTheme.positive)
                                .frame(width: incW)
                        }
                        if expW > 0 {
                            Capsule()
                                .fill(ChiffresTheme.vermilion)
                                .frame(width: expW)
                        }
                    }
                }
                .frame(height: 4)
            }

            Divider()
                .overlay(ChiffresTheme.hairline)

            HStack(spacing: 0) {
                ledgerColumn(
                    label: "Revenue",
                    value: SwissFormat.amount(appState.ytdIncomeCHF, currency: "CHF"),
                    dotColor: ChiffresTheme.positive
                )
                Divider()
                    .frame(height: 30)
                    .overlay(ChiffresTheme.hairline)
                    .padding(.horizontal, 10)

                ledgerColumn(
                    label: "Expenses",
                    value: SwissFormat.amount(appState.ytdExpensesCHF, currency: "CHF"),
                    dotColor: ChiffresTheme.vermilion
                )
                Divider()
                    .frame(height: 30)
                    .overlay(ChiffresTheme.hairline)
                    .padding(.horizontal, 10)

                Button(action: onOpenTimeLog) {
                    ledgerColumn(
                        label: "Unbilled",
                        value: SwissFormat.duration(appState.unbilledTimeSeconds),
                        dotColor: ChiffresTheme.info
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .chiffresSurface(cornerRadius: 16)
    }

    private func ledgerColumn(label: String, value: String, dotColor: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 6, height: 6)
                Text(label)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(value)
                .font(.footnote.weight(.semibold).monospacedDigit())
                .foregroundStyle(.primary)
                .minimumScaleFactor(0.75)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

import SwiftUI
import Charts
import AppKit
import ChiffresCore
import ChiffresPDF

struct DashboardView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headerBar

                if appState.needsReviewExpensesCount > 0 {
                    HStack(spacing: 10) {
                        Image(systemName: "tray.full.fill")
                            .foregroundStyle(ChiffresTheme.warning)
                        Text("\(appState.needsReviewExpensesCount) pending receipt\(appState.needsReviewExpensesCount == 1 ? "" : "s") from companion awaiting review.")
                            .font(.callout.weight(.medium))
                        Spacer()
                        Button("Review in Expenses") {
                            appState.selectedSection = .expenses
                        }
                        .buttonStyle(.chiffresSecondaryCompact)
                    }
                    .padding(12)
                    .background(ChiffresTheme.warning.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(ChiffresTheme.warning.opacity(0.28), lineWidth: 1))
                }

                if let dash = appState.dashboard {
                    // Row 1: Top Financial & Actionable KPI Cards
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 14)], spacing: 14) {
                        KPICardView(
                            title: "Pending Payments",
                            value: SwissFormat.amount(dash.pendingTotalCHF, currency: "CHF"),
                            subtitle: "\(dash.pendingInvoices.count) open invoice(s)",
                            icon: "clock.badge.exclamationmark"
                        )
                        KPICardView(
                            title: "Overdue Invoices",
                            value: SwissFormat.amount(dash.overdueTotalCHF, currency: "CHF"),
                            subtitle: dash.overdueInvoices.isEmpty ? "All caught up" : "\(dash.overdueInvoices.count) invoice(s) past due",
                            icon: "exclamationmark.triangle.fill",
                            tint: ChiffresTheme.critical,
                            emphasizeAccent: !dash.overdueInvoices.isEmpty
                        )
                        KPICardView(
                            title: "YTD Revenue (\(dash.year))",
                            value: SwissFormat.amount(dash.ytdIncomeCHF, currency: "CHF"),
                            subtitle: "Prev year: \(SwissFormat.amount(dash.previousYearIncomeCHF, currency: "CHF"))",
                            icon: "arrow.down.left.circle.fill"
                        )
                        KPICardView(
                            title: "YTD Net Profit (\(dash.year))",
                            value: SwissFormat.amount(dash.ytdNetProfitCHF, currency: "CHF"),
                            subtitle: "Expenses: \(SwissFormat.amount(dash.ytdExpensesCHF, currency: "CHF"))",
                            icon: "chart.line.uptrend.xyaxis"
                        )
                        if dash.activeVouchersCount > 0 || dash.redeemedVouchersCount > 0 {
                            Button {
                                appState.selectedSection = .vouchers
                            } label: {
                                KPICardView(
                                    title: "Active Vouchers",
                                    value: SwissFormat.amount(dash.activeVouchersCHF, currency: "CHF"),
                                    subtitle: "\(dash.activeVouchersCount) open (\(dash.pendingVouchersCount) pending) • \(dash.redeemedVouchersCount) used",
                                    icon: "giftcard"
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    // Row 2: Monthly YoY Revenue Chart + Estimate Pipeline
                    HStack(alignment: .top, spacing: 16) {
                        monthlyRevenueChartCard(dash)
                            .frame(maxWidth: .infinity)
                        estimatePipelineCard(dash)
                            .frame(width: 340)
                    }

                    // Row 3: Actionable Pending/Overdue Invoices + Unbilled Tracked Hours
                    HStack(alignment: .top, spacing: 16) {
                        pendingInvoicesCard(dash)
                            .frame(maxWidth: .infinity)
                        unbilledTimeCard(dash)
                            .frame(width: 340)
                    }

                    // Row 4: Upcoming Recurring Renewals + Top Clients Breakdown
                    HStack(alignment: .top, spacing: 16) {
                        upcomingRecurringCard(dash)
                            .frame(maxWidth: .infinity)
                        topClientsCard(dash)
                            .frame(maxWidth: .infinity)
                    }
                } else {
                    ContentUnavailableView("Loading Dashboard...", systemImage: "chart.bar")
                }
            }
            .padding(20)
        }
        .background(ChiffresTheme.canvas)
    }

    // MARK: - Header Bar

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Dashboard")
                    .font(.largeTitle.weight(.bold))
                Text(appState.profile.displayName.isEmpty ? "Welcome to Chiffres" : appState.profile.displayName)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()

            if let years = appState.dashboard?.availableYears, !years.isEmpty {
                Picker("Year", selection: Binding(
                    get: { appState.selectedYear },
                    set: { appState.selectYear($0) }
                )) {
                    ForEach(years, id: \.self) { yr in
                        Text(String(yr)).tag(yr)
                    }
                }
                .frame(width: 100)
            }

            Button {
                exportFiscalYear()
            } label: {
                Label("Export \(String(appState.selectedYear))", systemImage: "folder.badge.plus")
            }
            .buttonStyle(.chiffresSecondary)

            Button {
                appState.createQuickDocument(kind: .estimate)
            } label: {
                Label("Estimate", systemImage: "plus")
            }
            .buttonStyle(.chiffresSecondary)

            Button {
                appState.createQuickDocument(kind: .invoice)
            } label: {
                Label("Invoice", systemImage: "plus")
            }
            .buttonStyle(.chiffresPrimary)
        }
    }

    // MARK: - Widget 1: Monthly YoY Revenue Chart

    private func monthlyRevenueChartCard(_ dash: DashboardSnapshot) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Monthly Revenue (\(String(dash.year)) vs \(String(dash.year - 1)))")
                        .font(.headline)
                    Spacer()
                    HStack(spacing: 12) {
                        Label(String(dash.year), systemImage: "circle.fill").foregroundStyle(ChiffresTheme.vermilion)
                        Label(String(dash.year - 1), systemImage: "circle.fill").foregroundStyle(.secondary.opacity(0.5))
                    }
                    .font(.caption)
                }

                Chart {
                    ForEach(dash.monthlySeries) { pt in
                        BarMark(
                            x: .value("Month", pt.monthLabel),
                            y: .value("Previous Year", pt.previousYearCHF.doubleValue)
                        )
                        .foregroundStyle(Color.secondary.opacity(0.28))
                        .position(by: .value("Series", "Previous"))

                        BarMark(
                            x: .value("Month", pt.monthLabel),
                            y: .value("Current Year", pt.currentYearCHF.doubleValue)
                        )
                        .foregroundStyle(ChiffresTheme.vermilion)
                        .position(by: .value("Series", "Current"))
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading)
                }
                .frame(height: 220)
            }
            .padding(6)
        }
    }

    // MARK: - Widget 2: Estimate Pipeline

    private func estimatePipelineCard(_ dash: DashboardSnapshot) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Estimate Pipeline")
                        .font(.headline)
                    Spacer()
                    Button("View All") { appState.selectedSection = .estimates }
                        .buttonStyle(.chiffresLink)
                        .font(.caption.weight(.medium))
                }

                pipelineRow(title: "Drafted", count: dash.draftEstimates.count, amount: dash.draftEstimatesCHF, color: ChiffresTheme.inkTertiary)
                pipelineRow(title: "Sent (Awaiting Reply)", count: dash.sentEstimates.count, amount: dash.sentEstimatesCHF, color: ChiffresTheme.inkSecondary)
                pipelineRow(title: "Validated (Ready to Bill)", count: dash.validatedEstimates.count, amount: dash.validatedEstimatesCHF, color: ChiffresTheme.inkPrimary)

                Divider()

                let activeEstimates = (dash.draftEstimates + dash.sentEstimates + dash.validatedEstimates).prefix(4)
                if activeEstimates.isEmpty {
                    Text("No active estimates.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(activeEstimates)) { est in
                        HStack {
                            Button("\(est.number.isEmpty ? "Draft" : est.number) • \(appState.clientName(for: est.clientId))") {
                                appState.selectedSection = .estimates
                                appState.selectedDocumentId = est.id
                            }
                            .buttonStyle(.chiffresLink)
                            .lineLimit(1)
                            Spacer()
                            Text(SwissFormat.amount(est.totalDecimal, currency: est.currencyCode))
                                .font(.caption.monospacedDigit())
                        }
                    }
                }
            }
            .padding(6)
        }
    }

    private func pipelineRow(title: String, count: Int, amount: Decimal, color: Color) -> some View {
        HStack {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(title).font(.callout)
            Text("(\(count))").font(.caption).foregroundStyle(.secondary)
            Spacer()
            Text(SwissFormat.amount(amount, currency: "CHF"))
                .font(.callout.weight(.semibold).monospacedDigit())
        }
    }

    // MARK: - Widget 3: Pending & Overdue Invoices

    private func pendingInvoicesCard(_ dash: DashboardSnapshot) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Actionable Open Invoices (\(dash.pendingInvoices.count))")
                        .font(.headline)
                    Spacer()
                    Button("View All") { appState.selectedSection = .invoices }
                        .buttonStyle(.chiffresLink)
                        .font(.caption.weight(.medium))
                }

                if dash.pendingInvoices.isEmpty {
                    Label("All sent invoices are paid!", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(ChiffresTheme.positive)
                        .padding(.vertical, 12)
                } else {
                    VStack(spacing: 8) {
                        ForEach(dash.pendingInvoices.prefix(8)) { inv in
                            HStack(spacing: 10) {
                                Button(inv.number.isEmpty ? "Draft" : inv.number) {
                                    appState.selectedSection = .invoices
                                    appState.selectedDocumentId = inv.id
                                }
                                .buttonStyle(.chiffresLink)
                                .font(.callout.weight(.semibold).monospacedDigit())

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(appState.clientName(for: inv.clientId))
                                        .font(.callout)
                                        .lineLimit(1)
                                    if let due = inv.dueDate {
                                        Text("Due \(SwissFormat.date(due))")
                                            .font(.caption2)
                                            .foregroundStyle(inv.isOverdue() ? ChiffresTheme.critical : ChiffresTheme.inkSecondary)
                                    }
                                }
                                Spacer()
                                DocumentStatusBadge(document: inv)
                                Text(SwissFormat.amount(inv.balanceDecimal, currency: inv.currencyCode))
                                    .font(.callout.weight(.semibold).monospacedDigit())
                                Button("Mark Paid") { quickMarkPaid(inv) }
                                    .buttonStyle(.chiffresSecondaryCompact)
                            }
                            Divider()
                        }
                    }
                }
            }
            .padding(6)
        }
    }

    // MARK: - Widget 4: Unbilled Tracked Hours

    private func unbilledTimeCard(_ dash: DashboardSnapshot) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Unbilled Time")
                        .font(.headline)
                    Spacer()
                    Button("Open Time Log") { appState.selectedSection = .timeLog }
                        .buttonStyle(.chiffresLink)
                        .font(.caption.weight(.medium))
                }

                HStack {
                    Text(SwissFormat.duration(dash.unbilledTotalSeconds))
                        .font(.title3.weight(.bold).monospacedDigit())
                    Spacer()
                    Text(SwissFormat.amount(dash.unbilledEstimatedCHF, currency: "CHF"))
                        .font(.callout.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                if dash.unbilledByProject.isEmpty {
                    Text("No unbilled hours waiting to be invoiced.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 6)
                } else {
                    Divider()
                    ForEach(dash.unbilledByProject.prefix(5)) { summary in
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(summary.clientName).font(.callout).lineLimit(1)
                                Text(summary.projectName).font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 1) {
                                Text(SwissFormat.duration(summary.totalSeconds)).font(.caption.weight(.semibold).monospacedDigit())
                                Text(SwissFormat.amount(summary.estimatedCHF, currency: "CHF")).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .padding(6)
        }
    }

    // MARK: - Widget 5: Upcoming Recurring Renewals

    private func upcomingRecurringCard(_ dash: DashboardSnapshot) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Upcoming Recurring Renewals (60d)")
                        .font(.headline)
                    Spacer()
                    Button("Manage") { appState.selectedSection = .recurring }
                        .buttonStyle(.chiffresLink)
                        .font(.caption.weight(.medium))
                }

                if dash.upcomingRecurring.isEmpty {
                    Text("No recurring renewals due in the next 60 days.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 8)
                } else {
                    ForEach(dash.upcomingRecurring.prefix(5)) { tmpl in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(tmpl.name).font(.callout.weight(.medium))
                                Text("\(appState.clientName(for: tmpl.clientId)) • Due \(SwissFormat.date(tmpl.nextDueDate))")
                                    .font(.caption2)
                                    .foregroundStyle(tmpl.nextDueDate < Date() ? ChiffresTheme.warning : ChiffresTheme.inkSecondary)
                            }
                            Spacer()
                            Text(SwissFormat.amount(tmpl.estimatedTotal, currency: tmpl.currencyCode))
                                .font(.caption.monospacedDigit())
                            Button("Generate Draft") {
                                generateRecurring(tmpl)
                            }
                            .buttonStyle(.chiffresSecondaryCompact)
                        }
                    }
                }
            }
            .padding(6)
        }
    }

    // MARK: - Widget 6: Top Clients Breakdown

    private func topClientsCard(_ dash: DashboardSnapshot) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                Text("Top Clients (\(String(dash.year)))")
                    .font(.headline)

                if dash.topClients.isEmpty {
                    Text("No paid revenue recorded for \(String(dash.year)) yet.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 8)
                } else {
                    VStack(spacing: 8) {
                        ForEach(dash.topClients.prefix(6)) { client in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(client.clientName).font(.callout).lineLimit(1)
                                    Spacer()
                                    Text(SwissFormat.amount(client.totalCHF, currency: "CHF"))
                                        .font(.callout.weight(.semibold).monospacedDigit())
                                    Text(String(format: "%.0f%%", client.sharePercent))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .frame(width: 32, alignment: .trailing)
                                }
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(ChiffresTheme.surfaceSubtle)
                                        Capsule().fill(ChiffresTheme.inkPrimary.opacity(0.85))
                                            .frame(width: max(4, geo.size.width * CGFloat(client.sharePercent / 100.0)))
                                    }
                                }
                                .frame(height: 5)
                            }
                        }
                    }
                }
            }
            .padding(6)
        }
    }

    // MARK: - Actions

    private func quickMarkPaid(_ invoice: Document) {
        guard let store = appState.store else { return }
        do {
            _ = try store.logPayment(documentId: invoice.id, amount: invoice.balanceDecimal, paymentDate: Date())
            appState.reloadAll()
            appState.showToast("Invoice \(invoice.number) marked paid")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func generateRecurring(_ template: RecurringTemplate) {
        guard let store = appState.store else { return }
        do {
            let doc = try store.generateInvoice(fromRecurringId: template.id)
            appState.reloadAll()
            appState.selectedSection = .invoices
            appState.selectedDocumentId = doc.id
            appState.showToast("Generated Draft Invoice \(doc.number)")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func exportFiscalYear() {
        guard let store = appState.store else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.message = "Choose a destination folder for your \(appState.selectedYear) fiscal bookkeeping export"
        if panel.runModal() == .OK, let dest = panel.url {
            do {
                let res = try FiscalYearExporter.export(year: appState.selectedYear, to: dest, store: store, package: appState.package)
                appState.showToast("Exported \(res.exportedInvoicePDFCount) PDFs + Grand Livre to \(res.destinationURL.lastPathComponent)/")
                NSWorkspace.shared.open(res.destinationURL)
            } catch {
                appState.errorAlertMessage = error.localizedDescription
            }
        }
    }
}

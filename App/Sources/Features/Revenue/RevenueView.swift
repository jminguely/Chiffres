import SwiftUI
import Charts
import AppKit
import UniformTypeIdentifiers
import ChiffresCore

struct RevenueView: View {
    @Environment(AppState.self) private var appState

    @State private var snapshot: RevenueSnapshot?
    @State private var errorMessage: String?
    @State private var selectedPreset: RevenuePeriodPreset = .year
    @State private var selectedYear = Calendar.current.component(.year, from: Date())
    @State private var selectedClientId: String?
    @State private var customStart = Calendar.current.date(
        from: DateComponents(
            year: Calendar.current.component(.year, from: Date()),
            month: 1,
            day: 1
        )
    ) ?? Date()
    @State private var customEnd = Date()
    @State private var granularityChoice: RevenueGranularityChoice = .automatic
    @State private var pageIndex = 0
    @State private var showAllClients = false
    @State private var chartSelection: Date?

    private let pageSize = 50

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                filters

                if let errorMessage {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(ChiffresTheme.critical)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Revenue could not be calculated")
                                .font(.headline)
                            Text(errorMessage)
                                .font(.callout)
                                .foregroundStyle(ChiffresTheme.inkSecondary)
                            Button("Retry") { refresh() }
                                .buttonStyle(.chiffresLink)
                        }
                        Spacer()
                    }
                    .padding(14)
                    .chiffresCard()
                } else if let snapshot {
                    kpiStrip(snapshot)
                    revenueChart(snapshot)

                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: 16) {
                            clientRanking(snapshot)
                                .frame(width: 310)
                            paymentLedger(snapshot)
                                .frame(maxWidth: .infinity)
                        }

                        VStack(alignment: .leading, spacing: 16) {
                            clientRanking(snapshot)
                            paymentLedger(snapshot)
                        }
                    }
                } else {
                    ProgressView("Calculating revenue…")
                        .frame(maxWidth: .infinity, minHeight: 240)
                }
            }
            .padding(20)
        }
        .background(ChiffresTheme.canvas)
        .onAppear { refresh() }
        .onChange(of: selectedPreset) { resetAndRefresh() }
        .onChange(of: selectedYear) { resetAndRefresh() }
        .onChange(of: selectedClientId) { resetAndRefresh() }
        .onChange(of: customStart) { if selectedPreset == .custom { resetAndRefresh() } }
        .onChange(of: customEnd) { if selectedPreset == .custom { resetAndRefresh() } }
        .onChange(of: granularityChoice) { resetAndRefresh() }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Revenue")
                    .font(.largeTitle.weight(.bold))
                Text(periodSubtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                exportCSV()
            } label: {
                Label("Export CSV", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.chiffresPrimary)
            .disabled(snapshot?.payments.isEmpty != false)
        }
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Picker("Period", selection: $selectedPreset) {
                    ForEach(RevenuePeriodPreset.allCases) { preset in
                        Text(preset.title).tag(preset)
                    }
                }
                .frame(width: 145)

                if selectedPreset == .year {
                    Picker("Year", selection: $selectedYear) {
                        ForEach(availableYears, id: \.self) { year in
                            Text(String(year)).tag(year)
                        }
                    }
                    .frame(width: 90)
                }

                Picker("Client", selection: $selectedClientId) {
                    Text("All Clients").tag(Optional<String>.none)
                    ForEach(appState.clients.sorted(by: { $0.displayName < $1.displayName })) { client in
                        Text(client.displayName).tag(Optional(client.id))
                    }
                }
                .frame(minWidth: 210, maxWidth: 280)

                Picker("Granularity", selection: $granularityChoice) {
                    ForEach(RevenueGranularityChoice.allCases) { choice in
                        Text(choice.title).tag(choice)
                    }
                }
                .frame(width: 125)

                Spacer()

                if selectedClientId != nil || selectedPreset != .year || granularityChoice != .automatic {
                    Button("Reset") {
                        selectedPreset = .year
                        selectedClientId = nil
                        granularityChoice = .automatic
                    }
                    .buttonStyle(.chiffresSecondaryCompact)
                }
            }

            if selectedPreset == .custom {
                HStack(spacing: 12) {
                    DatePicker("From", selection: $customStart, displayedComponents: .date)
                        .frame(width: 180)
                    DatePicker("Through", selection: $customEnd, displayedComponents: .date)
                        .frame(width: 180)
                    Spacer()
                    Text("Compared with the previous period of equal length")
                        .font(.caption)
                        .foregroundStyle(ChiffresTheme.inkSecondary)
                }
            }
        }
        .padding(14)
        .chiffresCard()
    }

    private func kpiStrip(_ snapshot: RevenueSnapshot) -> some View {
        HStack(spacing: 0) {
            kpi(
                title: "Collected HT",
                value: SwissFormat.amount(snapshot.metrics.collectedNetCHF, currency: "CHF"),
                detail: "TTC \(SwissFormat.amount(snapshot.metrics.collectedGrossCHF, currency: "CHF"))",
                current: snapshot.metrics.collectedNetCHF,
                comparison: snapshot.comparison.collectedNetCHF
            )
            Divider()
            kpi(
                title: "Invoiced HT",
                value: SwissFormat.amount(snapshot.metrics.invoicedNetCHF, currency: "CHF"),
                detail: "\(snapshot.metrics.invoiceCount) issued invoice\(snapshot.metrics.invoiceCount == 1 ? "" : "s")",
                current: snapshot.metrics.invoicedNetCHF,
                comparison: snapshot.comparison.invoicedNetCHF
            )
            Divider()
            kpi(
                title: "Outstanding",
                value: SwissFormat.amount(snapshot.metrics.outstandingCHF, currency: "CHF"),
                detail: "Current balance of invoices issued in this period",
                current: snapshot.metrics.outstandingCHF,
                comparison: nil
            )
            Divider()
            kpi(
                title: "Payments",
                value: "\(snapshot.metrics.paymentCount)",
                detail: "VAT collected \(SwissFormat.amount(snapshot.metrics.collectedVatCHF, currency: "CHF"))",
                current: nil,
                comparison: nil
            )
        }
        .frame(minHeight: 92)
        .padding(.horizontal, 6)
        .chiffresCard()
    }

    private func kpi(
        title: String,
        value: String,
        detail: String,
        current: Decimal?,
        comparison: Decimal?
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(ChiffresTheme.inkSecondary)
            Text(value)
                .font(.title3.weight(.bold).monospacedDigit())
                .foregroundStyle(ChiffresTheme.inkPrimary)
            if let current, let comparison {
                HStack(spacing: 6) {
                    Text(detail)
                        .lineLimit(1)
                    Text(changeLabel(current: current, comparison: comparison))
                        .fontWeight(.semibold)
                }
                .font(.caption2)
                .foregroundStyle(ChiffresTheme.inkSecondary)
            } else {
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(ChiffresTheme.inkSecondary)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
    }

    private func revenueChart(_ snapshot: RevenueSnapshot) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Collected vs invoiced")
                            .font(.headline)
                        Text("Net amounts in CHF · click a period to inspect it")
                            .font(.caption)
                            .foregroundStyle(ChiffresTheme.inkSecondary)
                    }
                    Spacer()
                    HStack(spacing: 14) {
                        Label("Collected", systemImage: "circle.fill")
                            .foregroundStyle(ChiffresTheme.inkPrimary)
                        Label("Invoiced", systemImage: "circle")
                            .foregroundStyle(ChiffresTheme.inkTertiary)
                    }
                    .font(.caption)
                }

                if snapshot.metrics.paymentCount == 0 && snapshot.metrics.invoiceCount == 0 {
                    ContentUnavailableView(
                        "No revenue in this period",
                        systemImage: "chart.line.uptrend.xyaxis",
                        description: Text("Choose another period or client to see collected and invoiced revenue.")
                    )
                    .frame(height: 230)
                } else {
                    Chart {
                        ForEach(snapshot.series) { point in
                            AreaMark(
                                x: .value("Period", point.periodStart),
                                y: .value("Collected HT", point.collectedNetCHF.doubleValue)
                            )
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [
                                        ChiffresTheme.inkPrimary.opacity(0.16),
                                        ChiffresTheme.inkPrimary.opacity(0.01)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .interpolationMethod(.monotone)

                            LineMark(
                                x: .value("Period", point.periodStart),
                                y: .value("Collected HT", point.collectedNetCHF.doubleValue)
                            )
                            .foregroundStyle(ChiffresTheme.inkPrimary)
                            .lineStyle(StrokeStyle(lineWidth: 2))
                            .interpolationMethod(.monotone)

                            LineMark(
                                x: .value("Period", point.periodStart),
                                y: .value("Invoiced HT", point.invoicedNetCHF.doubleValue)
                            )
                            .foregroundStyle(ChiffresTheme.inkTertiary)
                            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                            .interpolationMethod(.monotone)
                        }

                        if let chartSelection,
                           let point = nearestPoint(to: chartSelection, in: snapshot.series) {
                            RuleMark(x: .value("Selected", point.periodStart))
                                .foregroundStyle(ChiffresTheme.hairline)
                                .lineStyle(StrokeStyle(lineWidth: 1))
                        }
                    }
                    .chartXSelection(value: $chartSelection)
                    .chartYAxis {
                        AxisMarks(position: .leading) { value in
                            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                            AxisValueLabel {
                                if let amount = value.as(Double.self) {
                                    Text(compactCHF(amount))
                                        .monospacedDigit()
                                }
                            }
                        }
                    }
                    .chartXAxis {
                        AxisMarks { value in
                            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                            AxisTick()
                            AxisValueLabel(format: xAxisFormat)
                        }
                    }
                    .frame(height: 250)
                    .overlay(alignment: .topLeading) {
                        if let chartSelection,
                           let point = nearestPoint(to: chartSelection, in: snapshot.series) {
                            chartTooltip(point)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if let chartSelection,
                           let point = nearestPoint(to: chartSelection, in: snapshot.series) {
                            focus(on: point, granularity: snapshot.query.granularity)
                        }
                    }
                }
            }
            .padding(6)
        }
    }

    private func chartTooltip(_ point: RevenuePoint) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(periodLabel(point.periodStart, granularity: snapshot?.query.granularity ?? .month))
                .font(.caption.weight(.semibold))
            Text("Collected  \(SwissFormat.amount(point.collectedNetCHF, currency: "CHF"))")
                .font(.caption2.monospacedDigit())
            Text("Invoiced   \(SwissFormat.amount(point.invoicedNetCHF, currency: "CHF"))")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(ChiffresTheme.inkSecondary)
            Text("Click to focus")
                .font(.caption2)
                .foregroundStyle(ChiffresTheme.inkTertiary)
        }
        .padding(9)
        .background(ChiffresTheme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(ChiffresTheme.hairline, lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.08), radius: 8, y: 3)
        .padding(10)
    }

    private func clientRanking(_ snapshot: RevenueSnapshot) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                if snapshot.clients.isEmpty {
                    ContentUnavailableView(
                        "No clients in this period",
                        systemImage: "person.2",
                        description: Text("Payments and active client totals will appear here.")
                    )
                    .frame(minHeight: 260)
                } else {
                    let displayedClients = showAllClients ? snapshot.clients : Array(snapshot.clients.prefix(10))
                    ForEach(displayedClients) { client in
                        Button {
                            selectedClientId = client.clientId == "unknown" ? nil : client.clientId
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(client.clientName)
                                        .font(.callout.weight(.medium))
                                        .lineLimit(1)
                                    Spacer()
                                    Text(SwissFormat.amount(client.collectedNetCHF, currency: "CHF"))
                                        .font(.caption.weight(.semibold).monospacedDigit())
                                }
                                HStack(spacing: 8) {
                                    ProgressView(value: min(max(client.sharePercent, 0), 100), total: 100)
                                        .progressViewStyle(.linear)
                                        .tint(ChiffresTheme.inkSecondary)
                                    Text(String(format: "%.1f%%", client.sharePercent))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(ChiffresTheme.inkSecondary)
                                        .frame(width: 42, alignment: .trailing)
                                }
                                Text("\(client.invoiceCount) invoice\(client.invoiceCount == 1 ? "" : "s") · \(client.paymentCount) payment\(client.paymentCount == 1 ? "" : "s")")
                                    .font(.caption2)
                                    .foregroundStyle(ChiffresTheme.inkTertiary)
                            }
                            .padding(.vertical, 3)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if client.id != displayedClients.last?.id {
                            Divider()
                        }
                    }

                    if snapshot.clients.count > 10 {
                        Button(showAllClients ? "Show Top 10" : "View all \(snapshot.clients.count) clients") {
                            withAnimation(.easeOut(duration: 0.18)) {
                                showAllClients.toggle()
                            }
                        }
                        .buttonStyle(.chiffresLink)
                        .font(.caption.weight(.medium))
                        .padding(.top, 4)
                    }
                }
            }
            .padding(6)
        } label: {
            Text("Top Clients")
        }
    }

    private func paymentLedger(_ snapshot: RevenueSnapshot) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("\(snapshot.payments.count) payment\(snapshot.payments.count == 1 ? "" : "s")")
                        .font(.caption)
                        .foregroundStyle(ChiffresTheme.inkSecondary)
                    Spacer()
                    paginationControls
                }

                if snapshot.payments.isEmpty {
                    ContentUnavailableView(
                        "No payments to audit",
                        systemImage: "list.bullet.rectangle",
                        description: Text("The detailed ledger follows the active Revenue filters.")
                    )
                    .frame(minHeight: 260)
                } else {
                    Table(visiblePayments) {
                        TableColumn("Date") { row in
                            Text(SwissFormat.date(row.paymentDate))
                                .monospacedDigit()
                        }
                        .width(min: 78, ideal: 86)

                        TableColumn("Client") { row in
                            Text(row.clientName)
                                .lineLimit(1)
                        }
                        .width(min: 120, ideal: 180)

                        TableColumn("Invoice") { row in
                            Button(row.invoiceNumber) {
                                appState.selectedDocumentId = row.documentId
                                appState.selectedSection = .invoices
                            }
                            .buttonStyle(.chiffresLink)
                        }
                        .width(min: 65, ideal: 90)

                        TableColumn("Original") { row in
                            Text(SwissFormat.amount(row.originalAmount, currency: row.currencyCode))
                                .monospacedDigit()
                        }
                        .width(min: 95, ideal: 120)

                        TableColumn("HT CHF") { row in
                            Text(SwissFormat.amount(row.netCHF))
                                .monospacedDigit()
                        }
                        .width(min: 72, ideal: 90)

                        TableColumn("VAT CHF") { row in
                            Text(SwissFormat.amount(row.vatCHF))
                                .monospacedDigit()
                        }
                        .width(min: 68, ideal: 86)

                        TableColumn("TTC CHF") { row in
                            Text(SwissFormat.amount(row.grossCHF))
                                .monospacedDigit()
                        }
                        .width(min: 78, ideal: 96)
                    }
                    .frame(minHeight: 280, idealHeight: min(CGFloat(visiblePayments.count) * 33 + 28, 430))
                    .tableStyle(.inset)
                    .id(pageIndex)
                }
            }
            .padding(6)
        } label: {
            Text("Payment Ledger")
        }
    }

    private var paginationControls: some View {
        HStack(spacing: 8) {
            Button {
                pageIndex = max(0, pageIndex - 1)
            } label: {
                Image(systemName: "chevron.left")
            }
            .buttonStyle(.chiffresGhost)
            .disabled(pageIndex == 0)

            Text(pageLabel)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(ChiffresTheme.inkSecondary)

            Button {
                pageIndex = min(pageCount - 1, pageIndex + 1)
            } label: {
                Image(systemName: "chevron.right")
            }
            .buttonStyle(.chiffresGhost)
            .disabled(pageIndex >= max(0, pageCount - 1))
        }
    }

    private var visiblePayments: [RevenuePaymentRow] {
        let rows = snapshot?.payments ?? []
        let start = min(pageIndex * pageSize, rows.count)
        return Array(rows.dropFirst(start).prefix(pageSize))
    }

    private var pageCount: Int {
        max(1, Int(ceil(Double(snapshot?.payments.count ?? 0) / Double(pageSize))))
    }

    private var pageLabel: String {
        guard let count = snapshot?.payments.count, count > 0 else { return "0–0" }
        let start = pageIndex * pageSize + 1
        let end = min(start + pageSize - 1, count)
        return "\(start)–\(end) of \(count)"
    }

    private var availableYears: [Int] {
        var years = Set(appState.dashboard?.availableYears ?? [])
        years.insert(Calendar.current.component(.year, from: Date()))
        return years.sorted(by: >)
    }

    private var periodSubtitle: String {
        let range = activeRange
        let client = selectedClientId.flatMap { id in
            appState.clients.first(where: { $0.id == id })?.displayName
        } ?? "All clients"
        return "\(periodLabel(range.start, granularity: .day)) — \(periodLabel(range.end, granularity: .day)) · \(client)"
    }

    private var xAxisFormat: Date.FormatStyle {
        switch resolvedGranularity {
        case .day:
            .dateTime.day().month(.abbreviated)
        case .week:
            .dateTime.day().month(.abbreviated)
        case .month:
            .dateTime.month(.abbreviated)
        case .year:
            .dateTime.year()
        }
    }

    private var resolvedGranularity: RevenueGranularity {
        granularityChoice.coreValue ?? RevenueGranularity.automatic(
            from: activeRange.start,
            through: activeRange.end
        )
    }

    private var activeRange: (start: Date, end: Date) {
        let calendar = Calendar.current
        let today = endOfDay(Date())
        switch selectedPreset {
        case .year:
            return yearRange(selectedYear)
        case .ytd:
            return (
                startOfYear(Calendar.current.component(.year, from: Date())),
                today
            )
        case .last12Months:
            let lowerBound = calendar.date(
                byAdding: .year,
                value: -1,
                to: calendar.date(byAdding: .day, value: 1, to: today) ?? today
            ) ?? today
            return (calendar.startOfDay(for: lowerBound), today)
        case .last90Days:
            return (calendar.startOfDay(for: calendar.date(byAdding: .day, value: -89, to: today) ?? today), today)
        case .last30Days:
            return (calendar.startOfDay(for: calendar.date(byAdding: .day, value: -29, to: today) ?? today), today)
        case .custom:
            let start = calendar.startOfDay(for: min(customStart, customEnd))
            let end = endOfDay(max(customStart, customEnd))
            return (start, end)
        }
    }

    private func comparisonRange(for range: (start: Date, end: Date)) -> (start: Date, end: Date) {
        let calendar = Calendar.current
        if selectedPreset == .year {
            return yearRange(selectedYear - 1)
        }
        if selectedPreset == .ytd {
            return (
                startOfYear(selectedYearFor(Date()) - 1),
                previousYearDate(range.end)
            )
        }
        let days = max(
            1,
            (calendar.dateComponents(
                [.day],
                from: calendar.startOfDay(for: range.start),
                to: calendar.startOfDay(for: range.end)
            ).day ?? 0) + 1
        )
        let priorStart = calendar.date(byAdding: .day, value: -days, to: range.start) ?? range.start
        let priorEnd = calendar.date(byAdding: .second, value: -1, to: calendar.startOfDay(for: range.start)) ?? range.start
        return (calendar.startOfDay(for: priorStart), endOfDay(priorEnd))
    }

    private func refresh() {
        guard let store = appState.store else {
            snapshot = nil
            errorMessage = "No business package is open."
            return
        }
        let range = activeRange
        let comparison = comparisonRange(for: range)
        do {
            snapshot = try RevenueAnalytics.compute(
                store: store,
                query: RevenueQuery(
                    start: range.start,
                    end: range.end,
                    comparisonStart: comparison.start,
                    comparisonEnd: comparison.end,
                    clientId: selectedClientId,
                    granularity: resolvedGranularity
                )
            )
            errorMessage = nil
            pageIndex = min(pageIndex, max(0, pageCount - 1))
        } catch {
            snapshot = nil
            errorMessage = error.localizedDescription
        }
    }

    private func resetAndRefresh() {
        pageIndex = 0
        chartSelection = nil
        showAllClients = false
        refresh()
    }

    private func exportCSV() {
        guard let snapshot, !snapshot.payments.isEmpty else { return }
        let csv = RevenueCSV.export(rows: snapshot.payments)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "revenue_\(SwissFormat.isoDay(snapshot.query.start))_\(SwissFormat.isoDay(snapshot.query.end)).csv"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try csv.write(to: url, atomically: true, encoding: .utf8)
                appState.showToast("Exported \(url.lastPathComponent)")
            } catch {
                appState.errorAlertMessage = "Revenue export failed: \(error.localizedDescription)"
            }
        }
    }

    private func focus(on point: RevenuePoint, granularity: RevenueGranularity) {
        let calendar = Calendar.current
        let component: Calendar.Component
        switch granularity {
        case .day: component = .day
        case .week: component = .weekOfYear
        case .month: component = .month
        case .year: component = .year
        }
        let next = calendar.date(byAdding: component, value: 1, to: point.periodStart) ?? point.periodStart
        selectedPreset = .custom
        customStart = calendar.startOfDay(for: point.periodStart)
        customEnd = calendar.date(byAdding: .second, value: -1, to: next) ?? point.periodStart
    }

    private func nearestPoint(to date: Date, in points: [RevenuePoint]) -> RevenuePoint? {
        points.min(by: {
            abs($0.periodStart.timeIntervalSince(date)) < abs($1.periodStart.timeIntervalSince(date))
        })
    }

    private func changeLabel(current: Decimal, comparison: Decimal) -> String {
        if comparison == 0 {
            return current == 0 ? "No change" : "New"
        }
        let percent = ((current - comparison) / comparison) * 100
        let sign = percent >= 0 ? "+" : ""
        return "\(sign)\(String(format: "%.1f%%", NSDecimalNumber(decimal: percent).doubleValue)) vs prior"
    }

    private func compactCHF(_ value: Double) -> String {
        if abs(value) >= 1_000 {
            return String(format: "%.0fk", value / 1_000)
        }
        return String(format: "%.0f", value)
    }

    private func periodLabel(_ date: Date, granularity: RevenueGranularity) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_CH")
        switch granularity {
        case .day:
            formatter.dateFormat = "dd.MM.yyyy"
        case .week:
            formatter.dateFormat = "'W'w yyyy"
        case .month:
            formatter.dateFormat = "MMM yyyy"
        case .year:
            formatter.dateFormat = "yyyy"
        }
        return formatter.string(from: date)
    }

    private func yearRange(_ year: Int) -> (start: Date, end: Date) {
        (startOfYear(year), endOfDay(Calendar.current.date(
            from: DateComponents(year: year, month: 12, day: 31)
        ) ?? Date()))
    }

    private func startOfYear(_ year: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: 1, day: 1)) ?? Date()
    }

    private func previousYearDate(_ date: Date) -> Date {
        let calendar = Calendar.current
        var components = calendar.dateComponents([.month, .day], from: date)
        components.year = calendar.component(.year, from: date) - 1
        return endOfDay(calendar.date(from: components) ?? date)
    }

    private func selectedYearFor(_ date: Date) -> Int {
        Calendar.current.component(.year, from: date)
    }

    private func endOfDay(_ date: Date) -> Date {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: date)
        return calendar.date(byAdding: .day, value: 1, to: start)?.addingTimeInterval(-1) ?? date
    }
}

private enum RevenuePeriodPreset: String, CaseIterable, Identifiable {
    case year
    case ytd
    case last12Months
    case last90Days
    case last30Days
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .year: "Year"
        case .ytd: "Year to date"
        case .last12Months: "Last 12 months"
        case .last90Days: "Last 90 days"
        case .last30Days: "Last 30 days"
        case .custom: "Custom range"
        }
    }
}

private enum RevenueGranularityChoice: String, CaseIterable, Identifiable {
    case automatic
    case day
    case week
    case month
    case year

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: "Automatic"
        case .day: "Day"
        case .week: "Week"
        case .month: "Month"
        case .year: "Year"
        }
    }

    var coreValue: RevenueGranularity? {
        switch self {
        case .automatic: nil
        case .day: .day
        case .week: .week
        case .month: .month
        case .year: .year
        }
    }
}

private extension Decimal {
    var doubleValue: Double {
        NSDecimalNumber(decimal: self).doubleValue
    }
}

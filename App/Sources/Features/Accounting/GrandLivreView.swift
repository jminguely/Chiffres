import SwiftUI
import AppKit
import UniformTypeIdentifiers
import ChiffresCore
import ChiffresPDF

/// Dedicated cash-basis Swiss Grand Livre view with P&L summary, category breakdown, chronological journal,
/// fiscal folder export, and optional side-by-side PDF preview.
struct GrandLivreView: View {
    @Environment(AppState.self) private var appState

    @State private var report: GrandLivreReport?
    @State private var showPDFPreview: Bool = false
    @State private var previewPDFData: Data?

    private var expenseRatio: Double {
        guard let report else { return 0 }
        let inc = NSDecimalNumber(decimal: max(0, report.totalIncomeCHF)).doubleValue
        let exp = NSDecimalNumber(decimal: max(0, report.totalExpensesCHF)).doubleValue
        let total = inc + exp
        guard total > 0 else { return 0 }
        return min(1, max(0, exp / total))
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider().overlay(ChiffresTheme.hairline)

            if showPDFPreview {
                ResizableSplitView(
                    initialLeadingWidth: 620,
                    minLeadingWidth: 480,
                    maxLeadingWidth: 860,
                    minTrailingWidth: 340
                ) {
                    mainScroll
                } trailing: {
                    VStack(spacing: 0) {
                        HStack {
                            Label("Grand Livre \(String(appState.selectedYear)) PDF Preview", systemImage: "doc.richtext")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(ChiffresTheme.surface)
                        Divider().overlay(ChiffresTheme.hairline)
                        PDFPreviewView(pdfData: previewPDFData)
                    }
                }
            } else {
                mainScroll
            }
        }
        .background(ChiffresTheme.canvas)
        .onAppear { refreshReport() }
        .onChange(of: appState.expenses) { _, _ in refreshReport() }
        .onChange(of: appState.documents) { _, _ in refreshReport() }
        .onChange(of: appState.selectedYear) { _, _ in refreshReport() }
        .onChange(of: showPDFPreview) { _, _ in refreshPreview() }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Grand Livre")
                    .font(.title2.weight(.semibold))
                Text("Cash-basis Swiss simplified accounting • Paid invoices & reviewed expenses")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if let years = appState.dashboard?.availableYears, !years.isEmpty {
                Picker("Fiscal Year", selection: Binding(
                    get: { appState.selectedYear },
                    set: {
                        appState.selectYear($0)
                        refreshReport()
                    }
                )) {
                    ForEach(years, id: \.self) { yr in Text("FY \(String(yr))").tag(yr) }
                }
                .labelsHidden()
                .frame(width: 96)
            }

            if let report {
                Button { exportGrandLivrePDF(report) } label: {
                    Label("Export PDF", systemImage: "doc.richtext")
                }
                .buttonStyle(.borderedProminent)

                Button { exportGrandLivreCSV(report) } label: {
                    Label("CSV", systemImage: "tablecells")
                }

                Button { exportFullFiscalFolder() } label: {
                    Label("Fiscal Folder…", systemImage: "folder.badge.plus")
                }
            }

            Toggle(isOn: $showPDFPreview) {
                Label("Preview", systemImage: "sidebar.right")
            }
            .toggleStyle(.button)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(ChiffresTheme.surface)
    }

    // MARK: - Main Content

    private var mainScroll: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if appState.needsReviewExpensesCount > 0 {
                    HStack(spacing: 10) {
                        Image(systemName: "tray.full.fill")
                            .foregroundStyle(ChiffresTheme.warning)
                        Text("\(appState.needsReviewExpensesCount) pending receipt\(appState.needsReviewExpensesCount == 1 ? "" : "s") excluded from this Grand Livre until reviewed.")
                            .font(.callout.weight(.medium))
                        Spacer()
                        Button("Review in Expenses") {
                            appState.selectedSection = .expenses
                        }
                        .controlSize(.small)
                    }
                    .padding(12)
                    .background(ChiffresTheme.warning.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(ChiffresTheme.warning.opacity(0.28), lineWidth: 1))
                }

                if let report {
                    pnlSummaryCard(report)

                    if !report.categorySummaries.isEmpty {
                        categoryBreakdownCard(report)
                    }

                    journalTableCard(report)
                }
            }
            .padding(20)
        }
    }

    private func pnlSummaryCard(_ report: GrandLivreReport) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Net Profit • FY \(String(report.year))")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(report.entries.count) journal entries")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Text(SwissFormat.amount(report.netProfitCHF, currency: "CHF"))
                .font(.system(size: 32, weight: .bold).monospacedDigit())

            if report.totalIncomeCHF > 0 || report.totalExpensesCHF > 0 {
                GeometryReader { geo in
                    let w = geo.size.width
                    let expW = max(report.totalExpensesCHF > 0 ? 4 : 0, w * expenseRatio)
                    let incW = max(0, w - expW - (expW > 0 ? 3 : 0))
                    HStack(spacing: 3) {
                        if incW > 0 { Capsule().fill(ChiffresTheme.positive).frame(width: incW) }
                        if expW > 0 { Capsule().fill(ChiffresTheme.vermilion).frame(width: expW) }
                    }
                }
                .frame(height: 5)
            }

            Divider().overlay(ChiffresTheme.hairline)

            HStack(spacing: 24) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Circle().fill(ChiffresTheme.positive).frame(width: 7, height: 7)
                        Text("Revenue (\(report.incomeCount))")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    Text(SwissFormat.amount(report.totalIncomeCHF, currency: "CHF"))
                        .font(.title3.weight(.semibold).monospacedDigit())
                }

                Divider().frame(height: 36).overlay(ChiffresTheme.hairline)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Circle().fill(ChiffresTheme.vermilion).frame(width: 7, height: 7)
                        Text("Expenses (\(report.expenseCount))")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    Text(SwissFormat.amount(report.totalExpensesCHF, currency: "CHF"))
                        .font(.title3.weight(.semibold).monospacedDigit())
                }

                Spacer()
            }
        }
        .padding(18)
        .chiffresCard(cornerRadius: 14)
    }

    private func categoryBreakdownCard(_ report: GrandLivreReport) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Expenses by Category")
                .font(.headline)

            VStack(spacing: 10) {
                ForEach(report.categorySummaries) { cat in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Circle().fill(Color(hex: cat.colorHex)).frame(width: 8, height: 8)
                            Text(cat.categoryName).font(.callout.weight(.medium))
                            Text("(\(cat.count))").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Text(String(format: "%.1f%%", cat.sharePercent))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                            Text(SwissFormat.amount(cat.totalCHF, currency: "CHF"))
                                .font(.callout.weight(.semibold).monospacedDigit())
                                .frame(width: 112, alignment: .trailing)
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(ChiffresTheme.surfaceSubtle)
                                Capsule().fill(Color(hex: cat.colorHex).opacity(0.85))
                                    .frame(width: max(4, geo.size.width * CGFloat(cat.sharePercent / 100.0)))
                            }
                        }
                        .frame(height: 4)
                    }
                }
            }
        }
        .padding(16)
        .chiffresCard(cornerRadius: 14)
    }

    private func journalTableCard(_ report: GrandLivreReport) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Chronological Journal (\(report.entries.count))")
                .font(.headline)

            if report.entries.isEmpty {
                Text("No paid invoices or reviewed expenses recorded for \(String(report.year)).")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 12)
            } else {
                VStack(spacing: 0) {
                    HStack {
                        Text("Date").frame(width: 78, alignment: .leading)
                        Text("Ref").frame(width: 58, alignment: .leading)
                        Text("Description").frame(maxWidth: .infinity, alignment: .leading)
                        Text("Category").frame(width: 130, alignment: .leading)
                        Text("Revenue").frame(width: 92, alignment: .trailing)
                        Text("Expense").frame(width: 92, alignment: .trailing)
                        Text("Balance").frame(width: 100, alignment: .trailing)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
                    Divider().overlay(ChiffresTheme.hairline)

                    ForEach(report.entries) { entry in
                        HStack {
                            Text(SwissFormat.date(entry.date)).monospacedDigit().frame(width: 78, alignment: .leading)
                            Text(entry.reference).font(.caption).foregroundStyle(.secondary).frame(width: 58, alignment: .leading)
                            Text(entry.description).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                            Text(entry.categoryName).font(.caption).foregroundStyle(.secondary).lineLimit(1).frame(width: 130, alignment: .leading)
                            Text(entry.incomeCHF > 0 ? SwissFormat.amount(entry.incomeCHF) : "")
                                .foregroundStyle(ChiffresTheme.positive).monospacedDigit().frame(width: 92, alignment: .trailing)
                            Text(entry.expenseCHF > 0 ? SwissFormat.amount(entry.expenseCHF) : "")
                                .foregroundStyle(ChiffresTheme.vermilion).monospacedDigit().frame(width: 92, alignment: .trailing)
                            Text(SwissFormat.amount(entry.runningBalanceCHF))
                                .fontWeight(.medium).monospacedDigit().frame(width: 100, alignment: .trailing)
                        }
                        .font(.callout)
                        .padding(.vertical, 6)
                        Divider().overlay(ChiffresTheme.hairline.opacity(0.6))
                    }
                }
            }
        }
        .padding(16)
        .chiffresCard(cornerRadius: 14)
    }

    // MARK: - Actions

    private func refreshReport() {
        guard let store = appState.store else { return }
        report = try? GrandLivreEngine.generateReport(store: store, year: appState.selectedYear)
        refreshPreview()
    }

    private func refreshPreview() {
        guard showPDFPreview, let report else {
            previewPDFData = nil
            return
        }
        previewPDFData = GrandLivrePDFRenderer.renderPDFData(report: report, profile: appState.profile)
    }

    private func exportGrandLivrePDF(_ report: GrandLivreReport) {
        let data = GrandLivrePDFRenderer.renderPDFData(report: report, profile: appState.profile)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = "grand_livre_\(report.year).pdf"
        if panel.runModal() == .OK, let url = panel.url {
            try? data.write(to: url, options: .atomic)
            appState.showToast("Exported \(url.lastPathComponent)")
        }
    }

    private func exportGrandLivreCSV(_ report: GrandLivreReport) {
        let csv = GrandLivreEngine.grandLivreCSV(report: report)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "grand_livre_\(report.year).csv"
        if panel.runModal() == .OK, let url = panel.url {
            try? csv.write(to: url, atomically: true, encoding: .utf8)
            appState.showToast("Exported \(url.lastPathComponent)")
        }
    }

    private func exportFullFiscalFolder() {
        guard let store = appState.store else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let dest = panel.url {
            do {
                let res = try FiscalYearExporter.export(year: appState.selectedYear, to: dest, store: store, package: appState.package)
                let receiptsSuffix = res.exportedReceiptCount > 0 ? " + \(res.exportedReceiptCount) receipts" : ""
                appState.showToast("Exported \(res.exportedInvoicePDFCount) PDFs\(receiptsSuffix) + Grand Livre to \(res.destinationURL.lastPathComponent)/")
                NSWorkspace.shared.open(res.destinationURL)
            } catch {
                appState.errorAlertMessage = error.localizedDescription
            }
        }
    }
}

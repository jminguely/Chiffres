import SwiftUI
import AppKit
import ChiffresCore
import ChiffresPDF

struct RecurringTemplatesView: View {
    @Environment(AppState.self) private var appState

    enum FilterOption: String, CaseIterable, Identifiable {
        case all = "All"
        case active = "Active"
        case due = "Due Now"
        case paused = "Paused"
        var id: String { rawValue }
    }

    enum EditorViewMode: String, CaseIterable, Identifiable {
        case edit = "Edit"
        case pdf = "PDF Preview"
        case history = "History"
        var id: String { rawValue }
    }

    @State private var searchText: String = ""
    @State private var statusFilter: FilterOption = .all
    @State private var selectedId: String?

    @State private var draft: RecurringTemplate?
    @State private var editorItems: [DocumentItem] = []

    @State private var viewMode: EditorViewMode = .edit
    @State private var showInspector: Bool = true
    @State private var sheetZoom: CGFloat = 0.92
    @State private var sheetNeedsAutoFit: Bool = true
    @State private var previewPDFData: Data?

    @State private var showCatalogPicker = false
    @State private var templatePendingDelete: RecurringTemplate?
    @State private var copiedLineCount: Int = DocumentItemClipboard.copiedLineCount
    @State private var richController = RichFormattingController()

    @State private var hasLoadedTemplate = false
    @State private var lastSavedTemplate: RecurringTemplate?
    @State private var lastSavedItems: [RecurringItemDraft] = []
    @State private var isAutoSaving = false
    @State private var autoSaveTask: Task<Void, Never>? = nil

    private var filteredTemplates: [RecurringTemplate] {
        let now = Date()
        return appState.recurringTemplates.filter { tmpl in
            switch statusFilter {
            case .all:
                break
            case .active:
                guard tmpl.isActive else { return false }
            case .due:
                guard tmpl.isActive && tmpl.nextDueDate <= now else { return false }
            case .paused:
                guard !tmpl.isActive else { return false }
            }

            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !q.isEmpty {
                let cName = appState.clientName(for: tmpl.clientId).lowercased()
                let pName = appState.projectName(for: tmpl.projectId).lowercased()
                let hay = "\(tmpl.name) \(tmpl.invoiceTitle) \(cName) \(pName)".lowercased()
                if !hay.contains(q) { return false }
            }
            return true
        }
    }

    private var matchingInvoiceLayouts: [LayoutTemplate] {
        appState.layouts.filter { $0.documentKind == .invoice && (!$0.archived || $0.id == draft?.layoutId) }
    }

    private func resolvedLayoutConfig(for tmpl: RecurringTemplate) -> LayoutConfig {
        appState.layouts.first(where: { $0.id == tmpl.layoutId })?.config
            ?? appState.layouts.first(where: { $0.documentKind == .invoice && $0.isDefault })?.config
            ?? LayoutConfig()
    }

    private func resolvedClient(for tmpl: RecurringTemplate) -> Client? {
        appState.clients.first(where: { $0.id == tmpl.clientId })
    }

    private func resolvedProject(for tmpl: RecurringTemplate) -> Project? {
        appState.projects.first(where: { $0.id == tmpl.projectId })
    }

    private func resolvedPaymentMethod(for tmpl: RecurringTemplate) -> PaymentMethod? {
        appState.paymentMethods.first(where: { $0.id == tmpl.paymentMethodId })
            ?? appState.paymentMethods.first(where: { $0.isDefault })
            ?? appState.paymentMethods.first
    }

    private func nextYearString(for tmpl: RecurringTemplate) -> String {
        String(Calendar.current.component(.year, from: tmpl.nextDueDate))
    }

    private func synthesizedDocument(for tmpl: RecurringTemplate, substituteYear: Bool) -> Document {
        let rate = appState.currencies.first(where: { $0.code == tmpl.currencyCode })?.rateDecimal ?? 1
        let yearStr = nextYearString(for: tmpl)
        let titleBase = tmpl.invoiceTitle.isEmpty ? tmpl.name : tmpl.invoiceTitle
        let resolvedTitle = substituteYear
            ? titleBase.replacingOccurrences(of: "{YYYY}", with: yearStr)
            : titleBase

        return Document(
            id: tmpl.id,
            kind: .invoice,
            number: "Draft",
            title: resolvedTitle,
            notes: tmpl.notes,
            status: .draft,
            isLocked: false,
            clientId: tmpl.clientId,
            projectId: tmpl.projectId,
            layoutId: tmpl.layoutId,
            paymentMethodId: tmpl.paymentMethodId,
            recurringTemplateId: tmpl.id,
            issueDate: tmpl.nextDueDate,
            dueDate: Calendar.current.date(byAdding: .day, value: tmpl.paymentDays, to: tmpl.nextDueDate),
            paymentDays: tmpl.paymentDays,
            currencyCode: tmpl.currencyCode,
            exchangeRateToCHF: rate,
            vatEnabled: appState.profile.vatEnabledByDefault,
            vatRate: appState.profile.defaultVatRateDecimal,
            language: tmpl.language
        )
    }

    private func calculation(for tmpl: RecurringTemplate) -> DocumentCalculation {
        PricingEngine.calculate(
            items: editorItems,
            documentDiscountPercent: 0,
            vatEnabled: appState.profile.vatEnabledByDefault,
            vatRate: appState.profile.defaultVatRateDecimal,
            roundToFiveCentimes: PricingEngine.shouldRoundToFiveCentimes(currencyCode: tmpl.currencyCode)
        )
    }

    var body: some View {
        ResizableSplitView(
            initialLeadingWidth: 290,
            minLeadingWidth: 250,
            maxLeadingWidth: 380,
            minTrailingWidth: 540
        ) {
            scheduleListColumn
        } trailing: {
            if let tmpl = draft {
                detailWorkspace(for: tmpl)
            } else {
                ContentUnavailableView(
                    "Select a Recurring Template",
                    systemImage: "arrow.triangle.2.circlepath",
                    description: Text("Choose a schedule on the left or click + New to create one.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(ChiffresTheme.canvas)
            }
        }
        .onAppear {
            copiedLineCount = DocumentItemClipboard.copiedLineCount
            if let deepLinked = appState.selectedRecurringTemplateId,
               appState.recurringTemplates.contains(where: { $0.id == deepLinked }) {
                selectedId = deepLinked
            } else if selectedId == nil {
                selectedId = filteredTemplates.first?.id ?? appState.recurringTemplates.first?.id
            }
            loadSelectedTemplate()
        }
        .onChange(of: appState.selectedRecurringTemplateId) { _, newValue in
            guard let newValue, newValue != selectedId,
                  appState.recurringTemplates.contains(where: { $0.id == newValue }) else { return }
            if !filteredTemplates.contains(where: { $0.id == newValue }) {
                statusFilter = .all
                searchText = ""
            }
            selectedId = newValue
        }
        .onChange(of: selectedId) { _, newValue in
            flushAutoSave()
            if appState.selectedRecurringTemplateId != newValue {
                appState.selectedRecurringTemplateId = newValue
            }
            loadSelectedTemplate()
        }
        .onChange(of: draft) { _, _ in
            scheduleAutoSave()
        }
        .onChange(of: editorItems) { _, _ in
            scheduleAutoSave()
        }
        .onChange(of: viewMode) { _, newMode in
            copiedLineCount = DocumentItemClipboard.copiedLineCount
            if newMode == .pdf {
                flushAutoSave()
                refreshPreview()
            }
        }
        .onDisappear { flushAutoSave() }
        .sheet(isPresented: $showCatalogPicker) { catalogPickerSheet }
        .alert(
            "Delete Recurring Template “\(templatePendingDelete?.name ?? "")”?",
            isPresented: Binding(
                get: { templatePendingDelete != nil },
                set: { if !$0 { templatePendingDelete = nil } }
            ),
            presenting: templatePendingDelete
        ) { target in
            Button("Cancel", role: .cancel) { templatePendingDelete = nil }
            Button("Delete", role: .destructive) { performDelete(target) }
        } message: { _ in
            Text("Previously generated invoices will stay intact and will be unlinked from this schedule.")
        }
    }

    // MARK: - Left Column: Monochrome Recurring List

    private var scheduleListColumn: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                HStack {
                    Text("Recurring")
                        .font(.headline)
                        .foregroundStyle(ChiffresTheme.inkPrimary)
                    Spacer()
                    Button { createNew() } label: {
                        Label("New", systemImage: "plus")
                    }
                    .buttonStyle(.chiffresPrimaryCompact)
                }

                TextField("Search name, client, project...", text: $searchText)
                    .textFieldStyle(.roundedBorder)

                Picker("Filter", selection: $statusFilter) {
                    ForEach(FilterOption.allCases) { opt in
                        Text(opt.rawValue).tag(opt)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(14)

            Rectangle()
                .fill(ChiffresTheme.hairline)
                .frame(height: 1)

            if filteredTemplates.isEmpty {
                ContentUnavailableView(
                    appState.recurringTemplates.isEmpty ? "No Recurring Schedules" : "No Matching Schedules",
                    systemImage: "arrow.triangle.2.circlepath",
                    description: Text(appState.recurringTemplates.isEmpty
                        ? "Set up annual hosting & maintenance templates here, or convert an invoice via More → Make Recurring."
                        : "Try clearing your search or switching the status filter.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(filteredTemplates) { tmpl in
                            scheduleRow(tmpl)
                        }
                    }
                    .padding(8)
                }
                .background(ChiffresTheme.surface)
            }

            Rectangle()
                .fill(ChiffresTheme.hairline)
                .frame(height: 1)

            HStack {
                Text("\(filteredTemplates.count) schedules")
                    .font(.caption)
                    .foregroundStyle(ChiffresTheme.inkSecondary)
                Spacer()
                let totalEstimated = filteredTemplates
                    .filter(\.isActive)
                    .reduce(Decimal.zero) { acc, tmpl in
                        let rate = appState.currencies.first(where: { $0.code == tmpl.currencyCode })?.rateDecimal ?? 1
                        return acc + (tmpl.estimatedTotal * rate)
                    }
                Text(SwissFormat.amount(totalEstimated, currency: "CHF"))
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(ChiffresTheme.inkPrimary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(ChiffresTheme.surface)
        }
        .background(ChiffresTheme.surface)
    }

    @ViewBuilder
    private func scheduleRow(_ tmpl: RecurringTemplate) -> some View {
        let isSelected = selectedId == tmpl.id
        let isDueNow = tmpl.isActive && tmpl.nextDueDate <= Date()

        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                if isDueNow {
                    Circle()
                        .fill(ChiffresTheme.vermilion)
                        .frame(width: 6, height: 6)
                }
                Text(tmpl.name.isEmpty ? "Recurring Template" : tmpl.name)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(ChiffresTheme.inkPrimary)
                    .lineLimit(1)
                Spacer()
                Text(tmpl.interval.displayName)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(ChiffresTheme.inkSecondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(
                        isSelected ? ChiffresTheme.surface : ChiffresTheme.surfaceSubtle,
                        in: Capsule()
                    )
            }

            Text(appState.clientName(for: tmpl.clientId))
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(ChiffresTheme.inkSecondary)
                .lineLimit(1)

            HStack {
                Text(tmpl.isActive ? "Next: \(SwissFormat.date(tmpl.nextDueDate))" : "Paused")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(isDueNow ? ChiffresTheme.warning : ChiffresTheme.inkTertiary)
                Spacer()
                Text(SwissFormat.amount(tmpl.estimatedTotal, currency: tmpl.currencyCode))
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .foregroundStyle(ChiffresTheme.inkPrimary)
            }
            .padding(.top, 1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            isSelected ? ChiffresTheme.listSelection : Color.clear,
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .opacity(tmpl.isActive ? 1.0 : 0.58)
        .contentShape(Rectangle())
        .onTapGesture {
            selectedId = tmpl.id
        }
        .contextMenu {
            Button {
                generateNow(tmpl.id)
            } label: {
                Label("Generate Draft Now", systemImage: "doc.badge.plus")
            }
            Button {
                toggleActive(for: tmpl)
            } label: {
                Label(tmpl.isActive ? "Pause Schedule" : "Resume Schedule", systemImage: tmpl.isActive ? "pause.circle" : "play.circle")
            }
            Button {
                duplicateTemplate(tmpl)
            } label: {
                Label("Duplicate Schedule", systemImage: "doc.on.doc")
            }
            Divider()
            Button(role: .destructive) {
                templatePendingDelete = tmpl
            } label: {
                Label("Delete Schedule…", systemImage: "trash")
            }
        }

        if !isSelected {
            Rectangle()
                .fill(ChiffresTheme.hairline.opacity(0.6))
                .frame(height: 0.5)
                .padding(.horizontal, 12)
        }
    }

    // MARK: - Right Workspace (Toolbar + Center Editor/PDF/History + Inspector)

    private func detailWorkspace(for tmpl: RecurringTemplate) -> some View {
        let linkedDocs = appState.documents
            .filter { $0.recurringTemplateId == tmpl.id }
            .sorted { $0.issueDate > $1.issueDate }
        let unlinkedClientDocs = appState.documents
            .filter { $0.clientId == tmpl.clientId && $0.recurringTemplateId == nil }
            .sorted { $0.issueDate > $1.issueDate }

        return VStack(spacing: 0) {
            topToolbar(for: tmpl, linkedCount: linkedDocs.count)
            Rectangle()
                .fill(ChiffresTheme.hairline)
                .frame(height: 1)

            HStack(spacing: 0) {
                centerWorkspace(for: tmpl, linkedDocs: linkedDocs, unlinkedClientDocs: unlinkedClientDocs)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()

                if showInspector {
                    Rectangle()
                        .fill(ChiffresTheme.hairline)
                        .frame(width: 1)
                    inspectorPane(for: tmpl, linkedDocs: linkedDocs)
                        .frame(width: 296)
                        .clipped()
                }
            }
        }
    }

    private func topToolbar(for tmpl: RecurringTemplate, linkedCount: Int) -> some View {
        let isDueNow = tmpl.isActive && tmpl.nextDueDate <= Date()

        return HStack(spacing: 10) {
            HStack(spacing: 8) {
                Text(tmpl.name.isEmpty ? "Recurring Template" : tmpl.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ChiffresTheme.inkPrimary)
                    .lineLimit(1)

                Text(tmpl.isActive ? (isDueNow ? "Due" : "Active") : "Paused")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(isDueNow ? ChiffresTheme.warning : ChiffresTheme.inkSecondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(ChiffresTheme.surfaceSubtle, in: Capsule())
                    .overlay(
                        Capsule()
                            .strokeBorder(isDueNow ? ChiffresTheme.warning.opacity(0.35) : ChiffresTheme.hairline, lineWidth: 0.75)
                    )

                Picker("View Mode", selection: $viewMode) {
                    ForEach(EditorViewMode.allCases) { m in
                        if m == .history && linkedCount > 0 {
                            Text("History (\(linkedCount))").tag(m)
                        } else {
                            Text(m.rawValue).tag(m)
                        }
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
            }

            Spacer()

            // Autosave indicator pill + hidden ⌘S flush
            HStack(spacing: 4) {
                Circle()
                    .fill(isAutoSaving ? ChiffresTheme.warning : ChiffresTheme.positive)
                    .frame(width: 5.5, height: 5.5)
                Text(isAutoSaving ? "Saving…" : "Saved")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(ChiffresTheme.inkSecondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(ChiffresTheme.surfaceSubtle, in: Capsule())
            .fixedSize()
            .help("Changes are saved automatically (⌘S to save immediately)")

            Button("") { saveDraft(showToast: true) }
                .keyboardShortcut("s", modifiers: .command)
                .frame(width: 0, height: 0)
                .opacity(0)
                .accessibilityHidden(true)

            Button {
                generateNow(tmpl.id)
            } label: {
                Label("Generate Draft Now", systemImage: "doc.badge.plus")
            }
            .buttonStyle(.chiffresPrimaryCompact)
            .fixedSize()

            Menu("More") {
                Button(tmpl.isActive ? "Pause Schedule" : "Resume Schedule") {
                    draft?.isActive.toggle()
                }
                Button("Copy All Lines") { copyAllLines() }
                    .disabled(calculation(for: tmpl).topLevelLines.isEmpty)
                Button("Duplicate Schedule") { duplicateTemplate(tmpl) }
                Divider()
                Button("Delete Schedule…", role: .destructive) {
                    templatePendingDelete = tmpl
                }
            }
            .menuStyle(.borderlessButton)
            .padding(.horizontal, 10)
            .padding(.vertical, 5.5)
            .background(ChiffresTheme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(ChiffresTheme.hairline, lineWidth: 1))
            .fixedSize()

            Button {
                showInspector.toggle()
            } label: {
                Image(systemName: "sidebar.right")
            }
            .buttonStyle(.chiffresGhost(active: showInspector))
            .help("Toggle Schedule Inspector")
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
        .background(ChiffresTheme.surface)
    }

    @ViewBuilder
    private func centerWorkspace(
        for tmpl: RecurringTemplate,
        linkedDocs: [Document],
        unlinkedClientDocs: [Document]
    ) -> some View {
        switch viewMode {
        case .edit:
            VStack(spacing: 0) {
                // Compact WYSIWYG Tool Strip (Quick Add + Formatting + {YYYY} + Zoom)
                HStack(spacing: 8) {
                    Button { addItem(kind: .cost) } label: {
                        Label("Line", systemImage: "plus").font(.caption)
                    }
                    .buttonStyle(.chiffresGhost)

                    Button { addItem(kind: .group) } label: {
                        Label("Group", systemImage: "folder.badge.plus").font(.caption)
                    }
                    .buttonStyle(.chiffresGhost)

                    Button { showCatalogPicker = true } label: {
                        Label("Catalog", systemImage: "books.vertical").font(.caption)
                    }
                    .buttonStyle(.chiffresGhost)

                    Button { pasteCopiedLines() } label: {
                        Label(copiedLineCount > 1 ? "Paste (\(copiedLineCount))" : "Paste", systemImage: "doc.on.clipboard")
                            .font(.caption)
                    }
                    .buttonStyle(.chiffresGhost)
                    .disabled(copiedLineCount == 0)
                    .keyboardShortcut("v", modifiers: [.command, .shift])
                    .help("Paste copied line(s) from another invoice or template (⇧⌘V)")

                    Divider().frame(height: 14)

                    RichFormattingToolbarButtons(controller: richController)

                    Text("{YYYY} → \(nextYearString(for: tmpl))")
                        .font(.caption2.weight(.medium).monospacedDigit())
                        .foregroundStyle(ChiffresTheme.inkSecondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(ChiffresTheme.surfaceSubtle, in: Capsule())
                        .fixedSize()
                        .help("Use {YYYY} in the invoice title or line items to auto-insert the billing year")

                    Spacer()

                    HStack(spacing: 2) {
                        Button { sheetZoom = max(0.45, sheetZoom - 0.12) } label: {
                            Image(systemName: "minus.magnifyingglass").font(.caption)
                        }
                        .buttonStyle(.chiffresGhost)
                        .keyboardShortcut("-", modifiers: .command)

                        Text("\(Int((sheetZoom * 100).rounded()))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(ChiffresTheme.inkSecondary)
                            .frame(minWidth: 36)

                        Button { sheetZoom = min(2.2, sheetZoom + 0.12) } label: {
                            Image(systemName: "plus.magnifyingglass").font(.caption)
                        }
                        .buttonStyle(.chiffresGhost)
                        .keyboardShortcut("+", modifiers: .command)

                        Button("Fit") { sheetNeedsAutoFit = true }
                            .buttonStyle(.chiffresGhost)
                            .font(.caption)
                            .keyboardShortcut("0", modifiers: .command)
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(ChiffresTheme.canvas)

                Divider()

                let pkg = appState.package
                let layoutCfg = resolvedLayoutConfig(for: tmpl)
                let docBinding = Binding<Document>(
                    get: { synthesizedDocument(for: draft ?? tmpl, substituteYear: false) },
                    set: { _ in }
                )

                WYSIWYGDocumentSheetView(
                    doc: docBinding,
                    items: $editorItems,
                    calculation: calculation(for: tmpl),
                    layout: layoutCfg,
                    profile: appState.profile,
                    client: resolvedClient(for: tmpl),
                    project: resolvedProject(for: tmpl),
                    paymentMethod: resolvedPaymentMethod(for: tmpl),
                    assetLoader: { rel in pkg?.readAsset(relativePath: rel) },
                    fallbackLogoData: pkg?.readAsset(relativePath: layoutCfg.logoAssetRelPath ?? appState.profile.logoAssetRelPath),
                    zoom: $sheetZoom,
                    needsAutoFit: $sheetNeedsAutoFit,
                    onAddItem: { kind, pctMode in addItem(kind: kind, pctMode: pctMode) },
                    onAddChildToGroup: { pid, rate in addChildToGroup(parentId: pid, defaultRate: rate) },
                    onMoveTopLevelItem: { id, delta in moveTopLevelItem(id: id, delta: delta) },
                    onRemoveItem: { id in removeItem(id: id) },
                    onOpenCatalog: { showCatalogPicker = true },
                    onUnlockRequested: {},
                    copiedLineCount: copiedLineCount,
                    onCopyLine: { copyLine($0) },
                    onPasteLines: { pasteCopiedLines() },
                    richController: richController
                )
            }

        case .pdf:
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Label("Live Recurring PDF Preview", systemImage: "doc.viewfinder")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ChiffresTheme.inkSecondary)
                    Text("{YYYY} → \(nextYearString(for: tmpl))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(ChiffresTheme.inkTertiary)
                    Spacer()
                    Button {
                        refreshPreview()
                    } label: {
                        Image(systemName: "arrow.clockwise").font(.caption)
                    }
                    .buttonStyle(.chiffresGhost)
                    .help("Refresh PDF Preview")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(ChiffresTheme.surface)

                Rectangle()
                    .fill(ChiffresTheme.hairline)
                    .frame(height: 1)

                PDFPreviewView(pdfData: previewPDFData)
            }
            .background(ChiffresTheme.canvas)

        case .history:
            historyPane(for: tmpl, linkedDocs: linkedDocs, unlinkedClientDocs: unlinkedClientDocs)
        }
    }

    // MARK: - History Tab

    private func historyPane(
        for tmpl: RecurringTemplate,
        linkedDocs: [Document],
        unlinkedClientDocs: [Document]
    ) -> some View {
        let linkedInvoices = linkedDocs.filter { $0.kind == .invoice }
        let paidInvoices = linkedInvoices.filter { $0.status == .paid }
        let paidCHF = paidInvoices.reduce(Decimal.zero) { $0 + $1.totalInCHF }

        let openInvoices = linkedInvoices.filter { $0.status == .sent || $0.status == .partiallyPaid }
        let openCHF = openInvoices.reduce(Decimal.zero) { $0 + $1.totalInCHF }
        let overdueCount = openInvoices.filter { $0.isOverdue() }.count
        let isDueNow = tmpl.isActive && tmpl.nextDueDate <= Date()

        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 12) {
                    KPICardView(
                        title: "Paid Total",
                        value: SwissFormat.amount(paidCHF, currency: "CHF"),
                        subtitle: paidInvoices.isEmpty
                            ? "No paid invoices yet"
                            : "\(paidInvoices.count) paid invoice\(paidInvoices.count == 1 ? "" : "s")",
                        icon: "checkmark.circle"
                    )

                    KPICardView(
                        title: overdueCount > 0 ? "Open · Overdue" : "Open Invoices",
                        value: SwissFormat.amount(openCHF, currency: "CHF"),
                        subtitle: overdueCount > 0
                            ? "\(overdueCount) overdue · \(openInvoices.count) open"
                            : (openInvoices.isEmpty ? "All settled" : "\(openInvoices.count) awaiting payment"),
                        icon: overdueCount > 0 ? "exclamationmark.triangle" : "clock",
                        tint: overdueCount > 0 ? ChiffresTheme.critical : ChiffresTheme.inkSecondary,
                        emphasizeAccent: overdueCount > 0
                    )

                    KPICardView(
                        title: "Next Due",
                        value: SwissFormat.date(tmpl.nextDueDate),
                        subtitle: tmpl.isActive
                            ? "\(tmpl.interval.displayName) · \(SwissFormat.amount(calculation(for: tmpl).grandTotal, currency: tmpl.currencyCode))"
                            : "Paused · \(tmpl.interval.displayName)",
                        icon: "calendar",
                        tint: isDueNow ? ChiffresTheme.warning : ChiffresTheme.inkSecondary,
                        emphasizeAccent: isDueNow
                    )
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Linked Documents (\(linkedDocs.count))")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ChiffresTheme.inkSecondary)
                        Spacer()
                        Menu {
                            if unlinkedClientDocs.isEmpty {
                                Text("No unlinked documents for this client")
                            } else {
                                ForEach(unlinkedClientDocs.prefix(40)) { doc in
                                    Button {
                                        linkDocument(doc.id, to: tmpl.id)
                                    } label: {
                                        Text("\(doc.kind.displayName) \(doc.number.isEmpty ? "(Draft)" : doc.number) · \(SwissFormat.date(doc.issueDate)) · \(SwissFormat.amount(doc.totalDecimal, currency: doc.currencyCode))")
                                    }
                                }
                            }
                        } label: {
                            Label("Link Existing…", systemImage: "link.badge.plus")
                                .font(.caption.weight(.medium))
                        }
                        .menuStyle(.borderlessButton)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4.5)
                        .background(ChiffresTheme.surface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(ChiffresTheme.hairline, lineWidth: 1))
                        .fixedSize()
                        .disabled(unlinkedClientDocs.isEmpty)
                    }

                    VStack(spacing: 0) {
                        if linkedDocs.isEmpty {
                            VStack(spacing: 6) {
                                Image(systemName: "doc.plaintext")
                                    .font(.title3)
                                    .foregroundStyle(ChiffresTheme.inkTertiary)
                                Text("No invoices linked to this recurring schedule yet.")
                                    .font(.callout)
                                    .foregroundStyle(ChiffresTheme.inkSecondary)
                                Text("Click Generate Draft Now in the toolbar, or use Link Existing… to attach past invoices.")
                                    .font(.caption)
                                    .foregroundStyle(ChiffresTheme.inkTertiary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 28)
                        } else {
                            ForEach(Array(linkedDocs.enumerated()), id: \.element.id) { index, doc in
                                if index > 0 {
                                    Rectangle()
                                        .fill(ChiffresTheme.hairline)
                                        .frame(height: 0.5)
                                        .padding(.horizontal, 14)
                                }
                                HStack(spacing: 12) {
                                    Image(systemName: doc.kind == .invoice ? "doc.plaintext" : "doc.text")
                                        .font(.system(size: 13))
                                        .foregroundStyle(ChiffresTheme.inkTertiary)
                                        .frame(width: 18)

                                    Button("\(doc.kind.displayName) \(doc.number.isEmpty ? "(Draft)" : doc.number)") {
                                        appState.selectedSection = (doc.kind == .estimate) ? .estimates : .invoices
                                        appState.selectedDocumentId = doc.id
                                    }
                                    .buttonStyle(.chiffresLink)
                                    .font(.callout.weight(.semibold).monospacedDigit())
                                    .frame(minWidth: 130, alignment: .leading)

                                    Text(SwissFormat.date(doc.issueDate))
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(ChiffresTheme.inkTertiary)
                                        .frame(width: 78, alignment: .leading)

                                    Text(doc.title.isEmpty ? "—" : doc.title)
                                        .font(.callout)
                                        .foregroundStyle(ChiffresTheme.inkSecondary)
                                        .lineLimit(1)

                                    Spacer(minLength: 8)

                                    Text(SwissFormat.amount(doc.totalDecimal, currency: doc.currencyCode))
                                        .font(.callout.weight(.medium).monospacedDigit())
                                        .foregroundStyle(ChiffresTheme.inkPrimary)

                                    DocumentStatusBadge(document: doc)
                                        .frame(minWidth: 96, alignment: .trailing)

                                    Button {
                                        linkDocument(doc.id, to: nil)
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(ChiffresTheme.inkTertiary)
                                    }
                                    .buttonStyle(.chiffresGhost)
                                    .help("Unlink from this recurring template")
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                            }
                        }
                    }
                    .chiffresCard(cornerRadius: 12)
                }
            }
            .padding(20)
        }
        .background(ChiffresTheme.canvas)
    }

    // MARK: - Right Inspector

    private func inspectorPane(for tmpl: RecurringTemplate, linkedDocs: [Document]) -> some View {
        let linkedInvoices = linkedDocs.filter { $0.kind == .invoice }
        let paidCHF = linkedInvoices.filter { $0.status == .paid }.reduce(Decimal.zero) { $0 + $1.totalInCHF }
        let openInvoices = linkedInvoices.filter { $0.status == .sent || $0.status == .partiallyPaid }
        let openCHF = openInvoices.reduce(Decimal.zero) { $0 + $1.totalInCHF }
        let overdueCount = openInvoices.filter { $0.isOverdue() }.count

        let filteredProjects = appState.projects.filter { $0.clientId == tmpl.clientId && (!$0.archived || $0.id == tmpl.projectId) }

        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                GroupBox("Schedule") {
                    VStack(alignment: .leading, spacing: 10) {
                        inspectorField("Template Name") {
                            TextField("Annual Hosting", text: binding(\.name))
                                .textFieldStyle(.roundedBorder)
                        }
                        inspectorField("Interval") {
                            Picker("", selection: binding(\.interval)) {
                                ForEach(RecurringInterval.allCases) { i in
                                    Text(i.displayName).tag(i)
                                }
                            }
                            .labelsHidden()
                            .frame(maxWidth: .infinity)
                        }
                        inspectorField("Next Due Date") {
                            DatePicker("", selection: binding(\.nextDueDate), displayedComponents: .date)
                                .labelsHidden()
                                .controlSize(.small)
                        }
                        Toggle("Renewal reminders", isOn: binding(\.isActive))
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }
                }

                GroupBox("Client & Project") {
                    VStack(alignment: .leading, spacing: 10) {
                        inspectorField("Client") {
                            Picker("", selection: Binding(
                                get: { draft?.clientId ?? tmpl.clientId },
                                set: { newCid in
                                    draft?.clientId = newCid
                                    if let pid = draft?.projectId,
                                       let proj = appState.projects.first(where: { $0.id == pid }),
                                       proj.clientId != newCid {
                                        draft?.projectId = nil
                                    }
                                }
                            )) {
                                ForEach(appState.clients.filter { !$0.archived || $0.id == tmpl.clientId }) { c in
                                    Text(c.displayName).tag(c.id)
                                }
                            }
                            .labelsHidden()
                            .frame(maxWidth: .infinity)
                        }
                        inspectorField("Project") {
                            Picker("", selection: binding(\.projectId)) {
                                Text("— None —").tag(String?.none)
                                ForEach(filteredProjects) { p in
                                    Text(p.name).tag(Optional(p.id))
                                }
                            }
                            .labelsHidden()
                            .frame(maxWidth: .infinity)
                        }
                        inspectorField("Invoice Title") {
                            VStack(alignment: .leading, spacing: 3) {
                                TextField("Hébergement {YYYY}", text: binding(\.invoiceTitle))
                                    .textFieldStyle(.roundedBorder)
                                Text("Use {YYYY} to auto-insert the billing year.")
                                    .font(.caption2)
                                    .foregroundStyle(ChiffresTheme.inkTertiary)
                            }
                        }
                    }
                }

                GroupBox("Layout & Billing") {
                    VStack(alignment: .leading, spacing: 10) {
                        inspectorField("Layout") {
                            Picker("", selection: binding(\.layoutId)) {
                                Text("Default").tag(String?.none)
                                ForEach(matchingInvoiceLayouts) { l in
                                    Text(l.name).tag(Optional(l.id))
                                }
                            }
                            .labelsHidden()
                            .frame(maxWidth: .infinity)
                        }
                        inspectorField("Language") {
                            Picker("", selection: binding(\.language)) {
                                ForEach(DocumentLanguage.allCases) { lang in
                                    Text(lang.rawValue.uppercased()).tag(lang)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                        }
                        HStack(spacing: 8) {
                            inspectorField("Currency") {
                                Picker("", selection: binding(\.currencyCode)) {
                                    ForEach(appState.currencies) { cur in
                                        Text(cur.code).tag(cur.code)
                                    }
                                }
                                .labelsHidden()
                                .frame(maxWidth: .infinity)
                            }
                            inspectorField("Pay To") {
                                Picker("", selection: binding(\.paymentMethodId)) {
                                    Text("Default").tag(String?.none)
                                    ForEach(appState.paymentMethods) { pm in
                                        Text(pm.name).tag(Optional(pm.id))
                                    }
                                }
                                .labelsHidden()
                                .frame(maxWidth: .infinity)
                            }
                        }
                        HStack {
                            Text("Terms")
                                .font(.caption)
                                .foregroundStyle(ChiffresTheme.inkSecondary)
                            Spacer()
                            Stepper("\(tmpl.paymentDays) days", value: binding(\.paymentDays), in: 0...180)
                                .font(.caption.monospacedDigit())
                                .controlSize(.small)
                        }
                    }
                }

                GroupBox("Billing History") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Paid Total")
                                .font(.caption)
                                .foregroundStyle(ChiffresTheme.inkSecondary)
                            Spacer()
                            Text(SwissFormat.amount(paidCHF, currency: "CHF"))
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(ChiffresTheme.inkPrimary)
                        }
                        HStack {
                            Text(overdueCount > 0 ? "Overdue (\(overdueCount))" : "Open")
                                .font(.caption)
                                .foregroundStyle(overdueCount > 0 ? ChiffresTheme.critical : ChiffresTheme.inkSecondary)
                            Spacer()
                            Text(SwissFormat.amount(openCHF, currency: "CHF"))
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(overdueCount > 0 ? ChiffresTheme.critical : ChiffresTheme.inkPrimary)
                        }
                        Divider()
                        Button {
                            viewMode = .history
                        } label: {
                            Label("View \(linkedDocs.count) Linked Invoice(s)", systemImage: "clock.arrow.circlepath")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.chiffresSecondaryCompact)
                    }
                }
            }
            .padding(14)
        }
        .background(ChiffresTheme.canvas)
    }

    private func inspectorField<C: View>(_ label: LocalizedStringKey, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(ChiffresTheme.inkSecondary)
            content().frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Catalog Picker Sheet

    private var catalogPickerSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Insert from Catalog").font(.headline)
            List(appState.catalogItems.filter { !$0.archived }) { cat in
                HStack {
                    VStack(alignment: .leading) {
                        Text(cat.title).fontWeight(.medium)
                        if !cat.notes.isEmpty {
                            Text(InlineMarkup.plainText(from: cat.notes))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                    Text(SwissFormat.amount(cat.unitPriceDecimal, currency: cat.currencyCode)).monospacedDigit()
                    Button("Insert") {
                        guard let tmpl = draft else { return }
                        let nextOrder = (editorItems.filter { $0.parentItemId == nil }.map(\.sortOrder).max() ?? -1) + 1
                        editorItems.append(DocumentItem(
                            documentId: tmpl.id,
                            sortOrder: nextOrder,
                            kind: .cost,
                            title: cat.title,
                            notes: cat.notes,
                            quantity: cat.quantityDecimal,
                            unit: cat.unit,
                            unitPrice: cat.unitPriceDecimal
                        ))
                        showCatalogPicker = false
                    }
                }
            }
            .frame(minHeight: 240)
            HStack {
                Spacer()
                Button("Close") { showCatalogPicker = false }
            }
        }
        .padding(16)
        .frame(width: 460)
    }

    // MARK: - State & Autosave Lifecycle

    private func binding<T>(_ kp: WritableKeyPath<RecurringTemplate, T>) -> Binding<T> {
        Binding(get: { draft![keyPath: kp] }, set: { draft?[keyPath: kp] = $0 })
    }

    private func loadSelectedTemplate() {
        autoSaveTask?.cancel()
        autoSaveTask = nil
        isAutoSaving = false
        hasLoadedTemplate = false

        guard let id = selectedId,
              let found = appState.recurringTemplates.first(where: { $0.id == id }) else {
            draft = nil
            editorItems = []
            lastSavedTemplate = nil
            lastSavedItems = []
            previewPDFData = nil
            return
        }

        let items = RecurringItemDraft.toDocumentItems(found.items, documentId: found.id)
        draft = found
        editorItems = items
        lastSavedTemplate = found
        lastSavedItems = found.items
        hasLoadedTemplate = true
        copiedLineCount = DocumentItemClipboard.copiedLineCount
        if viewMode == .pdf { refreshPreview() }
    }

    private func refreshPreview() {
        guard let tmpl = draft else {
            previewPDFData = nil
            return
        }
        let yearStr = nextYearString(for: tmpl)
        let resolvedDoc = synthesizedDocument(for: tmpl, substituteYear: true)
        let currentDrafts = RecurringItemDraft.fromDocumentItems(editorItems)
        let resolvedItems = RecurringItemDraft.toDocumentItems(
            currentDrafts,
            documentId: tmpl.id,
            yearReplacement: yearStr,
            freshIds: false
        )
        previewPDFData = appState.renderLivePDF(for: resolvedDoc, customItems: resolvedItems)
    }

    private func scheduleAutoSave() {
        guard hasLoadedTemplate, let current = draft else { return }
        let currentDraftItems = RecurringItemDraft.fromDocumentItems(editorItems)
        guard current != lastSavedTemplate || currentDraftItems != lastSavedItems else { return }
        isAutoSaving = true
        autoSaveTask?.cancel()
        autoSaveTask = Task {
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                saveDraft(showToast: false)
            }
        }
    }

    private func flushAutoSave() {
        autoSaveTask?.cancel()
        autoSaveTask = nil
        guard hasLoadedTemplate, let current = draft else {
            isAutoSaving = false
            return
        }
        let currentDraftItems = RecurringItemDraft.fromDocumentItems(editorItems)
        if isAutoSaving || current != lastSavedTemplate || currentDraftItems != lastSavedItems {
            saveDraft(showToast: false)
        }
    }

    private func saveDraft(showToast: Bool) {
        autoSaveTask?.cancel()
        autoSaveTask = nil
        guard hasLoadedTemplate, var tmpl = draft, let store = appState.store else {
            isAutoSaving = false
            return
        }
        guard appState.recurringTemplates.contains(where: { $0.id == tmpl.id }) else {
            hasLoadedTemplate = false
            isAutoSaving = false
            return
        }
        let updatedItems = RecurringItemDraft.fromDocumentItems(editorItems)
        tmpl.items = updatedItems
        tmpl.updatedAt = Date()
        do {
            try store.saveRecurringTemplate(tmpl)
            lastSavedTemplate = tmpl
            lastSavedItems = updatedItems
            draft = tmpl
            isAutoSaving = false
            appState.reloadAll()
            if viewMode == .pdf { refreshPreview() }
            if showToast { appState.showToast("Saved recurring template") }
        } catch {
            isAutoSaving = false
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    // MARK: - Line Item & Schedule Actions

    private func createNew() {
        flushAutoSave()
        guard let store = appState.store, let firstClient = appState.clients.first(where: { !$0.archived }) else {
            appState.errorAlertMessage = "Create or import at least one client first."
            return
        }
        let tmpl = RecurringTemplate(
            name: "Annual Hosting",
            invoiceTitle: "Hébergement & Maintenance {YYYY}",
            clientId: firstClient.id,
            layoutId: appState.layouts.first(where: { $0.id == DefaultLayouts.factureSansConditionId })?.id
                ?? appState.layouts.first(where: { !$0.archived && $0.documentKind == .invoice })?.id,
            interval: .yearly,
            nextDueDate: Date(),
            items: [RecurringItemDraft(title: "Hébergement annuel {YYYY}", quantity: 1, unitPrice: 120)]
        )
        do {
            try store.saveRecurringTemplate(tmpl)
            appState.reloadAll()
            selectedId = tmpl.id
            loadSelectedTemplate()
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func duplicateTemplate(_ source: RecurringTemplate) {
        flushAutoSave()
        guard let store = appState.store else { return }
        let itemsToCopy = (source.id == draft?.id)
            ? RecurringItemDraft.fromDocumentItems(editorItems)
            : source.items
        let copy = RecurringTemplate(
            name: "\(source.name) Copy",
            invoiceTitle: source.invoiceTitle,
            clientId: source.clientId,
            projectId: source.projectId,
            layoutId: source.layoutId,
            paymentMethodId: source.paymentMethodId,
            currencyCode: source.currencyCode,
            language: source.language,
            interval: source.interval,
            nextDueDate: source.nextDueDate,
            paymentDays: source.paymentDays,
            isActive: source.isActive,
            items: itemsToCopy,
            notes: source.notes
        )
        do {
            try store.saveRecurringTemplate(copy)
            appState.reloadAll()
            selectedId = copy.id
            appState.showToast("Duplicated recurring schedule")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func toggleActive(for tmpl: RecurringTemplate) {
        if tmpl.id == draft?.id {
            draft?.isActive.toggle()
            flushAutoSave()
            return
        }
        guard let store = appState.store else { return }
        var updated = tmpl
        updated.isActive.toggle()
        do {
            try store.saveRecurringTemplate(updated)
            appState.reloadAll()
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func performDelete(_ target: RecurringTemplate) {
        if target.id == draft?.id {
            autoSaveTask?.cancel()
            autoSaveTask = nil
            hasLoadedTemplate = false
            isAutoSaving = false
            lastSavedTemplate = nil
            lastSavedItems = []
            draft = nil
            editorItems = []
        }
        templatePendingDelete = nil
        guard let store = appState.store else { return }
        do {
            try store.deleteRecurringTemplate(id: target.id)
            appState.reloadAll()
            if selectedId == target.id || selectedId == nil {
                selectedId = filteredTemplates.first?.id ?? appState.recurringTemplates.first?.id
            }
            loadSelectedTemplate()
            appState.showToast("Deleted recurring schedule")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func generateNow(_ id: String) {
        if id == draft?.id {
            flushAutoSave()
        }
        guard let store = appState.store else { return }
        do {
            let doc = try store.generateInvoice(fromRecurringId: id)
            appState.reloadAll()
            appState.selectedSection = .invoices
            appState.selectedDocumentId = doc.id
            appState.showToast("Generated Draft Invoice \(doc.number)")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func linkDocument(_ documentId: String, to templateId: String?) {
        guard let store = appState.store else { return }
        do {
            try store.setDocumentRecurringLink(documentId: documentId, recurringTemplateId: templateId)
            appState.reloadAll()
            appState.showToast(templateId == nil ? "Unlinked document" : "Linked document to recurring schedule")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func addItem(kind: LineItemKind, pctMode: DynamicPercentageMode = .subtract) {
        guard let tmpl = draft else { return }
        let nextOrder = (editorItems.filter { $0.parentItemId == nil }.map(\.sortOrder).max() ?? -1) + 1
        let defaultRate = appState.profile.defaultHourlyRateDecimal
        var newItem = DocumentItem(
            documentId: tmpl.id,
            sortOrder: nextOrder,
            kind: kind,
            title: kind == .subtotal ? "Sous-total" : "",
            quantity: kind == .cost ? 1 : 0,
            unit: "",
            unitPrice: kind == .group ? defaultRate : 0,
            percentage: kind == .dynamicCost ? 10 : 0,
            percentageMode: pctMode
        )
        if kind == .dynamicCost {
            newItem.title = pctMode == .subtract ? "Rabais (-10%)" : "Frais additionnels (+10%)"
        }
        editorItems.append(newItem)
    }

    private func addChildToGroup(parentId: String, defaultRate: Decimal) {
        guard let tmpl = draft else { return }
        let nextOrder = (editorItems.filter { $0.parentItemId == parentId }.map(\.sortOrder).max() ?? -1) + 1
        editorItems.append(DocumentItem(
            documentId: tmpl.id,
            parentItemId: parentId,
            sortOrder: nextOrder,
            kind: .cost,
            title: "",
            notes: "\(SwissFormat.shortDate(Date())) - ",
            quantity: 1,
            unit: "h",
            durationSeconds: 3600,
            unitPrice: defaultRate > 0 ? defaultRate : appState.profile.defaultHourlyRateDecimal
        ))
    }

    private func moveTopLevelItem(id: String, delta: Int) {
        var top = editorItems.filter { $0.parentItemId == nil }.sorted { $0.sortOrder < $1.sortOrder }
        guard let pos = top.firstIndex(where: { $0.id == id }) else { return }
        let newPos = pos + delta
        guard newPos >= 0 && newPos < top.count else { return }
        let moved = top.remove(at: pos)
        top.insert(moved, at: newPos)
        for (order, element) in top.enumerated() {
            if let i = editorItems.firstIndex(where: { $0.id == element.id }) {
                editorItems[i].sortOrder = order
            }
        }
    }

    private func removeItem(id: String) {
        editorItems.removeAll { $0.id == id || $0.parentItemId == id }
    }

    private func copyLine(_ line: ComputedLineItem) {
        DocumentItemClipboard.copy(line: line)
        copiedLineCount = DocumentItemClipboard.copiedLineCount
        appState.showToast(line.item.kind == .group ? "Copied group to clipboard" : "Copied line to clipboard")
    }

    private func copyAllLines() {
        guard let tmpl = draft else { return }
        let top = calculation(for: tmpl).topLevelLines
        guard !top.isEmpty else { return }
        DocumentItemClipboard.copy(lines: top)
        copiedLineCount = DocumentItemClipboard.copiedLineCount
        appState.showToast("Copied \(top.count) line(s) to clipboard")
    }

    private func pasteCopiedLines() {
        guard let tmpl = draft else { return }
        let nextOrder = (editorItems.filter { $0.parentItemId == nil }.map(\.sortOrder).max() ?? -1) + 1
        let pasted = DocumentItemClipboard.readForDocument(targetDocumentId: tmpl.id, startingSortOrder: nextOrder)
        guard !pasted.isEmpty else { return }
        editorItems.append(contentsOf: pasted)
        let addedTopCount = pasted.filter { $0.parentItemId == nil }.count
        appState.showToast("Pasted \(addedTopCount) line(s)")
    }
}

import SwiftUI
import ChiffresCore
import ChiffresPDF

/// Shared editor building blocks (documents + vouchers).
struct EditorSection<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder var content: Content

    init(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ChiffresTheme.inkSecondary)
            VStack(alignment: .leading, spacing: 14) { content }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .chiffresCard(cornerRadius: 12)
        }
    }
}

struct EditorField<Content: View>: View {
    let label: LocalizedStringKey
    @ViewBuilder var content: Content

    init(_ label: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.label = label
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            content.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct DocumentEditorView: View {
    @Environment(AppState.self) private var appState

    @State private var doc: Document
    @State private var items: [DocumentItem] = []
    @State private var payments: [Payment] = []
    @State private var auditLogs: [DocumentAuditLog] = []
    @State private var historicalFollowUps: [HistoricalFollowUp] = []
    @State private var derivedInvoices: [Document] = []

    enum EditorViewMode: String, CaseIterable, Identifiable {
        case edit = "Edit"
        case pdf = "PDF Preview"
        var id: String { rawValue }
    }

    @State private var viewMode: EditorViewMode = .edit
    @State private var showInspector: Bool = true
    @State private var sheetZoom: CGFloat = 0.92
    @State private var sheetNeedsAutoFit: Bool = true
    @State private var previewPDFData: Data?
    @State private var preferFrozenPreview: Bool = true
    @State private var inspectorTab: InspectorTab = .details

    // Action sheets
    @State private var showPaymentSheet = false
    @State private var paymentAmountText = ""
    @State private var paymentDate = Date()
    @State private var paymentMethod = "BCF"
    @State private var paymentNotes = ""

    @State private var showConvertSheet = false
    @State private var convertFull = true
    @State private var convertPercentText = "50"
    @State private var convertLabel = ""

    @State private var showUnlockAlert = false
    @State private var unlockReason = ""
    @State private var showCatalogPicker = false
    @State private var copiedLineCount: Int = DocumentItemClipboard.copiedLineCount
    @State private var hasLoadedDetails: Bool = false
    @State private var lastSavedDoc: Document?
    @State private var lastSavedItems: [DocumentItem] = []
    @State private var isAutoSaving: Bool = false
    @State private var autoSaveTask: Task<Void, Never>? = nil
    @State private var richController = RichFormattingController()

    enum InspectorTab: String, CaseIterable, Identifiable {
        case details = "Details"
        case activity = "Activity"
        var id: String { rawValue }
    }

    init(document: Document) {
        _doc = State(initialValue: document)
    }

    private var calculation: DocumentCalculation {
        PricingEngine.calculate(
            items: items,
            documentDiscountPercent: doc.documentDiscountPercentDecimal,
            vatEnabled: doc.vatEnabled,
            vatRate: doc.vatRateDecimal,
            roundToFiveCentimes: PricingEngine.shouldRoundToFiveCentimes(currencyCode: doc.currencyCode)
        )
    }

    private var filteredProjects: [Project] {
        guard let cid = doc.clientId else { return appState.projects.filter { !$0.archived } }
        return appState.projects.filter { $0.clientId == cid && !$0.archived }
    }

    private var matchingLayouts: [LayoutTemplate] {
        appState.layouts.filter { $0.documentKind == doc.kind && !$0.archived }
    }

    private var activeLayoutConfig: LayoutConfig {
        appState.layouts.first(where: { $0.id == doc.layoutId })?.config
            ?? appState.layouts.first(where: { $0.documentKind == doc.kind && $0.isDefault })?.config
            ?? LayoutConfig()
    }

    private var activeClient: Client? {
        appState.clients.first(where: { $0.id == doc.clientId })
    }

    private var activeProject: Project? {
        appState.projects.first(where: { $0.id == doc.projectId })
    }

    private var activePaymentMethod: PaymentMethod? {
        appState.paymentMethods.first(where: { $0.id == doc.paymentMethodId })
            ?? appState.paymentMethods.first(where: { $0.isDefault })
            ?? appState.paymentMethods.first
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top Action Bar
            topToolbar
            Rectangle()
                .fill(ChiffresTheme.hairline)
                .frame(height: 1)

            HStack(spacing: 0) {
                // Center: WYSIWYG A4 Paper Editor ↔ Live Multi-Page PDF Preview
                centerWorkspace
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()

                // Right: Toggleable Document Inspector (Metadata, Layout, VAT, Payments/Audit)
                if showInspector {
                    Rectangle()
                        .fill(ChiffresTheme.hairline)
                        .frame(width: 1)
                    documentInspectorPane
                        .frame(width: 296)
                        .clipped()
                }
            }
        }
        .onAppear { loadDetails() }
        .onChange(of: doc.id) { _, _ in
            copiedLineCount = DocumentItemClipboard.copiedLineCount
        }
        .onChange(of: doc) { _, _ in
            scheduleAutoSave()
        }
        .onChange(of: items) { _, _ in
            scheduleAutoSave()
        }
        .onChange(of: viewMode) { _, newMode in
            copiedLineCount = DocumentItemClipboard.copiedLineCount
            if newMode == .pdf {
                flushAutoSave()
                refreshPreview()
            }
        }
        .onChange(of: preferFrozenPreview) { _, _ in refreshPreview() }
        .onDisappear { flushAutoSave() }
        .sheet(isPresented: $showPaymentSheet) { paymentSheet }
        .sheet(isPresented: $showConvertSheet) { convertEstimateSheet }
        .sheet(isPresented: $showCatalogPicker) { catalogPickerSheet }
        .alert("Unlock Document?", isPresented: $showUnlockAlert) {
            TextField("Reason (optional)", text: $unlockReason)
            Button("Cancel", role: .cancel) { unlockReason = "" }
            Button("Unlock") { performUnlock() }
        } message: {
            Text("Unlocking will be recorded in the document's audit trail.")
        }
    }

    @ViewBuilder
    private var centerWorkspace: some View {
        if viewMode == .edit {
            VStack(spacing: 0) {
                // Compact WYSIWYG Tool Strip (Quick Add + Zoom)
                HStack(spacing: 8) {
                    if !doc.isLocked {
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
                        .help("Paste copied line(s) from another document (⇧⌘V)")

                        Divider().frame(height: 14)

                        RichFormattingToolbarButtons(controller: richController)
                    } else {
                        Label("Locked Document", systemImage: "lock.fill")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(ChiffresTheme.inkSecondary)

                        Button { copyAllLines() } label: {
                            Label("Copy All Lines", systemImage: "doc.on.doc").font(.caption)
                        }
                        .buttonStyle(.chiffresGhost)
                        .disabled(calculation.topLevelLines.isEmpty)
                        .help("Copy all lines from this locked document to paste into a draft")
                    }

                    Spacer()

                    // Zoom Controls (plus Trackpad Pinch-to-Zoom)
                    HStack(spacing: 2) {
                        Button { sheetZoom = max(0.45, (sheetZoom - 0.12)) } label: {
                            Image(systemName: "minus.magnifyingglass").font(.caption)
                        }
                        .buttonStyle(.chiffresGhost)
                        .keyboardShortcut("-", modifiers: .command)

                        Text("\(Int((sheetZoom * 100).rounded()))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(ChiffresTheme.inkSecondary)
                            .frame(minWidth: 36)

                        Button { sheetZoom = min(2.2, (sheetZoom + 0.12)) } label: {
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
                WYSIWYGDocumentSheetView(
                    doc: $doc,
                    items: $items,
                    calculation: calculation,
                    layout: activeLayoutConfig,
                    profile: appState.profile,
                    client: activeClient,
                    project: activeProject,
                    paymentMethod: activePaymentMethod,
                    assetLoader: { rel in pkg?.readAsset(relativePath: rel) },
                    fallbackLogoData: pkg?.readAsset(relativePath: activeLayoutConfig.logoAssetRelPath ?? appState.profile.logoAssetRelPath),
                    zoom: $sheetZoom,
                    needsAutoFit: $sheetNeedsAutoFit,
                    onAddItem: { kind, pctMode in addItem(kind: kind, pctMode: pctMode) },
                    onAddChildToGroup: { pid, rate in addChildToGroup(parentId: pid, defaultRate: rate) },
                    onMoveTopLevelItem: { id, delta in moveTopLevelItem(id: id, delta: delta) },
                    onRemoveItem: { id in removeItem(id: id) },
                    onOpenCatalog: { showCatalogPicker = true },
                    onUnlockRequested: { showUnlockAlert = true },
                    copiedLineCount: copiedLineCount,
                    onCopyLine: { copyLine($0) },
                    onPasteLines: { pasteCopiedLines() },
                    richController: richController
                )
            }
        } else {
            pdfPreviewPane
        }
    }

    private var documentInspectorPane: some View {
        let activityCount = payments.count + derivedInvoices.count + historicalFollowUps.count + auditLogs.count
            + (doc.recurringTemplateId != nil ? 1 : 0) + (doc.sourceEstimateId != nil ? 1 : 0)

        return VStack(spacing: 0) {
            // Clean 2-tab Inspector Header (Details | Activity) matching the 36pt WYSIWYG strip
            HStack {
                Picker("Inspector Tab", selection: $inspectorTab) {
                    ForEach(InspectorTab.allCases) { tab in
                        if tab == .activity && activityCount > 0 {
                            Text("Activity (\(activityCount))").tag(tab)
                        } else {
                            Text(tab.rawValue).tag(tab)
                        }
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            }
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(ChiffresTheme.surface)

            Rectangle()
                .fill(ChiffresTheme.hairline)
                .frame(height: 1)

            ScrollView {
                if inspectorTab == .details {
                    inspectorDetailsContent
                } else {
                    inspectorActivityContent
                }
            }
            .background(ChiffresTheme.surface)
        }
        .background(ChiffresTheme.surface)
    }

    private var inspectorDetailsContent: some View {
        let clientOptions: [(String?, String)] = [(nil, "— Select Client —")]
            + appState.clients
                .filter { !$0.archived || $0.id == doc.clientId }
                .map { (Optional($0.id), $0.displayName) }
        let projectOptions: [(String?, String)] = [(nil, "— None —")]
            + filteredProjects.map { (Optional($0.id), $0.name) }
        let layoutOptions: [(String?, String)] = matchingLayouts.map { (Optional($0.id), $0.name) }
        let currencyOptions: [(String, String)] = appState.currencies.map { ($0.code, $0.code) }
        let payMethodOptions: [(String?, String)] = [(nil, "Default Bank")]
            + appState.paymentMethods.map { (Optional($0.id), $0.name) }

        return VStack(alignment: .leading, spacing: 0) {
            if doc.isLocked {
                HStack(spacing: 8) {
                    Image(systemName: "lock.fill")
                        .font(.caption)
                        .foregroundStyle(ChiffresTheme.inkSecondary)
                    Text("Sent & protected")
                        .font(.caption)
                        .foregroundStyle(ChiffresTheme.inkSecondary)
                    Spacer()
                    Button("Unlock…") { showUnlockAlert = true }
                        .buttonStyle(.chiffresSecondaryCompact)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(ChiffresTheme.surfaceSubtle.opacity(0.6))

                Rectangle()
                    .fill(ChiffresTheme.hairline)
                    .frame(height: 1)
            }

            VStack(alignment: .leading, spacing: 0) {
                InspectorSection(title: "Client & Project", showTopDivider: false) {
                    InspectorRow(label: "Client") {
                        ChiffresMenuPicker(
                            selection: Binding(
                                get: { doc.clientId },
                                set: { newCid in
                                    doc.clientId = newCid
                                    if let pid = doc.projectId,
                                       let proj = appState.projects.first(where: { $0.id == pid }),
                                       proj.clientId != newCid {
                                        doc.projectId = nil
                                    }
                                }
                            ),
                            options: clientOptions,
                            placeholder: "— Select Client —"
                        )
                    }
                    InspectorRow(label: "Project") {
                        ChiffresMenuPicker(
                            selection: $doc.projectId,
                            options: projectOptions,
                            placeholder: "— None —"
                        )
                    }
                    InspectorRow(label: "Title") {
                        TextField("Project or period...", text: $doc.title)
                            .textFieldStyle(.roundedBorder)
                    }
                }

                InspectorSection(title: "Dates & Number") {
                    InspectorRow(label: "Number") {
                        TextField("00001", text: $doc.number)
                            .textFieldStyle(.roundedBorder)
                            .font(.callout.monospacedDigit())
                    }
                    InspectorRow(label: "Issued") {
                        DatePicker("", selection: Binding(
                            get: { doc.issueDate },
                            set: { newDate in
                                doc.issueDate = newDate
                                doc.dueDate = Calendar.current.date(byAdding: .day, value: doc.paymentDays, to: newDate)
                            }
                        ), displayedComponents: .date)
                            .labelsHidden()
                            .controlSize(.small)
                    }
                    InspectorRow(label: "Terms", alignment: .top) {
                        let computedDue = doc.dueDate
                            ?? Calendar.current.date(byAdding: .day, value: doc.paymentDays, to: doc.issueDate)
                            ?? doc.issueDate
                        VStack(alignment: .leading, spacing: 3) {
                            Stepper("\(doc.paymentDays) days", value: Binding(
                                get: { doc.paymentDays },
                                set: { newDays in
                                    doc.paymentDays = newDays
                                    doc.dueDate = Calendar.current.date(byAdding: .day, value: newDays, to: doc.issueDate)
                                }
                            ), in: 0...180)
                                .font(.caption.monospacedDigit())
                                .controlSize(.small)
                            Text("\(doc.kind == .estimate ? "Valid until" : "Due") \(SwissFormat.date(computedDue))")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(ChiffresTheme.inkTertiary)
                        }
                    }
                }

                InspectorSection(title: "Layout & Billing") {
                    InspectorRow(label: "Layout") {
                        ChiffresMenuPicker(
                            selection: $doc.layoutId,
                            options: layoutOptions,
                            placeholder: "Default Layout"
                        )
                    }
                    InspectorRow(label: "Language") {
                        Picker("", selection: $doc.language) {
                            ForEach(DocumentLanguage.allCases) { lang in
                                Text(lang.rawValue.uppercased()).tag(lang)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                    }
                    InspectorRow(label: "Currency") {
                        ChiffresMenuPicker(
                            selection: $doc.currencyCode,
                            options: currencyOptions,
                            placeholder: "CHF"
                        )
                    }
                    if doc.currencyCode != "CHF" {
                        InspectorRow(label: "FX Rate") {
                            TextField("1.00", text: $doc.exchangeRateToCHF)
                                .textFieldStyle(.roundedBorder)
                                .font(.caption.monospacedDigit())
                        }
                    }
                    if doc.kind == .invoice {
                        InspectorRow(label: "Pay To") {
                            ChiffresMenuPicker(
                                selection: $doc.paymentMethodId,
                                options: payMethodOptions,
                                placeholder: "Default Bank"
                            )
                        }
                    }
                    InspectorRow(label: "VAT") {
                        HStack(spacing: 8) {
                            Toggle("", isOn: $doc.vatEnabled)
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.small)
                            if doc.vatEnabled {
                                TextField("8.1", text: $doc.vatRate)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.caption.monospacedDigit())
                                    .frame(width: 50)
                                Text("%")
                                    .font(.caption)
                                    .foregroundStyle(ChiffresTheme.inkSecondary)
                            }
                        }
                    }
                    InspectorRow(label: "Discount") {
                        HStack(spacing: 6) {
                            TextField("0", text: $doc.documentDiscountPercent)
                                .textFieldStyle(.roundedBorder)
                                .font(.caption.monospacedDigit())
                                .frame(width: 52)
                            Text("%")
                                .font(.caption)
                                .foregroundStyle(ChiffresTheme.inkSecondary)
                        }
                    }
                }
            }
            .disabled(doc.isLocked)
        }
    }

    private var inspectorActivityContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            if doc.kind == .invoice {
                InspectorSection(title: "Payments (\(payments.count))", showTopDivider: false) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Paid")
                                .font(.caption)
                                .foregroundStyle(ChiffresTheme.inkSecondary)
                            Spacer()
                            Text(SwissFormat.amount(doc.paidDecimal, currency: doc.currencyCode))
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(ChiffresTheme.inkPrimary)
                        }
                        HStack {
                            Text("Balance due")
                                .font(.caption)
                                .foregroundStyle(ChiffresTheme.inkSecondary)
                            Spacer()
                            Text(SwissFormat.amount(doc.balanceDecimal, currency: doc.currencyCode))
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(doc.isOverdue() ? ChiffresTheme.critical : ChiffresTheme.inkPrimary)
                        }

                        if payments.isEmpty {
                            Text("No payments logged yet.")
                                .font(.caption)
                                .foregroundStyle(ChiffresTheme.inkTertiary)
                                .padding(.top, 2)
                        } else {
                            Divider()
                            ForEach(payments) { p in
                                HStack(spacing: 6) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text("\(SwissFormat.date(p.paymentDate)) · \(p.paymentMethodName)")
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(ChiffresTheme.inkSecondary)
                                        if !p.notes.isEmpty {
                                            Text(p.notes)
                                                .font(.caption2)
                                                .foregroundStyle(ChiffresTheme.inkTertiary)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer()
                                    Text(SwissFormat.amount(p.amountDecimal, currency: p.currencyCode))
                                        .font(.caption.weight(.medium).monospacedDigit())
                                    Button(role: .destructive) { deletePayment(p) } label: {
                                        Image(systemName: "trash").font(.caption2)
                                    }
                                    .buttonStyle(.chiffresGhost)
                                }
                            }
                        }

                        if doc.status != .draft && doc.status != .paid && doc.status != .cancelled {
                            Button {
                                paymentAmountText = doc.balanceDecimal.rounded(scale: 2).exactString
                                paymentDate = Date()
                                paymentMethod = appState.paymentMethods.first(where: { $0.id == doc.paymentMethodId })?.name ?? "BCF"
                                paymentNotes = ""
                                showPaymentSheet = true
                            } label: {
                                Label("Log Payment", systemImage: "banknote")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.chiffresSecondaryCompact)
                            .padding(.top, 4)
                        }
                    }
                }
            }

            InspectorSection(title: "Related", showTopDivider: doc.kind == .invoice) {
                VStack(alignment: .leading, spacing: 8) {
                    if let recId = doc.recurringTemplateId,
                       let tpl = appState.recurringTemplates.first(where: { $0.id == recId }) {
                        Button {
                            appState.selectedRecurringTemplateId = tpl.id
                            appState.selectedSection = .recurring
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                    .font(.caption)
                                Text("Recurring: \(tpl.name)")
                                    .font(.caption.weight(.medium))
                                    .lineLimit(1)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption2)
                                    .foregroundStyle(ChiffresTheme.inkTertiary)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(ChiffresTheme.surfaceSubtle.opacity(0.6), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }

                    if let srcEstId = doc.sourceEstimateId,
                       let srcEst = appState.documents.first(where: { $0.id == srcEstId }) {
                        Button("Source Estimate \(srcEst.number)") {
                            appState.selectedSection = .estimates
                            appState.selectedDocumentId = srcEst.id
                        }
                        .buttonStyle(.chiffresLink)
                        .font(.caption.weight(.medium).monospacedDigit())
                    }

                    if !derivedInvoices.isEmpty {
                        ForEach(derivedInvoices) { inv in
                            HStack {
                                Button("Invoice \(inv.number)") {
                                    appState.selectedSection = .invoices
                                    appState.selectedDocumentId = inv.id
                                }
                                .buttonStyle(.chiffresLink)
                                .font(.caption.weight(.medium).monospacedDigit())
                                Spacer()
                                Text(SwissFormat.amount(inv.totalDecimal, currency: inv.currencyCode))
                                    .font(.caption.monospacedDigit())
                                DocumentStatusBadge(document: inv)
                            }
                        }
                    }

                    if !historicalFollowUps.isEmpty {
                        ForEach(historicalFollowUps) { fup in
                            HStack {
                                Text("\(fup.kindName) \(fup.number)")
                                    .font(.caption)
                                if let sent = fup.sentDate {
                                    Text(SwissFormat.date(sent))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(ChiffresTheme.inkTertiary)
                                }
                                Spacer()
                                if let rel = fup.frozenPdfRelPath, let pkg = appState.package {
                                    Button("Open PDF") {
                                        NSWorkspace.shared.open(pkg.resolve(relativePath: rel))
                                    }
                                    .buttonStyle(.chiffresSecondaryCompact)
                                }
                            }
                        }
                    }

                    if doc.recurringTemplateId == nil && doc.sourceEstimateId == nil && derivedInvoices.isEmpty && historicalFollowUps.isEmpty {
                        Text("No related documents.")
                            .font(.caption)
                            .foregroundStyle(ChiffresTheme.inkTertiary)
                    }
                }
            }

            InspectorSection(title: "Audit Trail (\(auditLogs.count))") {
                if auditLogs.isEmpty {
                    Text("No audit entries yet.")
                        .font(.caption)
                        .foregroundStyle(ChiffresTheme.inkTertiary)
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(auditLogs) { log in
                            VStack(alignment: .leading, spacing: 1) {
                                HStack {
                                    Text(log.action)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(ChiffresTheme.inkPrimary)
                                    Spacer()
                                    Text(SwissFormat.date(log.timestamp))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(ChiffresTheme.inkTertiary)
                                }
                                if !log.details.isEmpty {
                                    Text(log.details)
                                        .font(.caption2)
                                        .foregroundStyle(ChiffresTheme.inkSecondary)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var pdfPreviewPane: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Label(
                    (doc.isLocked && doc.frozenPdfRelPath != nil && preferFrozenPreview) ? "Archived PDF Snapshot" : "Live PDF Preview",
                    systemImage: (doc.isLocked && doc.frozenPdfRelPath != nil && preferFrozenPreview) ? "lock.doc" : "doc.richtext"
                )
                .font(.caption.weight(.semibold))
                .foregroundStyle(ChiffresTheme.inkSecondary)
                .lineLimit(1)
                Spacer()
                if doc.frozenPdfRelPath != nil {
                    Toggle("Original PDF", isOn: $preferFrozenPreview)
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .fixedSize()
                }
                Button {
                    refreshPreview()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption)
                }
                .buttonStyle(.chiffresGhost)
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
    }

    // MARK: - Top Toolbar (3-Zone Studio Header)

    private var topToolbar: some View {
        StudioTopBar {
            HStack(spacing: 8) {
                Text("\(doc.kind.displayName) \(doc.number.isEmpty ? "(Draft)" : doc.number)")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(ChiffresTheme.inkPrimary)
                    .lineLimit(1)

                Menu {
                    if doc.status == .draft {
                        Button("Mark as Sent") { markAsSent() }
                        Divider()
                    }
                    if doc.kind == .estimate {
                        Button("Mark Sent") { changeStatus(.sent) }
                        Button("Mark Validated") { changeStatus(.validated) }
                        Button("Mark Declined") { changeStatus(.declined) }
                        Button("Mark Expired") { changeStatus(.expired) }
                    } else {
                        Button("Mark Sent") { changeStatus(.sent) }
                        Button("Cancel Invoice", role: .destructive) { changeStatus(.cancelled) }
                    }
                    if doc.isLocked {
                        Divider()
                        Button("Unlock for Editing…") { showUnlockAlert = true }
                    }
                } label: {
                    HStack(spacing: 4) {
                        DocumentStatusBadge(document: doc)
                        if doc.isLocked {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(ChiffresTheme.inkTertiary)
                        }
                    }
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Change status or unlock for editing")
            }
        } center: {
            Picker("View Mode", selection: $viewMode) {
                ForEach(EditorViewMode.allCases) { m in
                    Text(m.rawValue).tag(m)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
        } trailing: {
            HStack(spacing: 8) {
                if !doc.isLocked {
                    AutosaveStatusPill(isSaving: isAutoSaving)

                    Button("") { saveAll(showToast: true) }
                        .keyboardShortcut("s", modifiers: .command)
                        .frame(width: 0, height: 0)
                        .opacity(0)
                        .accessibilityHidden(true)
                }

                // Single context-aware Swiss Vermilion primary CTA per lifecycle stage
                if doc.status == .draft {
                    Button {
                        markAsSent()
                    } label: {
                        Label("Mark as Sent", systemImage: "paperplane")
                    }
                    .buttonStyle(.chiffresPrimaryCompact)
                    .fixedSize()
                    .help("Marks this \(doc.kind.displayName.lowercased()) as sent, freezes the PDF snapshot, and protects it from accidental edits.")
                } else if doc.kind == .invoice && doc.status != .paid && doc.status != .cancelled {
                    Button {
                        paymentAmountText = doc.balanceDecimal.rounded(scale: 2).exactString
                        paymentDate = Date()
                        paymentMethod = appState.paymentMethods.first(where: { $0.id == doc.paymentMethodId })?.name ?? "BCF"
                        paymentNotes = ""
                        showPaymentSheet = true
                    } label: {
                        Label("Log Payment", systemImage: "banknote")
                    }
                    .buttonStyle(.chiffresPrimaryCompact)
                    .fixedSize()
                } else if doc.kind == .estimate && doc.status != .declined && doc.status != .expired {
                    Button {
                        flushAutoSave()
                        convertFull = true
                        convertPercentText = "50"
                        convertLabel = ""
                        showConvertSheet = true
                    } label: {
                        Label("Convert to Invoice", systemImage: "arrow.right.doc.on.clipboard")
                    }
                    .buttonStyle(.chiffresPrimaryCompact)
                    .fixedSize()
                }

                Button {
                    flushAutoSave()
                    appState.exportDocumentPDF(doc, preferFrozen: preferFrozenPreview)
                } label: {
                    Label("Export PDF", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.chiffresSecondaryCompact)
                .fixedSize()
                .keyboardShortcut("e", modifiers: .command)

                CompactEllipsisMenu {
                    if doc.kind == .estimate && (doc.status == .draft || doc.status == .declined || doc.status == .expired) {
                        Button("Convert to Invoice") {
                            flushAutoSave()
                            convertFull = true
                            convertPercentText = "50"
                            convertLabel = ""
                            showConvertSheet = true
                        }
                    }
                    if let recId = doc.recurringTemplateId,
                       appState.recurringTemplates.contains(where: { $0.id == recId }) {
                        Button("Open Recurring Template") {
                            appState.selectedRecurringTemplateId = recId
                            appState.selectedSection = .recurring
                        }
                    } else {
                        Button("Make Recurring") { makeRecurring() }
                            .disabled(doc.clientId == nil)
                    }
                    Button("Copy All Lines") { copyAllLines() }
                        .disabled(calculation.topLevelLines.isEmpty)
                    Button("Duplicate as New Draft") { duplicateAsDraft() }
                    if doc.isLocked {
                        Button("Unlock for Editing…") { showUnlockAlert = true }
                    }
                    Divider()
                    Button(
                        doc.kind == .estimate ? "Delete Estimate" : "Delete Invoice",
                        role: .destructive
                    ) { deleteThisDocument() }
                }

                Button {
                    showInspector.toggle()
                } label: {
                    Image(systemName: "sidebar.right")
                }
                .buttonStyle(.chiffresGhost(active: showInspector))
                .help("Toggle Document Inspector")
            }
        }
    }

    // MARK: - Sheets

    private var paymentSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Log Payment — Invoice \(doc.number)").font(.headline)
            Form {
                TextField("Amount (\(doc.currencyCode))", text: $paymentAmountText)
                DatePicker("Payment Date", selection: $paymentDate, displayedComponents: .date)
                TextField("Method", text: $paymentMethod)
                TextField("Notes", text: $paymentNotes)
            }
            HStack {
                Spacer()
                Button("Cancel") { showPaymentSheet = false }
                    .buttonStyle(.chiffresSecondary)
                Button("Record Payment") {
                    guard let store = appState.store else { return }
                    let amt = Decimal.parse(paymentAmountText)
                    guard amt > 0 else { return }
                    do {
                        let (updated, _) = try store.logPayment(
                            documentId: doc.id,
                            amount: amt,
                            paymentDate: paymentDate,
                            methodName: paymentMethod,
                            notes: paymentNotes
                        )
                        doc = updated
                        appState.reloadAll()
                        loadDetails()
                        showPaymentSheet = false
                        appState.showToast("Payment logged")
                    } catch {
                        appState.errorAlertMessage = error.localizedDescription
                    }
                }
                .buttonStyle(.chiffresPrimary)
            }
        }
        .padding(20)
        .frame(width: 380)
    }

    private var convertEstimateSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Convert Estimate \(doc.number) to Invoice").font(.headline)
            Picker("Billing Mode", selection: $convertFull) {
                Text("Full Invoice (100% — copy all items)").tag(true)
                Text("Partial / Deposit Invoice (%)").tag(false)
            }
            .pickerStyle(.radioGroup)

            if !convertFull {
                HStack {
                    Text("Percentage:")
                    TextField("50", text: $convertPercentText).textFieldStyle(.roundedBorder).frame(width: 70)
                    Text("%")
                }
                TextField("Line description (optional, e.g. Acompte 50%)", text: $convertLabel)
                    .textFieldStyle(.roundedBorder)
            }

            HStack {
                Spacer()
                Button("Cancel") { showConvertSheet = false }
                    .buttonStyle(.chiffresSecondary)
                Button("Create Draft Invoice") {
                    guard let store = appState.store else { return }
                    do {
                        let fraction: Decimal? = convertFull ? nil : (Decimal.parse(convertPercentText) / Decimal(100))
                        let created = try store.convertEstimateToInvoice(
                            estimateId: doc.id,
                            fraction: fraction,
                            depositLabel: convertLabel.isEmpty ? nil : convertLabel
                        )
                        showConvertSheet = false
                        appState.reloadAll()
                        appState.selectedSection = .invoices
                        appState.selectedDocumentId = created.id
                        appState.showToast("Created Invoice \(created.number)")
                    } catch {
                        appState.errorAlertMessage = error.localizedDescription
                    }
                }
                .buttonStyle(.chiffresPrimary)
            }
        }
        .padding(20)
        .frame(width: 420)
    }

    private var catalogPickerSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Insert from Catalog").font(.headline)
            List(appState.catalogItems.filter { !$0.archived }) { cat in
                HStack {
                    VStack(alignment: .leading) {
                        Text(cat.title).fontWeight(.medium)
                        if !cat.notes.isEmpty { Text(cat.notes).font(.caption).foregroundStyle(.secondary) }
                    }
                    Spacer()
                    Text(SwissFormat.amount(cat.unitPriceDecimal, currency: cat.currencyCode)).monospacedDigit()
                    Button("Insert") {
                        let nextOrder = (items.filter { $0.parentItemId == nil }.map(\.sortOrder).max() ?? -1) + 1
                        items.append(DocumentItem(
                            documentId: doc.id,
                            sortOrder: nextOrder,
                            kind: .cost,
                            title: cat.title,
                            notes: cat.notes,
                            quantity: cat.quantityDecimal,
                            unit: cat.unit,
                            unitPrice: cat.unitPriceDecimal
                        ))
                        showCatalogPicker = false
                        saveAll(showToast: false)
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

    // MARK: - Logic Helpers

    private func loadDetails() {
        autoSaveTask?.cancel()
        autoSaveTask = nil
        isAutoSaving = false
        guard let store = appState.store else { return }
        if let latest = try? store.fetchDocument(id: doc.id) { doc = latest }
        items = (try? store.fetchItems(documentId: doc.id)) ?? []
        payments = (try? store.fetchPayments(documentId: doc.id)) ?? []
        auditLogs = (try? store.fetchAuditLogs(documentId: doc.id)) ?? []
        historicalFollowUps = (try? store.fetchHistoricalFollowUps(documentId: doc.id)) ?? []
        if doc.kind == .estimate {
            derivedInvoices = (try? store.fetchDerivedInvoices(estimateId: doc.id)) ?? []
        }
        copiedLineCount = DocumentItemClipboard.copiedLineCount
        lastSavedDoc = doc
        lastSavedItems = items
        hasLoadedDetails = true
        refreshPreview()
    }

    private func refreshPreview() {
        if preferFrozenPreview, doc.isLocked, let rel = doc.frozenPdfRelPath, let frozen = appState.package?.readAsset(relativePath: rel) {
            previewPDFData = frozen
        } else {
            previewPDFData = appState.renderLivePDF(for: doc, customItems: items)
        }
    }

    private func scheduleAutoSave() {
        guard hasLoadedDetails, !doc.isLocked else { return }
        guard doc != lastSavedDoc || items != lastSavedItems else { return }
        isAutoSaving = true
        autoSaveTask?.cancel()
        autoSaveTask = Task {
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                saveAll(showToast: false)
            }
        }
    }

    private func flushAutoSave() {
        autoSaveTask?.cancel()
        autoSaveTask = nil
        guard hasLoadedDetails, !doc.isLocked else {
            isAutoSaving = false
            return
        }
        if isAutoSaving || doc != lastSavedDoc || items != lastSavedItems {
            saveAll(showToast: false)
        }
    }

    private func saveAll(showToast: Bool = false) {
        autoSaveTask?.cancel()
        autoSaveTask = nil
        guard let store = appState.store, !doc.isLocked else {
            isAutoSaving = false
            return
        }
        guard (try? store.fetchDocument(id: doc.id)) != nil else {
            hasLoadedDetails = false
            isAutoSaving = false
            return
        }
        // Sync durationSeconds for hourly items
        for i in items.indices where items[i].kind == .cost {
            let expectedDuration: Int? = items[i].unit == "h"
                ? Int((items[i].quantityDecimal.doubleValue * 3600.0).rounded())
                : nil
            if items[i].durationSeconds != expectedDuration {
                items[i].durationSeconds = expectedDuration
            }
        }
        do {
            let saved = try store.saveDocument(doc, items: items)
            lastSavedDoc = saved
            lastSavedItems = items
            doc = saved
            isAutoSaving = false
            appState.reloadAll()
            if viewMode == .pdf { refreshPreview() }
            if showToast {
                appState.showToast("Saved \(doc.kind.displayName) \(doc.number)")
            }
        } catch {
            isAutoSaving = false
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func markAsSent() {
        guard let store = appState.store else { return }
        saveAll(showToast: false)
        let pdfBytes = appState.renderLivePDF(for: doc, customItems: items)
        do {
            doc = try store.markDocumentSent(documentId: doc.id, sentDate: Date(), pdfData: pdfBytes)
            appState.reloadAll()
            loadDetails()
            appState.showToast("\(doc.kind.displayName) \(doc.number) marked as sent")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func performUnlock() {
        guard let store = appState.store else { return }
        do {
            doc = try store.unlockDocument(documentId: doc.id, reason: unlockReason.isEmpty ? "Unlocked for editing" : unlockReason)
            unlockReason = ""
            preferFrozenPreview = false
            appState.reloadAll()
            loadDetails()
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func changeStatus(_ newStatus: DocumentStatus) {
        flushAutoSave()
        guard let store = appState.store else { return }
        do {
            doc = try store.updateDocumentStatus(documentId: doc.id, status: newStatus)
            appState.reloadAll()
            loadDetails()
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func deletePayment(_ p: Payment) {
        guard let store = appState.store else { return }
        do {
            if let updated = try store.deletePayment(id: p.id) { doc = updated }
            appState.reloadAll()
            loadDetails()
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func duplicateAsDraft() {
        flushAutoSave()
        guard let store = appState.store else { return }
        do {
            let copyDoc = try store.duplicateDocument(documentId: doc.id)
            appState.reloadAll()
            appState.selectedDocumentId = copyDoc.id
            appState.showToast("Duplicated as Draft \(copyDoc.number)")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func makeRecurring() {
        guard let store = appState.store else { return }
        if !doc.isLocked {
            saveAll(showToast: false)
        }
        do {
            let tpl = try store.createRecurringTemplate(fromDocumentId: doc.id)
            doc.recurringTemplateId = tpl.id
            appState.reloadAll()
            appState.selectedRecurringTemplateId = tpl.id
            appState.selectedSection = .recurring
            appState.showToast("Created recurring template “\(tpl.name)”")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func deleteThisDocument() {
        autoSaveTask?.cancel()
        autoSaveTask = nil
        hasLoadedDetails = false
        isAutoSaving = false
        guard let store = appState.store else { return }
        do {
            try store.deleteDocument(id: doc.id)
            appState.selectedDocumentId = nil
            appState.reloadAll()
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func addItem(kind: LineItemKind, pctMode: DynamicPercentageMode = .subtract) {
        let nextOrder = (items.filter { $0.parentItemId == nil }.map(\.sortOrder).max() ?? -1) + 1
        let defaultRate = appState.profile.defaultHourlyRateDecimal
        var newItem = DocumentItem(
            documentId: doc.id,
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
        items.append(newItem)
    }

    private func addChildToGroup(parentId: String, defaultRate: Decimal) {
        let nextOrder = (items.filter { $0.parentItemId == parentId }.map(\.sortOrder).max() ?? -1) + 1
        items.append(DocumentItem(
            documentId: doc.id,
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
        var top = items.filter { $0.parentItemId == nil }.sorted { $0.sortOrder < $1.sortOrder }
        guard let pos = top.firstIndex(where: { $0.id == id }) else { return }
        let newPos = pos + delta
        guard newPos >= 0 && newPos < top.count else { return }
        let moved = top.remove(at: pos)
        top.insert(moved, at: newPos)
        for (order, element) in top.enumerated() {
            if let i = items.firstIndex(where: { $0.id == element.id }) {
                items[i].sortOrder = order
            }
        }
    }

    private func removeItem(id: String) {
        items.removeAll { $0.id == id || $0.parentItemId == id }
    }

    private func copyLine(_ line: ComputedLineItem) {
        DocumentItemClipboard.copy(line: line)
        copiedLineCount = DocumentItemClipboard.copiedLineCount
        appState.showToast(line.item.kind == .group ? "Copied group to clipboard" : "Copied line to clipboard")
    }

    private func copyAllLines() {
        let top = calculation.topLevelLines
        guard !top.isEmpty else { return }
        DocumentItemClipboard.copy(lines: top)
        copiedLineCount = DocumentItemClipboard.copiedLineCount
        appState.showToast("Copied \(top.count) line(s) to clipboard")
    }

    private func pasteCopiedLines() {
        guard !doc.isLocked else { return }
        let nextOrder = (items.filter { $0.parentItemId == nil }.map(\.sortOrder).max() ?? -1) + 1
        let pasted = DocumentItemClipboard.readForDocument(targetDocumentId: doc.id, startingSortOrder: nextOrder)
        guard !pasted.isEmpty else { return }
        items.append(contentsOf: pasted)
        let addedTopCount = pasted.filter { $0.parentItemId == nil }.count
        refreshPreview()
        appState.showToast("Pasted \(addedTopCount) line(s)")
    }

    private func iconFor(_ kind: LineItemKind) -> String {
        switch kind {
        case .cost: return "list.bullet"
        case .group: return "folder"
        case .title: return "textformat"
        case .subtotal: return "sum"
        case .dynamicCost: return "percent"
        case .note: return "note.text"
        case .pageBreak: return "scissors"
        }
    }
}

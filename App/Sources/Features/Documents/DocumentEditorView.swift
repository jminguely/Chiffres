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
    @State private var bottomTab: BottomTab = .none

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
    @State private var showSettings = false
    @State private var copiedLineCount: Int = DocumentItemClipboard.copiedLineCount
    @State private var hasLoadedDetails: Bool = false
    @State private var lastSavedDoc: Document?
    @State private var lastSavedItems: [DocumentItem] = []
    @State private var isAutoSaving: Bool = false
    @State private var autoSaveTask: Task<Void, Never>? = nil
    @State private var richController = RichFormattingController()

    enum BottomTab: String, CaseIterable, Identifiable {
        case none = "Hide"
        case payments = "Payments"
        case audit = "Audit Trail"
        case related = "Related & Reminders"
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
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // Client & Project
                    GroupBox("Client & Project") {
                        VStack(alignment: .leading, spacing: 10) {
                            field("Client") {
                                Picker("", selection: $doc.clientId) {
                                    Text("— Select Client —").tag(String?.none)
                                    ForEach(appState.clients.filter { !$0.archived || $0.id == doc.clientId }) { c in
                                        Text(c.displayName).tag(Optional(c.id))
                                    }
                                }
                                .labelsHidden()
                                .frame(maxWidth: .infinity)
                            }
                            field("Project") {
                                Picker("", selection: $doc.projectId) {
                                    Text("— None —").tag(String?.none)
                                    ForEach(filteredProjects) { p in
                                        Text(p.name).tag(Optional(p.id))
                                    }
                                }
                                .labelsHidden()
                                .frame(maxWidth: .infinity)
                            }
                            field("Title / Lead") {
                                TextField("Project or billing period...", text: $doc.title)
                                    .textFieldStyle(.roundedBorder)
                            }
                        }
                        .disabled(doc.isLocked)
                    }
                    .groupBoxStyle(.chiffres)

                    // Dates & Number
                    GroupBox("Dates & Number") {
                        VStack(alignment: .leading, spacing: 10) {
                            field("Number") {
                                TextField("00001", text: $doc.number)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.callout.monospacedDigit())
                            }
                            HStack(spacing: 8) {
                                field("Issue Date") {
                                    DatePicker("", selection: $doc.issueDate, displayedComponents: .date)
                                        .labelsHidden()
                                        .controlSize(.small)
                                }
                                field(doc.kind == .estimate ? "Valid Until" : "Due Date") {
                                    DatePicker("", selection: Binding(
                                        get: { doc.dueDate ?? Calendar.current.date(byAdding: .day, value: doc.paymentDays, to: doc.issueDate) ?? doc.issueDate },
                                        set: { doc.dueDate = $0 }
                                    ), displayedComponents: .date)
                                    .labelsHidden()
                                    .controlSize(.small)
                                }
                            }
                            HStack {
                                Text("Terms").font(.caption).foregroundStyle(ChiffresTheme.inkSecondary)
                                Spacer()
                                Stepper("\(doc.paymentDays) days", value: $doc.paymentDays, in: 0...180)
                                    .font(.caption.monospacedDigit())
                                    .controlSize(.small)
                            }
                        }
                        .disabled(doc.isLocked)
                    }
                    .groupBoxStyle(.chiffres)

                    // Layout, Currency & VAT
                    GroupBox("Layout, Currency & VAT") {
                        VStack(alignment: .leading, spacing: 10) {
                            field("Layout") {
                                Picker("", selection: $doc.layoutId) {
                                    ForEach(matchingLayouts) { l in Text(l.name).tag(Optional(l.id)) }
                                }
                                .labelsHidden()
                                .frame(maxWidth: .infinity)
                            }
                            HStack(spacing: 8) {
                                field("Language") {
                                    Picker("", selection: $doc.language) {
                                        ForEach(DocumentLanguage.allCases) { lang in Text(lang.rawValue.uppercased()).tag(lang) }
                                    }
                                    .labelsHidden()
                                    .pickerStyle(.segmented)
                                }
                            }
                            HStack(spacing: 8) {
                                field("Currency") {
                                    Picker("", selection: $doc.currencyCode) {
                                        ForEach(appState.currencies) { cur in Text(cur.code).tag(cur.code) }
                                    }
                                    .labelsHidden()
                                    .frame(maxWidth: .infinity)
                                }
                                if doc.currencyCode != "CHF" {
                                    field("FX Rate") {
                                        TextField("1.00", text: $doc.exchangeRateToCHF)
                                            .textFieldStyle(.roundedBorder)
                                            .font(.caption.monospacedDigit())
                                    }
                                }
                            }
                            if doc.kind == .invoice {
                                field("Pay To") {
                                    Picker("", selection: $doc.paymentMethodId) {
                                        Text("Default Bank").tag(String?.none)
                                        ForEach(appState.paymentMethods) { pm in Text(pm.name).tag(Optional(pm.id)) }
                                    }
                                    .labelsHidden()
                                    .frame(maxWidth: .infinity)
                                }
                            }
                            Divider()
                            HStack {
                                Toggle("VAT", isOn: $doc.vatEnabled)
                                    .font(.caption)
                                Spacer()
                                if doc.vatEnabled {
                                    TextField("8.1", text: $doc.vatRate)
                                        .textFieldStyle(.roundedBorder)
                                        .font(.caption.monospacedDigit())
                                        .frame(width: 48)
                                    Text("%").font(.caption).foregroundStyle(ChiffresTheme.inkSecondary)
                                }
                            }
                            HStack {
                                Text("Discount").font(.caption).foregroundStyle(ChiffresTheme.inkSecondary)
                                Spacer()
                                TextField("0", text: $doc.documentDiscountPercent)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.caption.monospacedDigit())
                                    .frame(width: 48)
                                Text("%").font(.caption).foregroundStyle(ChiffresTheme.inkSecondary)
                            }
                        }
                        .disabled(doc.isLocked)
                    }
                    .groupBoxStyle(.chiffres)

                    // Payments / Audit / Related
                    bottomInfoSection
                }
                .padding(14)
                .frame(width: geo.size.width, alignment: .leading)
            }
        }
        .background(ChiffresTheme.surface)
    }

    private var editorMainScroll: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if doc.isLocked {
                    HStack(spacing: 10) {
                        Image(systemName: "lock.fill")
                            .font(.callout)
                            .foregroundStyle(ChiffresTheme.inkSecondary)
                        Text("This \(doc.kind.displayName.lowercased()) is locked because it was sent/finalized. Unlock explicitly to modify it.")
                            .font(.callout)
                            .foregroundStyle(ChiffresTheme.inkSecondary)
                        Spacer()
                        Button("Unlock...") { showUnlockAlert = true }
                            .buttonStyle(.chiffresSecondaryCompact)
                    }
                    .padding(12)
                    .background(ChiffresTheme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(ChiffresTheme.hairline, lineWidth: 1)
                    )
                }

                metadataSection
                lineItemsSection
                totalsSummaryCard

                // Bottom contextual drawer (Payments / Audit / Related)
                bottomInfoSection
            }
            .padding(20)
        }
        .background(ChiffresTheme.canvas)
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

    // MARK: - Top Toolbar

    private var topToolbar: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text("\(doc.kind.displayName) \(doc.number.isEmpty ? "(Draft)" : doc.number)")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                    DocumentStatusBadge(document: doc)
                    Picker("View Mode", selection: $viewMode) {
                        ForEach(EditorViewMode.allCases) { m in
                            Text(m.rawValue).tag(m)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize()
                    if let recId = doc.recurringTemplateId,
                       let tpl = appState.recurringTemplates.first(where: { $0.id == recId }) {
                        Button {
                            appState.selectedRecurringTemplateId = tpl.id
                            appState.selectedSection = .recurring
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                    .font(.system(size: 10, weight: .semibold))
                                Text(tpl.name)
                                    .font(.system(size: 11, weight: .medium))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(ChiffresTheme.inkSecondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(ChiffresTheme.surfaceSubtle, in: Capsule())
                            .overlay(Capsule().strokeBorder(ChiffresTheme.hairline, lineWidth: 0.75))
                        }
                        .buttonStyle(.plain)
                        .help("Open linked recurring template")
                    }
                }
            }

            Spacer()

            if !doc.isLocked {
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

                Button("") { saveAll(showToast: true) }
                    .keyboardShortcut("s", modifiers: .command)
                    .frame(width: 0, height: 0)
                    .opacity(0)
                    .accessibilityHidden(true)
            }

            if doc.status == .draft {
                Button {
                    finalizeAndLock()
                } label: {
                    Label("Finalize & Lock", systemImage: "checkmark.seal")
                }
                .buttonStyle(.chiffresPrimaryCompact)
                .fixedSize()
            }

            if doc.kind == .estimate {
                Menu("More") {
                    Button("Mark Sent") { changeStatus(.sent) }
                    Button("Mark Validated") { changeStatus(.validated) }
                    Button("Mark Declined") { changeStatus(.declined) }
                    Button("Mark Expired") { changeStatus(.expired) }
                    Divider()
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
                    Button("Remove Estimate", role: .destructive) { deleteThisDocument() }
                }
                .menuStyle(.borderlessButton)
                .padding(.horizontal, 10)
                .padding(.vertical, 5.5)
                .background(ChiffresTheme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(ChiffresTheme.hairline, lineWidth: 1))
                .fixedSize()

                Button {
                    flushAutoSave()
                    convertFull = true
                    convertPercentText = "50"
                    convertLabel = ""
                    showConvertSheet = true
                } label: {
                    Label("Convert to Invoice", systemImage: "arrow.right.doc.on.clipboard")
                }
                .buttonStyle(.chiffresSecondary)
            } else {
                if doc.status != .paid && doc.status != .cancelled && doc.status != .draft {
                    Button {
                        paymentAmountText = doc.balanceDecimal.rounded(scale: 2).exactString
                        paymentDate = Date()
                        paymentMethod = appState.paymentMethods.first(where: { $0.id == doc.paymentMethodId })?.name ?? "BCF"
                        paymentNotes = ""
                        showPaymentSheet = true
                    } label: {
                        Label("Log Payment", systemImage: "banknote")
                    }
                    .buttonStyle(.chiffresPrimary)
                }
                Menu("More") {
                    Button("Mark Sent") { changeStatus(.sent) }
                    Button("Cancel Invoice", role: .destructive) { changeStatus(.cancelled) }
                    Divider()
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
                    Button("Delete Document", role: .destructive) { deleteThisDocument() }
                }
                .menuStyle(.borderlessButton)
                .padding(.horizontal, 10)
                .padding(.vertical, 5.5)
                .background(ChiffresTheme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(ChiffresTheme.hairline, lineWidth: 1))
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

            Button {
                showInspector.toggle()
            } label: {
                Image(systemName: "sidebar.right")
            }
            .buttonStyle(.chiffresGhost(active: showInspector))
            .help("Toggle Document Inspector")
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
        .background(ChiffresTheme.surface)
    }

    // MARK: - Metadata Section

    private func field<C: View>(_ label: LocalizedStringKey, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            content().frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var settingsSummary: String {
        var parts = [doc.currencyCode, doc.language.displayName, "\(doc.paymentDays)d"]
        if let l = matchingLayouts.first(where: { $0.id == doc.layoutId }) { parts.insert(l.name, at: 0) }
        return parts.joined(separator: " · ")
    }

    private var metadataSection: some View {
        VStack(alignment: .leading, spacing: 24) {
          EditorSection("Client") {
            HStack(alignment: .top, spacing: 12) {
                field("Client") {
                    Picker("", selection: $doc.clientId) {
                        Text("— Select Client —").tag(String?.none)
                        ForEach(appState.clients.filter { !$0.archived || $0.id == doc.clientId }) { c in
                            Text(c.displayName).tag(Optional(c.id))
                        }
                    }
                    .labelsHidden()
                }
                field("Project") {
                    Picker("", selection: $doc.projectId) {
                        Text("— None —").tag(String?.none)
                        ForEach(filteredProjects) { p in
                            Text(p.name).tag(Optional(p.id))
                        }
                    }
                    .labelsHidden()
                }
            }
            field("Title / Lead") {
                TextField("Project or billing period...", text: $doc.title)
                    .textFieldStyle(.roundedBorder)
            }

          }
          EditorSection("Dates & terms") {
            HStack(alignment: .top, spacing: 12) {
                field("Issue Date") {
                    DatePicker("", selection: $doc.issueDate, displayedComponents: .date).labelsHidden().fixedSize()
                }
                field(doc.kind == .estimate ? "Valid Until" : "Due Date") {
                    DatePicker("", selection: Binding(
                        get: { doc.dueDate ?? Calendar.current.date(byAdding: .day, value: doc.paymentDays, to: doc.issueDate) ?? doc.issueDate },
                        set: { doc.dueDate = $0 }
                    ), displayedComponents: .date).labelsHidden().fixedSize()
                }
            }

            // Rarely changed
            DisclosureGroup(isExpanded: $showSettings) {
                Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 12) {
                    GridRow {
                        field("Number") {
                            TextField("00001", text: $doc.number).textFieldStyle(.roundedBorder)
                        }
                        field("Layout") {
                            Picker("", selection: $doc.layoutId) {
                                ForEach(matchingLayouts) { l in Text(l.name).tag(Optional(l.id)) }
                            }
                            .labelsHidden()
                        }
                    }
                    GridRow {
                        field("Language") {
                            Picker("", selection: $doc.language) {
                                ForEach(DocumentLanguage.allCases) { lang in Text(lang.displayName).tag(lang) }
                            }
                            .labelsHidden()
                        }
                        field("Currency") {
                            HStack(spacing: 6) {
                                Picker("", selection: $doc.currencyCode) {
                                    ForEach(appState.currencies) { cur in Text(cur.code).tag(cur.code) }
                                }
                                .labelsHidden()
                                if doc.currencyCode != "CHF" {
                                    TextField("Rate", text: $doc.exchangeRateToCHF)
                                        .textFieldStyle(.roundedBorder)
                                        .frame(width: 68)
                                        .help("Exchange rate to CHF")
                                }
                            }
                        }
                    }
                    GridRow {
                        field("Payment Terms") {
                            Stepper("\(doc.paymentDays) days", value: $doc.paymentDays, in: 0...180)
                        }
                        if doc.kind == .invoice {
                            field("Pay To") {
                                Picker("", selection: $doc.paymentMethodId) {
                                    Text("Default Bank").tag(String?.none)
                                    ForEach(appState.paymentMethods) { pm in Text(pm.name).tag(Optional(pm.id)) }
                                }
                                .labelsHidden()
                            }
                        } else {
                            Color.clear.frame(height: 0)
                        }
                    }
                }
                .padding(.top, 10)
            } label: {
                HStack(spacing: 8) {
                    Text("Document settings").font(.subheadline.weight(.medium))
                    if !showSettings {
                        Text(settingsSummary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
                .onTapGesture { withAnimation(.easeOut(duration: 0.2)) { showSettings.toggle() } }
            }
          }
        }
        .disabled(doc.isLocked)
    }

    // MARK: - Hierarchical Line Items Builder

    private var lineItemsSection: some View {
        let topLevel = items.filter { $0.parentItemId == nil }.sorted { $0.sortOrder < $1.sortOrder }

        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text("Line items")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text("\(topLevel.count)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer()
                    if !doc.isLocked {
                        Button { addItem(kind: .cost) } label: { Label("Line", systemImage: "plus") }
                        Button { addItem(kind: .group) } label: { Label("Group", systemImage: "plus") }
                        Menu {
                            Button("Section Title") { addItem(kind: .title) }
                            Button("Subtotal") { addItem(kind: .subtotal) }
                            Button("Percentage Discount (-)") { addItem(kind: .dynamicCost, pctMode: .subtract) }
                            Button("Percentage Surcharge (+)") { addItem(kind: .dynamicCost, pctMode: .add) }
                            Button("Note") { addItem(kind: .note) }
                            Button("Page Break") { addItem(kind: .pageBreak) }
                            Divider()
                            Button("Insert from Catalog...") { showCatalogPicker = true }
                        } label: { Image(systemName: "ellipsis") }
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .help("More blocks")
                    }
                }

                if topLevel.isEmpty {
                    Text("No line items yet. Add a Line Item, Group, or insert from Catalog.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 24)
                        .frame(maxWidth: .infinity)
                } else {
                    ForEach(Array(topLevel.enumerated()), id: \.element.id) { idx, topItem in
                        lineItemCard(itemId: topItem.id, topIndex: idx, topCount: topLevel.count)
                    }
                }
            }
        }
    }

    private func notesEditor(_ text: Binding<String>, placeholder: LocalizedStringKey, minHeight: CGFloat = 44) -> some View {
        TextEditor(text: text)
            .font(.callout)
            .scrollContentBackground(.hidden)
            .padding(.horizontal, 4).padding(.vertical, 4)
            .frame(minHeight: minHeight, maxHeight: 110)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
            .overlay(alignment: .topLeading) {
                if text.wrappedValue.isEmpty {
                    Text(placeholder).font(.callout).foregroundStyle(.tertiary)
                        .padding(.horizontal, 9).padding(.vertical, 4).allowsHitTesting(false)
                }
            }
            .disabled(doc.isLocked)
    }

    @ViewBuilder
    private func lineItemCard(itemId: String, topIndex: Int, topCount: Int) -> some View {
        if let idx = items.firstIndex(where: { $0.id == itemId }) {
            let item = items[idx]
            let computedAmt = calculation.lineAmountsById[item.id] ?? 0

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(item.kind == .cost ? "Item \(topIndex + 1)" : item.kind.displayName)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)

                    if item.isOptional && (item.kind == .cost || item.kind == .dynamicCost) {
                        Text("Optional")
                            .font(.caption2)
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(Color.primary.opacity(0.08), in: Capsule())
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    if item.kind != .title && item.kind != .note && item.kind != .pageBreak {
                        Text(SwissFormat.amount(computedAmt, currency: doc.currencyCode))
                            .font(.callout.weight(.semibold).monospacedDigit())
                    }

                    if !doc.isLocked {
                        Menu {
                            if item.kind == .cost || item.kind == .dynamicCost {
                                Toggle("Optional", isOn: $items[idx].isOptional)
                                Divider()
                            }
                            Button("Move Up") { moveTopLevelItem(id: item.id, delta: -1) }.disabled(topIndex == 0)
                            Button("Move Down") { moveTopLevelItem(id: item.id, delta: 1) }.disabled(topIndex == topCount - 1)
                            Divider()
                            Button("Delete", role: .destructive) { removeItem(id: item.id) }
                        } label: { Image(systemName: "ellipsis") }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                    }
                }

                switch item.kind {
                case .pageBreak:
                    HStack {
                        Rectangle().fill(Color.secondary.opacity(0.3)).frame(height: 1)
                        Text("PAGE BREAK").font(.caption2).foregroundStyle(.secondary)
                        Rectangle().fill(Color.secondary.opacity(0.3)).frame(height: 1)
                    }

                case .title, .subtotal:
                    TextField(item.kind == .subtotal ? "Sous-total" : "Section title...", text: $items[idx].title)
                        .textFieldStyle(.roundedBorder)
                        .disabled(doc.isLocked)

                case .note:
                    TextField("Note heading (optional)", text: $items[idx].title)
                        .textFieldStyle(.roundedBorder)
                        .disabled(doc.isLocked)
                    notesEditor($items[idx].notes, placeholder: "Note text", minHeight: 46)

                case .dynamicCost:
                    HStack(spacing: 8) {
                        TextField("Label (e.g. Rabais culturel -40%)", text: $items[idx].title)
                            .textFieldStyle(.roundedBorder)
                        Picker("", selection: $items[idx].percentageMode) {
                            Text("- Discount").tag(DynamicPercentageMode.subtract)
                            Text("+ Surcharge").tag(DynamicPercentageMode.add)
                        }
                        .labelsHidden().frame(width: 115)
                        TextField("40", text: $items[idx].percentage)
                            .textFieldStyle(.roundedBorder).frame(width: 60)
                        Text("%")
                        Picker("", selection: $items[idx].percentageScope) {
                            Text("Section").tag(DynamicPercentageScope.precedingSection)
                            Text("Total so far").tag(DynamicPercentageScope.documentSoFar)
                        }
                        .labelsHidden().frame(width: 115)
                    }
                    .disabled(doc.isLocked)

                case .cost:
                    TextField("Item title", text: $items[idx].title)
                        .textFieldStyle(.roundedBorder)
                        .disabled(doc.isLocked)
                    HStack(spacing: 8) {
                        TextField("Qty", text: $items[idx].quantity)
                            .frame(width: 56)
                        TextField("Unit", text: $items[idx].unit)
                            .frame(width: 56)
                        Text("×").foregroundStyle(.secondary)
                        TextField("Unit price", text: $items[idx].unitPrice)
                            .frame(width: 90)
                        Spacer(minLength: 0)
                    }
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .disabled(doc.isLocked)

                    notesEditor($items[idx].notes, placeholder: "Description (optional)")

                case .group:
                    HStack(spacing: 8) {
                        TextField("Group title (e.g. Développement web)", text: $items[idx].title)
                            .textFieldStyle(.roundedBorder)
                        Text("Rate:")
                            .font(.caption).foregroundStyle(.secondary)
                        TextField("120", text: $items[idx].unitPrice)
                            .textFieldStyle(.roundedBorder).frame(width: 72)
                        if !doc.isLocked {
                            Button("+ Child Entry") { addChildToGroup(parentId: item.id, defaultRate: item.unitPriceDecimal) }
                                .controlSize(.small)
                        }
                    }
                    .disabled(doc.isLocked)

                    if !items[idx].notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !doc.isLocked {
                        notesEditor($items[idx].notes, placeholder: "Description (optional)")
                    }

                    let children = items.filter { $0.parentItemId == item.id }.sorted { $0.sortOrder < $1.sortOrder }
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(children) { child in
                            if let cIdx = items.firstIndex(where: { $0.id == child.id }) {
                                let placeholder = child.title.isEmpty || child.title.lowercased() == "general"
                                    ? "Dated note (e.g. 29.05.26 - Fix bug)"
                                    : child.title
                                HStack(spacing: 6) {
                                    Text("•").foregroundStyle(.secondary)
                                    TextField(placeholder, text: $items[cIdx].notes)
                                        .textFieldStyle(.roundedBorder)
                                    TextField("Qty", text: $items[cIdx].quantity)
                                        .textFieldStyle(.roundedBorder).frame(width: 64)
                                    TextField("h", text: $items[cIdx].unit)
                                        .textFieldStyle(.roundedBorder).frame(width: 34)
                                    TextField("Rate", text: $items[cIdx].unitPrice)
                                        .textFieldStyle(.roundedBorder).frame(width: 64)
                                    if !doc.isLocked {
                                        Button(role: .destructive) { removeItem(id: child.id) } label: {
                                            Image(systemName: "minus.circle")
                                        }
                                        .buttonStyle(.borderless)
                                    }
                                }
                                .disabled(doc.isLocked)
                            }
                        }
                    }
                    .padding(.leading, 18)
                }
            }
            .padding(14)
            .chiffresCard(cornerRadius: 12)
        }
    }

    // MARK: - Totals Summary Card

    private var totalsSummaryCard: some View {
        let calc = calculation
        return VStack(spacing: 8) {
            HStack {
                Text("Subtotal").foregroundStyle(.secondary)
                Spacer()
                Text(SwissFormat.amount(calc.subtotalBeforeDocDiscount, currency: doc.currencyCode)).monospacedDigit()
            }
            HStack(spacing: 6) {
                Text("Discount").foregroundStyle(.secondary)
                TextField("0", text: $doc.documentDiscountPercent)
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 52)
                    .disabled(doc.isLocked)
                Text("%").foregroundStyle(.secondary)
                Spacer()
                if calc.documentDiscountAmount != 0 {
                    Text(SwissFormat.amount(calc.documentDiscountAmount, currency: doc.currencyCode)).monospacedDigit()
                }
            }
            HStack(spacing: 8) {
                Toggle("Swiss VAT", isOn: $doc.vatEnabled)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .foregroundStyle(doc.vatEnabled ? .primary : .secondary)
                    .disabled(doc.isLocked)
                if doc.vatEnabled {
                    Picker("", selection: $doc.vatRate) {
                        Text("8.1% Standard").tag("8.1")
                        Text("2.6% Reduced").tag("2.6")
                        Text("3.8% Lodging").tag("3.8")
                    }
                    .labelsHidden()
                    .fixedSize()
                    .disabled(doc.isLocked)
                }
                Spacer()
                if doc.vatEnabled {
                    Text(SwissFormat.amount(calc.vatAmount, currency: doc.currencyCode)).monospacedDigit()
                }
            }
            Divider().padding(.vertical, 2)
            HStack(alignment: .firstTextBaseline) {
                Text("Total").font(.headline)
                Spacer()
                Text(SwissFormat.amount(calc.grandTotal, currency: doc.currencyCode))
                    .font(.title2.weight(.bold).monospacedDigit())
            }
            if doc.kind == .invoice && doc.paidDecimal > 0 {
                HStack {
                    Text("Paid").foregroundStyle(ChiffresTheme.positive)
                    Spacer()
                    Text(SwissFormat.amount(doc.paidDecimal, currency: doc.currencyCode)).foregroundStyle(ChiffresTheme.positive).monospacedDigit()
                }
                HStack {
                    Text("Balance Due").font(.callout.weight(.semibold))
                    Spacer()
                    Text(SwissFormat.amount(max(0, calc.grandTotal - doc.paidDecimal), currency: doc.currencyCode))
                        .font(.callout.weight(.semibold).monospacedDigit())
                }
            }
        }
        .padding(16)
        .chiffresCard(cornerRadius: 12)
    }

    // MARK: - Bottom Info Drawer

    private var bottomInfoSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                ForEach(BottomTab.allCases.filter { $0 != .none }) { tab in
                    Button {
                        withAnimation(.easeOut(duration: 0.2)) { bottomTab = (bottomTab == tab) ? .none : tab }
                    } label: {
                        Text(tab.rawValue)
                            .font(.callout.weight(bottomTab == tab ? .semibold : .regular))
                            .padding(.horizontal, 11).padding(.vertical, 5)
                            .background(bottomTab == tab ? ChiffresTheme.surface : Color.clear, in: Capsule())
                            .overlay(
                                Capsule()
                                    .strokeBorder(bottomTab == tab ? ChiffresTheme.hairline : Color.clear, lineWidth: 1)
                            )
                            .foregroundStyle(bottomTab == tab ? ChiffresTheme.inkPrimary : ChiffresTheme.inkSecondary)
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }

            switch bottomTab {
            case .none:
                EmptyView()
            case .payments:
                GroupBox("Recorded Payments (\(payments.count))") {
                    if payments.isEmpty {
                        Text("No payments logged yet.").font(.caption).foregroundStyle(.secondary).padding(6)
                    } else {
                        VStack(spacing: 6) {
                            ForEach(payments) { p in
                                HStack {
                                    Text(SwissFormat.date(p.paymentDate)).monospacedDigit()
                                    Text(p.paymentMethodName).foregroundStyle(.secondary)
                                    if !p.notes.isEmpty { Text("• \(p.notes)").foregroundStyle(.secondary) }
                                    Spacer()
                                    Text(SwissFormat.amount(p.amountDecimal, currency: p.currencyCode)).fontWeight(.medium).monospacedDigit()
                                    Button(role: .destructive) { deletePayment(p) } label: { Image(systemName: "trash") }
                                        .buttonStyle(.borderless)
                                }
                                .font(.callout)
                            }
                        }
                        .padding(4)
                    }
                }
            case .audit:
                GroupBox("Audit Trail & Unlocks (\(auditLogs.count))") {
                    if auditLogs.isEmpty {
                        Text("No audit entries yet.").font(.caption).foregroundStyle(.secondary).padding(6)
                    } else {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(auditLogs) { log in
                                HStack {
                                    Text(SwissFormat.date(log.timestamp)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                    Text(log.action).font(.caption.weight(.semibold))
                                    Text(log.details).font(.caption).foregroundStyle(.secondary)
                                    Spacer()
                                }
                            }
                        }
                        .padding(4)
                    }
                }
            case .related:
                VStack(alignment: .leading, spacing: 8) {
                    if !derivedInvoices.isEmpty {
                        GroupBox("Derived Invoices (\(derivedInvoices.count))") {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(derivedInvoices) { inv in
                                    HStack {
                                        Button("Invoice \(inv.number)") {
                                            appState.selectedSection = .invoices
                                            appState.selectedDocumentId = inv.id
                                        }
                                        .buttonStyle(.chiffresLink)
                                        Spacer()
                                        Text(SwissFormat.amount(inv.totalDecimal, currency: inv.currencyCode)).monospacedDigit()
                                        DocumentStatusBadge(document: inv)
                                    }
                                }
                            }
                            .padding(4)
                        }
                    }
                    if !historicalFollowUps.isEmpty {
                        GroupBox("Archived GrandTotal Reminders (\(historicalFollowUps.count))") {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(historicalFollowUps) { fup in
                                    HStack {
                                        Text("\(fup.kindName) \(fup.number)")
                                        if let sent = fup.sentDate { Text(SwissFormat.date(sent)).foregroundStyle(.secondary) }
                                        Spacer()
                                        if let rel = fup.frozenPdfRelPath, let pkg = appState.package {
                                            Button("Open PDF") {
                                                NSWorkspace.shared.open(pkg.resolve(relativePath: rel))
                                            }
                                            .controlSize(.small)
                                        }
                                    }
                                    .font(.callout)
                                }
                            }
                            .padding(4)
                        }
                    }
                }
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

    private func finalizeAndLock() {
        guard let store = appState.store else { return }
        saveAll(showToast: false)
        let pdfBytes = appState.renderLivePDF(for: doc, customItems: items)
        do {
            doc = try store.markDocumentSent(documentId: doc.id, sentDate: Date(), pdfData: pdfBytes)
            appState.reloadAll()
            loadDetails()
            appState.showToast("\(doc.kind.displayName) \(doc.number) finalized & locked")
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

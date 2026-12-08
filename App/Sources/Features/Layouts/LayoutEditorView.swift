import SwiftUI
import AppKit
import UniformTypeIdentifiers
import ChiffresCore
import ChiffresPDF

/// Unified Swiss-precision 3-column Visual Layout Designer for Invoices, Estimates, and Vouchers.
struct LayoutEditorView: View {
    @Environment(AppState.self) private var appState

    enum LayoutSelection: Hashable {
        case document(String)
        case voucher(String)
    }

    enum LeftDrawerTab: String, CaseIterable, Identifiable {
        case layouts = "Layouts"
        case layers = "Layers"
        var id: String { rawValue }
    }

    enum CenterViewMode: String, CaseIterable, Identifiable {
        case design = "Design"
        case pdf = "PDF Preview"
        var id: String { rawValue }
    }

    @State private var selection: LayoutSelection?
    @State private var leftTab: LeftDrawerTab = .layouts
    @State private var centerMode: CenterViewMode = .design

    // Active target drafts
    @State private var draftDocLayout: LayoutTemplate?
    @State private var draftDocConfig: LayoutConfig = LayoutConfig()
    @State private var draftVoucherLayout: VoucherLayout?
    @State private var draftVoucherConfig: VoucherLayoutConfig = VoucherLayoutConfig()
    @State private var draftName: String = ""
    @State private var draftIsDefault: Bool = false

    // Shared interactive canvas state
    @State private var editorState = CanvasEditorState()

    // Live Preview & Auto-Save controls
    @State private var previewLanguage: DocumentLanguage = .fr
    @State private var previewVoucherType: VoucherType = .service
    @State private var previewPDFData: Data?
    @State private var isLoadingLayout: Bool = false
    @State private var isAutoSaving: Bool = false
    @State private var autoSaveTask: Task<Void, Never>? = nil

    @State private var inspectorWidth: CGFloat = 316
    @State private var inspectorDragStart: CGFloat? = nil
    @State private var isHoveringInspectorDivider: Bool = false

    private var activeMode: StudioTargetMode? {
        if let doc = draftDocLayout { return .document(doc.documentKind) }
        if draftVoucherLayout != nil { return .voucher }
        return nil
    }

    var body: some View {
        ResizableSplitView(
            initialLeadingWidth: 228,
            minLeadingWidth: 195,
            maxLeadingWidth: 280,
            minTrailingWidth: 680
        ) {
            leftColumn
        } trailing: {
            if let mode = activeMode {
                VStack(spacing: 0) {
                    // Unified 44pt Studio Header spanning Center + Inspector (Save & Duplicate never clip)
                    studioHeaderBar(mode: mode)

                    Divider()

                    // Flexible Center Canvas + Resizable Right Inspector
                    GeometryReader { geo in
                        let clampedInspector = min(max(inspectorWidth, 296), min(420, max(296, geo.size.width - 360)))
                        HStack(spacing: 0) {
                            centerStudioPane(mode: mode)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .clipped()

                            // Draggable divider for Right Inspector
                            ZStack {
                                Rectangle()
                                    .fill(isHoveringInspectorDivider ? ChiffresTheme.inkSecondary.opacity(0.5) : ChiffresTheme.hairline)
                                    .frame(width: 1)
                            }
                            .frame(width: 7, height: geo.size.height)
                            .contentShape(Rectangle())
                            .padding(.horizontal, -3)
                            .zIndex(2)
                            .onHover { hovering in
                                isHoveringInspectorDivider = hovering
                                if hovering { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
                            }
                            .gesture(
                                DragGesture(minimumDistance: 1)
                                    .onChanged { value in
                                        if inspectorDragStart == nil { inspectorDragStart = clampedInspector }
                                        let proposed = (inspectorDragStart ?? clampedInspector) - value.translation.width
                                        inspectorWidth = min(max(proposed, 296), 420)
                                    }
                                    .onEnded { _ in inspectorDragStart = nil }
                            )

                            CanvasInspectorPane(
                                state: editorState,
                                mode: mode,
                                layoutName: $draftName,
                                isDefaultLayout: $draftIsDefault,
                                docConfig: $draftDocConfig,
                                onUploadAsset: handleAssetUpload
                            )
                            .frame(width: clampedInspector, height: geo.size.height)
                            .clipped()
                        }
                    }
                }
            } else {
                ContentUnavailableView(
                    "Select a Layout",
                    systemImage: "rectangle.3.group",
                    description: Text("Choose an invoice, estimate, or voucher layout on the left to open the visual studio.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(ChiffresTheme.canvas)
            }
        }
        .onAppear {
            if selection == nil {
                if let firstDoc = appState.layouts.first(where: { !$0.archived }) {
                    selection = .document(firstDoc.id)
                } else if let firstVoucher = appState.voucherLayouts.first(where: { !$0.archived }) {
                    selection = .voucher(firstVoucher.id)
                }
            }
            loadSelectedLayout()
        }
        .onChange(of: selection) { _, _ in
            flushAutoSave()
            loadSelectedLayout()
        }
        .onChange(of: centerMode) { _, newMode in
            if newMode == .pdf { refreshRealPDFPreview() }
        }
        .onChange(of: previewLanguage) { _, _ in
            if centerMode == .pdf { refreshRealPDFPreview() }
        }
        .onChange(of: previewVoucherType) { _, _ in
            if centerMode == .pdf { refreshRealPDFPreview() }
        }
        .onChange(of: editorState.canvas) { _, _ in
            if centerMode == .pdf { refreshRealPDFPreview() }
            scheduleAutoSave()
        }
        .onChange(of: draftName) { _, _ in scheduleAutoSave() }
        .onChange(of: draftIsDefault) { _, _ in scheduleAutoSave() }
        .onChange(of: draftDocConfig) { _, _ in scheduleAutoSave() }
        .onDisappear { flushAutoSave() }
    }

    // MARK: - Left Column (Layouts ↔ Layers)

    private var leftColumn: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Picker("Left Drawer", selection: $leftTab) {
                    ForEach(LeftDrawerTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)

                if leftTab == .layouts {
                    Menu {
                        Button("New Invoice Layout") { createDocumentLayout(kind: .invoice) }
                        Button("New Estimate Layout") { createDocumentLayout(kind: .estimate) }
                        Divider()
                        Button("New Voucher Layout") { createVoucherLayout() }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("Create New Layout")
                } else if let mode = activeMode {
                    addBlockMenu(mode: mode)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 44)

            Divider()

            if leftTab == .layouts {
                layoutsList
            } else {
                layersList
            }
        }
        .background(ChiffresTheme.surface)
    }

    private var layoutsList: some View {
        List(selection: $selection) {
            Section("Estimates") {
                ForEach(appState.layouts.filter { $0.documentKind == .estimate && !$0.archived }) { layout in
                    documentLayoutRow(layout)
                }
            }
            Section("Invoices") {
                ForEach(appState.layouts.filter { $0.documentKind == .invoice && !$0.archived }) { layout in
                    documentLayoutRow(layout)
                }
            }
            Section("Vouchers") {
                ForEach(appState.voucherLayouts.filter { !$0.archived }) { vLayout in
                    voucherLayoutRow(vLayout)
                }
            }
        }
        .listStyle(.inset)
    }

    @ViewBuilder
    private func documentLayoutRow(_ layout: LayoutTemplate) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(layout.name).font(.body).lineLimit(1)
                HStack(spacing: 4) {
                    if layout.config.showQuantityColumn {
                        badgePill("4-col")
                    }
                    if layout.config.footerMode == .fullSwissQRBill {
                        badgePill("SIX QR")
                    }
                    if layout.config.showCGVAnnex {
                        badgePill("CGV")
                    }
                }
            }
            Spacer()
            if layout.isDefault {
                Image(systemName: "star.fill").font(.caption2).foregroundStyle(ChiffresTheme.warning)
            }
        }
        .tag(LayoutSelection.document(layout.id))
        .contextMenu {
            Button("Set as Default") { setDocumentLayoutAsDefault(layout) }
            Button("Duplicate") {
                selection = .document(layout.id)
                duplicateActiveLayout()
            }
            Divider()
            Button("Delete", role: .destructive) { deleteDocumentLayout(layout) }
        }
    }

    @ViewBuilder
    private func voucherLayoutRow(_ vLayout: VoucherLayout) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(vLayout.name).font(.body).lineLimit(1)
                badgePill(vLayout.config.pageFormat.shortName)
            }
            Spacer()
            if vLayout.isDefault {
                Image(systemName: "star.fill").font(.caption2).foregroundStyle(ChiffresTheme.warning)
            }
        }
        .tag(LayoutSelection.voucher(vLayout.id))
        .contextMenu {
            Button("Set as Default") {
                var copy = vLayout
                copy.isDefault = true
                try? appState.store?.saveVoucherLayout(copy)
                appState.reloadAll()
            }
            Button("Duplicate") {
                selection = .voucher(vLayout.id)
                duplicateActiveLayout()
            }
            Divider()
            Button("Delete", role: .destructive) { deleteVoucherLayout(vLayout) }
        }
    }

    private func badgePill(_ text: String) -> some View {
        Text(text)
            .font(.caption2)
            .foregroundStyle(ChiffresTheme.inkSecondary)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(ChiffresTheme.surfaceSubtle, in: Capsule())
    }

    // MARK: - Layers Drawer & Insert Block Menu

    private var layersList: some View {
        VStack(spacing: 0) {
            if editorState.canvas.blocks.isEmpty {
                ContentUnavailableView("No Layers", systemImage: "square.3.layers.3d")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    // Display top-most layer first (reverse z-order, like Figma/Keynote)
                    ForEach(Array(editorState.canvas.blocks.reversed()), id: \.id) { block in
                        let isSelected = editorState.selectedBlockIds.contains(block.id)
                        HStack(spacing: 8) {
                            Image(systemName: block.kind.systemImage)
                                .font(.caption)
                                .foregroundStyle(isSelected ? ChiffresTheme.vermilion : ChiffresTheme.inkSecondary)
                                .frame(width: 14)

                            Text(block.name)
                                .font(.callout)
                                .foregroundStyle(block.isVisible ? ChiffresTheme.inkPrimary : ChiffresTheme.inkTertiary)
                                .lineLimit(1)

                            Spacer()

                            Button {
                                guard let i = editorState.canvas.blocks.firstIndex(where: { $0.id == block.id }) else { return }
                                editorState.recordUndoSnapshot()
                                editorState.canvas.blocks[i].isLocked.toggle()
                            } label: {
                                Image(systemName: block.isLocked ? "lock.fill" : "lock.open")
                                    .font(.caption2)
                                    .foregroundStyle(block.isLocked ? ChiffresTheme.inkPrimary : ChiffresTheme.inkTertiary.opacity(0.5))
                            }
                            .buttonStyle(.plain)

                            Button {
                                guard let i = editorState.canvas.blocks.firstIndex(where: { $0.id == block.id }) else { return }
                                editorState.recordUndoSnapshot()
                                editorState.canvas.blocks[i].isVisible.toggle()
                            } label: {
                                Image(systemName: block.isVisible ? "eye" : "eye.slash")
                                    .font(.caption2)
                                    .foregroundStyle(block.isVisible ? ChiffresTheme.inkSecondary : ChiffresTheme.inkTertiary.opacity(0.5))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.vertical, 3)
                        .padding(.horizontal, 6)
                        .background(isSelected ? ChiffresTheme.listSelection : .clear, in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                        .onTapGesture {
                            editorState.select(block.id, additive: NSEvent.modifierFlags.contains(.shift))
                        }
                        .contextMenu {
                            Button("Bring Forward") { editorState.bringForward(block.id) }
                            Button("Send Backward") { editorState.sendBackward(block.id) }
                            Button("Duplicate") {
                                editorState.select(block.id)
                                editorState.duplicateSelection()
                            }
                            Divider()
                            Button("Delete", role: .destructive) {
                                editorState.select(block.id)
                                editorState.deleteOrHideSelection()
                            }
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
    }

    private var activeLayoutId: String {
        if let doc = draftDocLayout { return "doc-\(doc.id)" }
        if let v = draftVoucherLayout { return "voucher-\(v.id)" }
        return "none"
    }

    private func addBlockMenu(mode: StudioTargetMode) -> some View {
        Menu {
            Section("Rich Text Blocks (with Tags)") {
                Button { editorState.addRichTextTemplate(.empty) } label: { Label("Empty Text Block", systemImage: "textformat") }
                if mode.isVoucher {
                    Button { editorState.addRichTextTemplate(.voucherHero) } label: { Label("Voucher Hero (Eyebrow + Value)", systemImage: "giftcard") }
                    Button { editorState.addRichTextTemplate(.voucherRecipient) } label: { Label("Recipient & Buyer", systemImage: "person.2") }
                    Button { editorState.addRichTextTemplate(.voucherCode) } label: { Label("Code & Validity", systemImage: "barcode") }
                    Button { editorState.addRichTextTemplate(.sender) } label: { Label("Studio Address", systemImage: "building.2") }
                } else {
                    Button { editorState.addRichTextTemplate(.sender) } label: { Label("Sender Address", systemImage: "building.2") }
                    Button { editorState.addRichTextTemplate(.recipient) } label: { Label("Recipient Address", systemImage: "person.text.rectangle") }
                    Button { editorState.addRichTextTemplate(.dateLocation) } label: { Label("Date & Location", systemImage: "calendar") }
                    Button { editorState.addRichTextTemplate(.documentTitle) } label: { Label("Document Title & Project", systemImage: "doc.plaintext") }
                    Button { editorState.addRichTextTemplate(.pageCounter) } label: { Label("Page Counter (Page {page}/{pages})", systemImage: "number") }
                }
            }
            Divider()
            Section("Graphic & Specialized Blocks") {
                Button { editorState.addBlock(kind: .logo) } label: { Label("Brand Logo", systemImage: "photo.badge.checkmark") }
                Button { editorState.addBlock(kind: .customImage) } label: { Label("Image", systemImage: "photo") }
                Button { editorState.addBlock(kind: .dividerLine) } label: { Label("Divider Line", systemImage: "minus") }
                Button { editorState.addBlock(kind: .shapeRect) } label: { Label("Shape / Band", systemImage: "rectangle") }
                if !mode.isVoucher {
                    Divider()
                    Button { editorState.addBlock(kind: .lineItemsTable) } label: { Label("Line Items Table", systemImage: "tablecells") }
                    Button { editorState.addBlock(kind: .paymentFooter) } label: { Label("Totals & Payment / QR", systemImage: "qrcode") }
                }
            }
        } label: {
            Label("Add", systemImage: "plus")
                .font(.caption)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Add Block to Canvas")
    }

    // MARK: - Unified 44pt Studio Header Bar (Center + Inspector)

    private func studioHeaderBar(mode: StudioTargetMode) -> some View {
        HStack(spacing: 10) {
            // Active Layout Name + Mode Switch
            HStack(spacing: 8) {
                Text(draftName.isEmpty ? "Untitled Layout" : draftName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ChiffresTheme.inkPrimary)
                    .lineLimit(1)

                Picker("Mode", selection: $centerMode) {
                    ForEach(CenterViewMode.allCases) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
            }

            Spacer(minLength: 8)

            // Preview Sample & Language Switchers
            if mode.isVoucher {
                Picker("Sample", selection: $previewVoucherType) {
                    Text("Service").tag(VoucherType.service)
                    Text("Amount").tag(VoucherType.amount)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
            }

            Picker("Language", selection: $previewLanguage) {
                ForEach(DocumentLanguage.allCases) { lang in
                    Text(lang.rawValue.uppercased()).tag(lang)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .fixedSize()

            Divider().frame(height: 16)

            // Auto-Save status & Duplicate
            Button("Duplicate") { duplicateActiveLayout() }
                .buttonStyle(.chiffresSecondaryCompact)
                .fixedSize()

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

            // Hidden ⌘S shortcut for instant flush
            Button("") { saveActiveLayout(showToast: true) }
                .keyboardShortcut("s", modifiers: .command)
                .frame(width: 0, height: 0)
                .opacity(0)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
        .background(ChiffresTheme.surface)
    }

    // MARK: - Center Studio Pane (Canvas Tool Strip + Interactive Canvas ↔ PDF Preview)

    private func centerStudioPane(mode: StudioTargetMode) -> some View {
        VStack(spacing: 0) {
            if centerMode == .design {
                canvasToolStrip(mode: mode)
                Divider()
                InteractiveCanvasView(
                    state: editorState,
                    previewData: makeCanvasPreviewData(mode: mode)
                )
            } else {
                PDFPreviewView(pdfData: previewPDFData)
            }
        }
    }

    private func canvasToolStrip(mode: StudioTargetMode) -> some View {
        HStack(spacing: 6) {
            addBlockMenu(mode: mode)

            Divider().frame(height: 14)

            HStack(spacing: 2) {
                Button { editorState.undo() } label: { Image(systemName: "arrow.uturn.backward").font(.caption) }
                    .buttonStyle(.chiffresGhost)
                    .disabled(!editorState.canUndo)
                    .keyboardShortcut("z", modifiers: .command)
                    .help("Undo (⌘Z)")

                Button { editorState.redo() } label: { Image(systemName: "arrow.uturn.forward").font(.caption) }
                    .buttonStyle(.chiffresGhost)
                    .disabled(!editorState.canRedo)
                    .keyboardShortcut("z", modifiers: [.command, .shift])
                    .help("Redo (⇧⌘Z)")
            }

            Divider().frame(height: 14)

            // Object Actions (Copy / Paste / Duplicate / Lock / Delete — consolidated in top bar)
            HStack(spacing: 2) {
                Button {
                    editorState.copySelection(sourceLayoutId: activeLayoutId)
                    appState.showToast("Copied \(editorState.selectedBlockIds.count) block(s)")
                } label: {
                    Image(systemName: "doc.on.doc").font(.caption)
                }
                .buttonStyle(.chiffresGhost)
                .disabled(editorState.selectedBlockIds.isEmpty)
                .keyboardShortcut("c", modifiers: .command)
                .help("Copy Selected (⌘C)")

                Button {
                    let count = editorState.pasteFromClipboard(targetLayoutId: activeLayoutId)
                    if count > 0 { appState.showToast("Pasted \(count) block(s)") }
                } label: {
                    Image(systemName: "doc.on.clipboard").font(.caption)
                }
                .buttonStyle(.chiffresGhost)
                .keyboardShortcut("v", modifiers: .command)
                .help("Paste (⌘V)")

                if !editorState.selectedBlockIds.isEmpty {
                    Button { editorState.duplicateSelection() } label: {
                        Image(systemName: "plus.square.on.square").font(.caption)
                    }
                    .buttonStyle(.chiffresGhost)
                    .keyboardShortcut("d", modifiers: .command)
                    .help("Duplicate (⌘D)")

                    if let selected = editorState.primarySelectedBlock {
                        Button {
                            if let i = editorState.canvas.blocks.firstIndex(where: { $0.id == selected.id }) {
                                editorState.recordUndoSnapshot()
                                editorState.canvas.blocks[i].isLocked.toggle()
                            }
                        } label: {
                            Image(systemName: selected.isLocked ? "lock.fill" : "lock.open").font(.caption)
                        }
                        .buttonStyle(.chiffresGhost(active: selected.isLocked))
                        .help(selected.isLocked ? "Unlock Block" : "Lock Block")
                    }

                    Button(role: .destructive) { editorState.deleteOrHideSelection() } label: {
                        Image(systemName: "trash")
                            .font(.caption)
                            .foregroundStyle(ChiffresTheme.critical)
                    }
                    .buttonStyle(.chiffresGhost)
                    .help("Delete Selected Block (⌫)")
                }
            }

            Divider().frame(height: 14)

            Menu {
                Toggle("Snap Smart Guides", isOn: $editorState.snapEnabled)
                Toggle("Millimeter Rulers", isOn: $editorState.showRulers)
                Toggle("Page Margins", isOn: $editorState.showMargins)
                Toggle("Snap Grid (5 mm)", isOn: $editorState.showGrid)
                if !mode.isVoucher {
                    Divider()
                    Picker("Envelope Window Guide", selection: $editorState.envelopeGuide) {
                        ForEach(EnvelopeWindowGuide.allCases) { g in
                            Text(g.rawValue).tag(g)
                        }
                    }
                }
            } label: {
                Label("Guides", systemImage: "ruler")
                    .font(.caption)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Spacer(minLength: 4)

            // Crisp Zoom Controls (plus Trackpad Pinch-to-Zoom & ⌘+/⌘-/⌘0)
            HStack(spacing: 2) {
                Button { editorState.zoomOut() } label: {
                    Image(systemName: "minus.magnifyingglass").font(.caption)
                }
                .buttonStyle(.chiffresGhost)
                .keyboardShortcut("-", modifiers: .command)
                .help("Zoom Out (⌘-)")

                Menu {
                    Button("Fit to Window (⌘0)") { editorState.needsAutoFit = true }
                    Divider()
                    Button("50%") { editorState.setZoom(0.50) }
                    Button("75%") { editorState.setZoom(0.75) }
                    Button("100%") { editorState.setZoom(1.0) }
                    Button("125%") { editorState.setZoom(1.25) }
                    Button("150%") { editorState.setZoom(1.5) }
                    Button("200%") { editorState.setZoom(2.0) }
                } label: {
                    Text("\(Int((editorState.zoom * 100).rounded()))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(ChiffresTheme.inkSecondary)
                        .frame(minWidth: 38)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                Button { editorState.zoomIn() } label: {
                    Image(systemName: "plus.magnifyingglass").font(.caption)
                }
                .buttonStyle(.chiffresGhost)
                .keyboardShortcut("+", modifiers: .command)
                .help("Zoom In (⌘+)")

                Button("Fit") { editorState.needsAutoFit = true }
                    .buttonStyle(.chiffresGhost)
                    .font(.caption)
                    .keyboardShortcut("0", modifiers: .command)
                    .help("Fit Page to Window (⌘0)")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
        .background(ChiffresTheme.canvas)
    }

    // MARK: - Data Loading, Sync & Saving

    private func loadSelectedLayout() {
        isLoadingLayout = true
        defer { isLoadingLayout = false }

        draftDocLayout = nil
        draftVoucherLayout = nil
        previewPDFData = nil

        switch selection {
        case .document(let id):
            guard let layout = appState.layouts.first(where: { $0.id == id }) else { return }
            draftDocLayout = layout
            draftDocConfig = layout.config
            draftName = layout.name
            draftIsDefault = layout.isDefault
            let upgraded = layout.config
                .resolvedCanvas(kind: layout.documentKind)
                .upgradingLegacyTextBlocks(documentKind: layout.documentKind)
            editorState.load(upgraded)

        case .voucher(let id):
            guard let vLayout = appState.voucherLayouts.first(where: { $0.id == id }) else { return }
            draftVoucherLayout = vLayout
            draftVoucherConfig = vLayout.config
            draftName = vLayout.name
            draftIsDefault = vLayout.isDefault
            let upgraded = vLayout.config
                .resolvedCanvas()
                .upgradingLegacyTextBlocks(documentKind: nil)
            editorState.load(upgraded)

        case .none:
            break
        }

        if centerMode == .pdf {
            refreshRealPDFPreview()
        }
    }

    private func scheduleAutoSave() {
        guard !isLoadingLayout, activeMode != nil else { return }
        isAutoSaving = true
        autoSaveTask?.cancel()
        autoSaveTask = Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                saveActiveLayout(showToast: false)
                isAutoSaving = false
            }
        }
    }

    private func flushAutoSave() {
        autoSaveTask?.cancel()
        autoSaveTask = nil
        if isAutoSaving || editorState.hasUnsavedChanges {
            saveActiveLayout(showToast: false)
            isAutoSaving = false
        }
    }

    private func syncedDocumentConfig() -> LayoutConfig {
        var cfg = draftDocConfig
        let c = editorState.canvas
        cfg.canvas = c
        cfg.pageWidthPt = c.pageWidthPt
        cfg.pageHeightPt = c.pageHeightPt
        cfg.marginTopMm = c.marginTopMm
        cfg.marginBottomMm = c.marginBottomMm
        cfg.marginLeftMm = c.marginLeftMm
        cfg.marginRightMm = c.marginRightMm
        cfg.fontFamily = c.defaultFontFamily
        cfg.baseFontSizePt = c.defaultFontSizePt
        cfg.textColorHex = c.defaultTextColorHex
        cfg.mutedColorHex = c.defaultMutedColorHex
        cfg.ruleColorHex = c.defaultRuleColorHex
        if let tbl = c.blocks.first(where: { $0.kind == .lineItemsTable })?.tableConfig {
            cfg.showQuantityColumn = tbl.showQuantityColumn
            cfg.showUnitPriceColumn = tbl.showUnitPriceColumn
            cfg.quantityColumnWidthMm = tbl.quantityColumnWidthMm
            cfg.unitPriceColumnWidthMm = tbl.unitPriceColumnWidthMm
            cfg.priceColumnWidthMm = tbl.priceColumnWidthMm
            cfg.serviceColumnTitleFR = tbl.serviceColumnTitleFR
            cfg.serviceColumnTitleEN = tbl.serviceColumnTitleEN
            cfg.serviceColumnTitleDE = tbl.serviceColumnTitleDE
        }
        if let pay = c.blocks.first(where: { $0.kind == .paymentFooter })?.paymentConfig {
            cfg.footerMode = pay.footerMode
            cfg.showVatExemptionNotice = pay.showVatExemptionNotice
            cfg.signatureAssetRelPath = pay.signatureAssetRelPath
            cfg.signatureWidthMm = pay.signatureWidthMm
            cfg.signatureApprovalTextFR = pay.signatureApprovalTextFR
        }
        return cfg
    }

    private func syncedVoucherConfig() -> VoucherLayoutConfig {
        var cfg = draftVoucherConfig
        let c = editorState.canvas
        cfg.canvas = c
        cfg.fontFamily = c.defaultFontFamily
        cfg.bodyFontSizePt = c.defaultFontSizePt
        cfg.textColorHex = c.defaultTextColorHex
        cfg.mutedColorHex = c.defaultMutedColorHex
        cfg.accentColorHex = c.defaultAccentColorHex
        if let cardBg = c.cardBackgroundColorHex { cfg.backgroundColorHex = cardBg }
        if let bStyle = c.decorativeBorderStyle { cfg.borderStyle = bStyle }
        cfg.backgroundImageRelPath = c.backgroundImageRelPath
        cfg.backgroundImageOpacity = c.backgroundImageOpacity
        return cfg
    }

    private func saveActiveLayout(showToast: Bool = false) {
        guard let store = appState.store else { return }
        do {
            if var doc = draftDocLayout {
                doc.name = draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? doc.name : draftName
                doc.isDefault = draftIsDefault
                doc.config = syncedDocumentConfig()
                try store.saveLayout(doc)
                draftDocLayout = doc
                editorState.hasUnsavedChanges = false
                appState.reloadAll()
                if showToast { appState.showToast("Saved layout '\(doc.name)'") }
            } else if var vLayout = draftVoucherLayout {
                vLayout.name = draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? vLayout.name : draftName
                vLayout.isDefault = draftIsDefault
                vLayout.config = syncedVoucherConfig()
                try store.saveVoucherLayout(vLayout)
                draftVoucherLayout = vLayout
                editorState.hasUnsavedChanges = false
                appState.reloadAll()
                if showToast { appState.showToast("Saved voucher layout '\(vLayout.name)'") }
            }
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func duplicateActiveLayout() {
        guard let store = appState.store else { return }
        do {
            if var doc = draftDocLayout {
                doc.config = syncedDocumentConfig()
                let copy = try store.duplicateLayout(doc, newName: "\(draftName) Copy")
                appState.reloadAll()
                selection = .document(copy.id)
                appState.showToast("Duplicated layout")
            } else if var vLayout = draftVoucherLayout {
                vLayout.config = syncedVoucherConfig()
                let copy = try store.duplicateVoucherLayout(vLayout, newName: "\(draftName) Copy")
                appState.reloadAll()
                selection = .voucher(copy.id)
                appState.showToast("Duplicated voucher layout")
            }
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func createDocumentLayout(kind: DocumentKind) {
        guard let store = appState.store else { return }
        let preset = LayoutCanvasPresets.documentPresets(for: kind).first!
        let cfg = LayoutConfig(
            footerMode: kind == .estimate ? .estimateSignature : .swissQRAndBank,
            showCGVAnnex: true,
            canvas: preset.canvas
        )
        let newLayout = LayoutTemplate(name: "New \(kind.displayName) Layout", documentKind: kind, config: cfg)
        do {
            try store.saveLayout(newLayout)
            appState.reloadAll()
            selection = .document(newLayout.id)
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func createVoucherLayout() {
        guard let store = appState.store else { return }
        let preset = LayoutCanvasPresets.voucherPresets().first!
        let newVL = VoucherLayout(name: "New Voucher Layout", config: VoucherLayoutConfig(canvas: preset.canvas))
        do {
            try store.saveVoucherLayout(newVL)
            appState.reloadAll()
            selection = .voucher(newVL.id)
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func setDocumentLayoutAsDefault(_ layout: LayoutTemplate) {
        guard let store = appState.store else { return }
        var copy = layout
        copy.isDefault = true
        try? store.saveLayout(copy)
        appState.reloadAll()
    }

    private func deleteDocumentLayout(_ layout: LayoutTemplate) {
        guard let store = appState.store else { return }
        try? store.deleteLayout(id: layout.id)
        appState.reloadAll()
        if selection == .document(layout.id) {
            selection = appState.layouts.first.map { .document($0.id) }
                ?? appState.voucherLayouts.first.map { .voucher($0.id) }
        }
    }

    private func deleteVoucherLayout(_ vLayout: VoucherLayout) {
        guard let store = appState.store else { return }
        try? store.deleteVoucherLayout(id: vLayout.id)
        appState.reloadAll()
        if selection == .voucher(vLayout.id) {
            selection = appState.voucherLayouts.first.map { .voucher($0.id) }
                ?? appState.layouts.first.map { .document($0.id) }
        }
    }

    // MARK: - Live Preview Helpers

    private func makeCanvasPreviewData(mode: StudioTargetMode) -> CanvasPreviewData {
        let pkg = appState.package
        return CanvasPreviewData(
            mode: mode,
            language: previewLanguage,
            profile: appState.profile,
            voucherSampleType: previewVoucherType,
            assetLoader: { rel in pkg?.readAsset(relativePath: rel) },
            fallbackLogoData: pkg?.readAsset(relativePath: appState.profile.logoAssetRelPath),
            fallbackSignatureData: pkg?.readAsset(relativePath: appState.profile.signatureAssetRelPath)
        )
    }

    private func refreshRealPDFPreview() {
        let pkg = appState.package
        if let doc = draftDocLayout {
            let cfg = syncedDocumentConfig()
            let sampleClient = Client(organization: "Atelier Helvetia Sàrl", address: "Rue du Lac 14", zip: "1000", city: "Lausanne", countryCode: "CH")
            let sampleProject = Project(clientId: sampleClient.id, name: "atelier-helvetia.ch")
            let sampleDoc = Document(
                kind: doc.documentKind,
                number: doc.documentKind == .estimate ? "00081" : "00348",
                title: doc.documentKind == .estimate ? "Refonte du site web" : "Maintenance & Hébergement 2026",
                issueDate: Date(),
                paymentDays: 30,
                currencyCode: "CHF",
                language: previewLanguage
            )
            let sampleItems: [DocumentItem] = cfg.showQuantityColumn ? [
                DocumentItem(documentId: sampleDoc.id, sortOrder: 0, kind: .cost, title: "Développement web", notes: "• 29.05.26 - Corrections & optimisations\n• 16.08.26 - Intégration logos et design", quantity: 5, unit: "h", durationSeconds: 18000, unitPrice: 120),
                DocumentItem(documentId: sampleDoc.id, sortOrder: 1, kind: .cost, title: "Workshop de conception", notes: "• 3h de séance matin", quantity: 1, unit: "", unitPrice: 385),
                DocumentItem(documentId: sampleDoc.id, sortOrder: 2, kind: .subtotal, title: "Sous-total")
            ] : [
                DocumentItem(documentId: sampleDoc.id, sortOrder: 0, kind: .cost, title: "Phase 1 : Architecture & Backend", notes: "Installation, configuration et migration des données.\nMise en place de l’API multilingue (FR, DE, IT).", quantity: 20, unit: "h", unitPrice: 120),
                DocumentItem(documentId: sampleDoc.id, sortOrder: 1, kind: .cost, title: "Phase 2 : Intégration UI/UX", notes: "Page <b>Accueil</b> : Intégration design et animations.\nPage <b>Agenda</b> : Filtres dynamiques.", quantity: 30, unit: "h", unitPrice: 120),
                DocumentItem(documentId: sampleDoc.id, sortOrder: 2, kind: .subtotal, title: "Sous-total"),
                DocumentItem(documentId: sampleDoc.id, sortOrder: 3, kind: .dynamicCost, title: "Rabais de soutien culturel (-20%)", percentage: 20, percentageMode: .subtract)
            ]
            let ctx = DocumentRenderContext(
                document: sampleDoc,
                items: sampleItems,
                profile: appState.profile,
                client: sampleClient,
                project: sampleProject,
                paymentMethod: appState.paymentMethods.first(where: { $0.isDefault }) ?? appState.paymentMethods.first,
                layout: cfg,
                logoData: pkg?.readAsset(relativePath: cfg.logoAssetRelPath ?? appState.profile.logoAssetRelPath),
                signatureData: pkg?.readAsset(relativePath: cfg.signatureAssetRelPath ?? appState.profile.signatureAssetRelPath),
                assetLoader: { rel in pkg?.readAsset(relativePath: rel) }
            )
            previewPDFData = DocumentPDFRenderer.renderPDFData(context: ctx)
        } else if draftVoucherLayout != nil {
            let cfg = syncedVoucherConfig()
            let now = Date()
            let sample = Voucher(
                code: "BC-2026-0001",
                source: .stripe,
                status: .issued,
                voucherType: previewVoucherType,
                deliveryType: .printAtHome,
                buyerName: "Marie Dupont",
                buyerEmail: "marie@example.ch",
                recipientName: "Paul",
                serviceId: "massage-sur-mesure-60",
                serviceName: "Massage sur-mesure (60 min)",
                serviceOriginalPriceCHF: 120,
                serviceVoucherPriceCHF: 96,
                voucherValueCHF: previewVoucherType == .service ? 96 : 200,
                shippingFeeCHF: 0,
                amountPaidCHF: previewVoucherType == .service ? 96 : 200,
                purchaseDate: now,
                validUntil: Calendar.current.date(byAdding: .year, value: 1, to: now),
                language: previewLanguage
            )
            previewPDFData = appState.renderVoucherPDF(for: sample, customLayout: cfg)
        }
    }

    private func handleAssetUpload(_ purpose: CanvasInspectorPane.InspectorAssetPurpose) {
        guard let pkg = appState.package else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf, .png, .jpeg]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) else { return }
        let ext = url.pathExtension.lowercased()
        let unique = UUID().uuidString.prefix(8)
        let rel = "assets/layout-\(unique).\(ext)"
        guard let savedRel = try? pkg.writeAsset(data: data, relativePath: rel) else { return }

        editorState.recordUndoSnapshot()
        switch purpose {
        case .blockLogo(let blockId):
            if let idx = editorState.canvas.blocks.firstIndex(where: { $0.id == blockId }) {
                var cfg = editorState.canvas.blocks[idx].logoConfig ?? LogoBlockConfig()
                cfg.assetRelPath = savedRel
                editorState.canvas.blocks[idx].logoConfig = cfg
            }
        case .blockImage(let blockId):
            if let idx = editorState.canvas.blocks.firstIndex(where: { $0.id == blockId }) {
                var cfg = editorState.canvas.blocks[idx].imageConfig ?? CustomImageBlockConfig()
                cfg.assetRelPath = savedRel
                editorState.canvas.blocks[idx].imageConfig = cfg
            }
        case .paymentSignature(let blockId):
            if let idx = editorState.canvas.blocks.firstIndex(where: { $0.id == blockId }) {
                var cfg = editorState.canvas.blocks[idx].paymentConfig ?? PaymentFooterBlockConfig()
                cfg.signatureAssetRelPath = savedRel
                editorState.canvas.blocks[idx].paymentConfig = cfg
            }
        case .pageBackground:
            editorState.canvas.backgroundImageRelPath = savedRel
        }
    }
}

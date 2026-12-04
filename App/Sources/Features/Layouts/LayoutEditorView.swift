import SwiftUI
import AppKit
import UniformTypeIdentifiers
import ChiffresCore
import ChiffresPDF

struct LayoutEditorView: View {
    @Environment(AppState.self) private var appState

    enum LayoutSelection: Hashable {
        case document(String)
        case voucher(String)
    }

    @State private var selection: LayoutSelection?
    @State private var draftLayout: LayoutTemplate?
    @State private var draftConfig: LayoutConfig = LayoutConfig()
    @State private var previewLanguage: DocumentLanguage = .fr
    @State private var previewPDFData: Data?
    @State private var selectedInspectorTab: InspectorTab = .page

    enum InspectorTab: String, CaseIterable, Identifiable {
        case page = "Page"
        case header = "Header"
        case table = "Table"
        case footer = "Footer"
        case cgv = "CGV"

        var id: String { rawValue }
    }

    var body: some View {
        ResizableSplitView(
            initialLeadingWidth: 230,
            minLeadingWidth: 195,
            maxLeadingWidth: 290,
            minTrailingWidth: 740
        ) {
            // Left: Named layouts list
            VStack(spacing: 0) {
                HStack {
                    Text("Layouts")
                        .font(.headline)
                    Spacer()
                    Menu {
                        Button("New Estimate Layout") { createLayout(kind: .estimate) }
                        Button("New Invoice Layout") { createLayout(kind: .invoice) }
                        Divider()
                        Button("New Voucher Layout") { createVoucherLayout() }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)

                Divider()

                List(selection: $selection) {
                    Section("Estimates") {
                        ForEach(appState.layouts.filter { $0.documentKind == .estimate && !$0.archived }) { layout in
                            layoutRow(layout)
                        }
                    }
                    Section("Invoices") {
                        ForEach(appState.layouts.filter { $0.documentKind == .invoice && !$0.archived }) { layout in
                            layoutRow(layout)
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
        } trailing: {
            if case .voucher(let vid) = selection,
               let vLayout = appState.voucherLayouts.first(where: { $0.id == vid }) {
                VoucherLayoutEditorPane(layout: vLayout) { duplicated in
                    selection = .voucher(duplicated.id)
                }
                .id(vLayout.id)
            } else if let layout = draftLayout {
                ResizableSplitView(
                    initialLeadingWidth: 410,
                    minLeadingWidth: 360,
                    maxLeadingWidth: 520,
                    minTrailingWidth: 360
                ) {
                    // Center: Structured visual controls inspector
                    VStack(spacing: 0) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(layout.name)
                                    .font(.title3.weight(.semibold))
                                    .lineLimit(1)
                                Text(layout.documentKind.displayName + (layout.isDefault ? " • Default" : ""))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Duplicate") { duplicateSelected() }
                            Button("Save Layout") { saveCurrentLayout() }
                                .buttonStyle(.borderedProminent)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)

                        Picker("Section", selection: $selectedInspectorTab) {
                            ForEach(InspectorTab.allCases) { tab in
                                Text(tab.rawValue).tag(tab)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 10)

                        Divider()

                        ScrollView {
                            VStack(alignment: .leading, spacing: 16) {
                                switch selectedInspectorTab {
                                case .page: pageAndTypographyInspector
                                case .header: headerAndLogoInspector
                                case .table: tableColumnsInspector
                                case .footer: footerAndQRInspector
                                case .cgv: cgvAnnexInspector
                                }
                            }
                            .padding(16)
                        }
                    }
                } trailing: {
                    // Right: Live A4 multi-page PDFKit preview
                    VStack(spacing: 0) {
                        HStack(spacing: 10) {
                            Label("Live A4 Preview", systemImage: "doc.viewfinder")
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                            Spacer()
                            Picker("Preview Language", selection: $previewLanguage) {
                                ForEach(DocumentLanguage.allCases) { lang in
                                    Text(lang.displayName).tag(lang)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .fixedSize()
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(.bar)

                        Divider()

                        PDFPreviewView(pdfData: previewPDFData)
                    }
                }
            } else {
                ContentUnavailableView("Select a Layout", systemImage: "rectangle.3.group", description: Text("Choose a layout on the left to customize typography, columns, QR footer, and CGV annex."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            if selection == nil {
                if let firstDoc = appState.layouts.first {
                    selection = .document(firstDoc.id)
                } else if let firstVoucher = appState.voucherLayouts.first {
                    selection = .voucher(firstVoucher.id)
                }
            }
            loadSelectedLayout()
        }
        .onChange(of: selection) { _, _ in loadSelectedLayout() }
        .onChange(of: draftConfig) { _, _ in refreshLivePreview() }
        .onChange(of: previewLanguage) { _, _ in refreshLivePreview() }
    }

    @ViewBuilder
    private func layoutRow(_ layout: LayoutTemplate) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(layout.name)
                    .font(.body)
                HStack(spacing: 4) {
                    if layout.config.showQuantityColumn {
                        Text("4-col").font(.caption2).padding(.horizontal, 4).background(.secondary.opacity(0.15), in: Capsule())
                    }
                    if layout.config.showCGVAnnex {
                        Text("CGV").font(.caption2).padding(.horizontal, 4).background(.secondary.opacity(0.15), in: Capsule())
                    }
                }
                .foregroundStyle(.secondary)
            }
            Spacer()
            if layout.isDefault {
                Image(systemName: "star.fill")
                    .font(.caption2)
                    .foregroundStyle(.yellow)
            }
        }
        .tag(LayoutSelection.document(layout.id))
        .contextMenu {
            Button("Set as Default") { setAsDefault(layout) }
            Button("Duplicate") {
                selection = .document(layout.id)
                duplicateSelected()
            }
            Divider()
            Button("Delete", role: .destructive) { deleteLayout(layout) }
        }
    }

    @ViewBuilder
    private func voucherLayoutRow(_ vLayout: VoucherLayout) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(vLayout.name)
                    .font(.body)
                Text(vLayout.config.pageFormat.shortName)
                    .font(.caption2)
                    .padding(.horizontal, 4)
                    .background(.secondary.opacity(0.15), in: Capsule())
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if vLayout.isDefault {
                Image(systemName: "star.fill")
                    .font(.caption2)
                    .foregroundStyle(.yellow)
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
            Button("Delete", role: .destructive) {
                try? appState.store?.deleteVoucherLayout(id: vLayout.id)
                appState.reloadAll()
                if selection == .voucher(vLayout.id) {
                    selection = appState.voucherLayouts.first.map { .voucher($0.id) }
                        ?? appState.layouts.first.map { .document($0.id) }
                }
            }
        }
    }

    // MARK: - Inspector Sections

    private var pageAndTypographyInspector: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let _ = draftLayout {
                GroupBox("General") {
                    VStack(alignment: .leading, spacing: 10) {
                        TextField("Layout Name", text: Binding(
                            get: { draftLayout?.name ?? "" },
                            set: { draftLayout?.name = $0 }
                        ))
                        Picker("Document Kind", selection: Binding(
                            get: { draftLayout?.documentKind ?? .invoice },
                            set: { draftLayout?.documentKind = $0 }
                        )) {
                            ForEach(DocumentKind.allCases) { k in Text(k.displayName).tag(k) }
                        }
                        Toggle("Set as default for this document type", isOn: Binding(
                            get: { draftLayout?.isDefault ?? false },
                            set: { draftLayout?.isDefault = $0 }
                        ))
                    }
                    .padding(6)
                }
            }

            GroupBox("Margins (mm)") {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                    GridRow {
                        Text("Top"); Slider(value: $draftConfig.marginTopMm, in: 10...45, step: 1); Text("\(Int(draftConfig.marginTopMm)) mm").monospacedDigit().frame(width: 44)
                    }
                    GridRow {
                        Text("Bottom"); Slider(value: $draftConfig.marginBottomMm, in: 10...45, step: 1); Text("\(Int(draftConfig.marginBottomMm)) mm").monospacedDigit().frame(width: 44)
                    }
                    GridRow {
                        Text("Left"); Slider(value: $draftConfig.marginLeftMm, in: 10...35, step: 1); Text("\(Int(draftConfig.marginLeftMm)) mm").monospacedDigit().frame(width: 44)
                    }
                    GridRow {
                        Text("Right"); Slider(value: $draftConfig.marginRightMm, in: 10...35, step: 1); Text("\(Int(draftConfig.marginRightMm)) mm").monospacedDigit().frame(width: 44)
                    }
                }
                .padding(6)
            }

            GroupBox("Typography") {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("Font Family", selection: $draftConfig.fontFamily) {
                        Text("Helvetica Neue").tag("Helvetica Neue")
                        Text("Avenir Next").tag("Avenir Next")
                        Text("SF Pro").tag("SF Pro")
                        Text("Georgia").tag("Georgia")
                        Text("Futura").tag("Futura")
                    }
                    HStack {
                        Text("Body Size")
                        Slider(value: $draftConfig.baseFontSizePt, in: 7.5...12.5, step: 0.5)
                        Text(String(format: "%.1f pt", draftConfig.baseFontSizePt)).monospacedDigit().frame(width: 48)
                    }
                    HStack {
                        Text("Notes Size")
                        Slider(value: $draftConfig.notesFontSizePt, in: 7.0...11.5, step: 0.2)
                        Text(String(format: "%.1f pt", draftConfig.notesFontSizePt)).monospacedDigit().frame(width: 48)
                    }
                    HStack {
                        Text("Text Hex")
                        TextField("#111111", text: $draftConfig.textColorHex).textFieldStyle(.roundedBorder)
                        Text("Rules Hex")
                        TextField("#222222", text: $draftConfig.ruleColorHex).textFieldStyle(.roundedBorder)
                    }
                }
                .padding(6)
            }
        }
    }

    private var headerAndLogoInspector: some View {
        VStack(alignment: .leading, spacing: 14) {
            GroupBox("Brand Logo") {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Show Logo", isOn: $draftConfig.showLogo)
                    HStack {
                        Text("Logo Size")
                        Slider(value: $draftConfig.logoSizeMm, in: 8...32, step: 0.5)
                        Text(String(format: "%.1f mm", draftConfig.logoSizeMm)).monospacedDigit().frame(width: 52)
                    }
                    HStack {
                        Text("Asset: \(draftConfig.logoAssetRelPath ?? "Monogram fallback")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Choose Logo (PDF/PNG)...") { uploadAsset(isLogo: true) }
                    }
                }
                .padding(6)
            }

            GroupBox("Address & Header Positioning (mm)") {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                    GridRow {
                        Text("Date X"); Slider(value: $draftConfig.dateBlockXMm, in: 90...150, step: 1); Text("\(Int(draftConfig.dateBlockXMm)) mm").monospacedDigit().frame(width: 46)
                    }
                    GridRow {
                        Text("Recipient X"); Slider(value: $draftConfig.recipientXMm, in: 90...150, step: 1); Text("\(Int(draftConfig.recipientXMm)) mm").monospacedDigit().frame(width: 46)
                    }
                    GridRow {
                        Text("Recipient Y"); Slider(value: $draftConfig.recipientYMm, in: 35...85, step: 1); Text("\(Int(draftConfig.recipientYMm)) mm").monospacedDigit().frame(width: 46)
                    }
                    GridRow {
                        Text("Doc Title Y"); Slider(value: $draftConfig.documentHeaderYMm, in: 70...130, step: 1); Text("\(Int(draftConfig.documentHeaderYMm)) mm").monospacedDigit().frame(width: 46)
                    }
                }
                .padding(6)
            }
        }
    }

    private var tableColumnsInspector: some View {
        VStack(alignment: .leading, spacing: 14) {
            GroupBox("Visible Columns") {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Show Quantity Column (Quantité / 05:00 h)", isOn: $draftConfig.showQuantityColumn)
                    Toggle("Show Unit Price Column (Prix unitaire)", isOn: $draftConfig.showUnitPriceColumn)
                    Divider()
                    if draftConfig.showQuantityColumn {
                        HStack {
                            Text("Qty Width"); Slider(value: $draftConfig.quantityColumnWidthMm, in: 14...36, step: 1)
                            Text("\(Int(draftConfig.quantityColumnWidthMm)) mm").monospacedDigit().frame(width: 46)
                        }
                    }
                    if draftConfig.showUnitPriceColumn {
                        HStack {
                            Text("Unit Width"); Slider(value: $draftConfig.unitPriceColumnWidthMm, in: 16...36, step: 1)
                            Text("\(Int(draftConfig.unitPriceColumnWidthMm)) mm").monospacedDigit().frame(width: 46)
                        }
                    }
                    HStack {
                        Text("Price Width"); Slider(value: $draftConfig.priceColumnWidthMm, in: 18...38, step: 1)
                        Text("\(Int(draftConfig.priceColumnWidthMm)) mm").monospacedDigit().frame(width: 46)
                    }
                }
                .padding(6)
            }

            GroupBox("Service Column Header Labels") {
                VStack(alignment: .leading, spacing: 8) {
                    LabeledContent("Français") { TextField("", text: $draftConfig.serviceColumnTitleFR).textFieldStyle(.roundedBorder) }
                    LabeledContent("English") { TextField("", text: $draftConfig.serviceColumnTitleEN).textFieldStyle(.roundedBorder) }
                    LabeledContent("Deutsch") { TextField("", text: $draftConfig.serviceColumnTitleDE).textFieldStyle(.roundedBorder) }
                }
                .padding(6)
            }
        }
    }

    private var footerAndQRInspector: some View {
        VStack(alignment: .leading, spacing: 14) {
            GroupBox("Footer Style") {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("Footer Block", selection: $draftConfig.footerMode) {
                        ForEach(LayoutFooterMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    Toggle("Show VAT-exempt notice when VAT is off", isOn: $draftConfig.showVatExemptionNotice)
                }
                .padding(6)
            }

            if draftConfig.footerMode == .estimateSignature {
                GroupBox("Estimate Signature Block") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Signature Width")
                            Slider(value: $draftConfig.signatureWidthMm, in: 25...75, step: 1)
                            Text("\(Int(draftConfig.signatureWidthMm)) mm").monospacedDigit().frame(width: 46)
                        }
                        HStack {
                            Text("Asset: \(draftConfig.signatureAssetRelPath ?? "None")")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Choose Signature (PDF/PNG)...") { uploadAsset(isLogo: false) }
                        }
                        Text("Approval Notice (FR) — use {number} for estimate number:")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextEditor(text: $draftConfig.signatureApprovalTextFR)
                            .font(.body)
                            .frame(height: 64)
                            .border(Color.secondary.opacity(0.25))
                    }
                    .padding(6)
                }
            }
        }
    }

    private var cgvAnnexInspector: some View {
        VStack(alignment: .leading, spacing: 14) {
            GroupBox("Annex Settings") {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Append CGV Annex Page(s)", isOn: $draftConfig.showCGVAnnex)
                    if draftConfig.showCGVAnnex {
                        TextField("Annex Title", text: $draftConfig.cgvTitle)
                            .textFieldStyle(.roundedBorder)
                        Picker("Columns", selection: $draftConfig.cgvColumns) {
                            Text("1 Column").tag(1)
                            Text("2 Columns").tag(2)
                        }
                        .pickerStyle(.segmented)
                        HStack {
                            Text("CGV Font Size")
                            Slider(value: $draftConfig.cgvFontSizePt, in: 6.0...9.0, step: 0.1)
                            Text(String(format: "%.1f pt", draftConfig.cgvFontSizePt)).monospacedDigit().frame(width: 48)
                        }
                    }
                }
                .padding(6)
            }

            if draftConfig.showCGVAnnex {
                GroupBox {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Articles (\(draftConfig.cgvArticles.count))")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Button("+ Add Article") {
                                draftConfig.cgvArticles.append(CGVArticle(heading: "ART. \(draftConfig.cgvArticles.count + 1). NOUVEAU", body: ""))
                            }
                        }
                        ForEach($draftConfig.cgvArticles) { $article in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    TextField("Heading", text: $article.heading)
                                        .font(.caption.weight(.bold))
                                        .textFieldStyle(.roundedBorder)
                                    Button(role: .destructive) {
                                        draftConfig.cgvArticles.removeAll { $0.id == article.id }
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                    .buttonStyle(.borderless)
                                }
                                TextEditor(text: $article.body)
                                    .font(.caption)
                                    .frame(height: 62)
                                    .border(Color.secondary.opacity(0.2))
                            }
                            .padding(.bottom, 6)
                        }
                    }
                    .padding(4)
                }
            }
        }
    }

    // MARK: - Actions

    private func loadSelectedLayout() {
        guard case .document(let id) = selection, let layout = appState.layouts.first(where: { $0.id == id }) else {
            draftLayout = nil
            previewPDFData = nil
            return
        }
        draftLayout = layout
        draftConfig = layout.config
        refreshLivePreview()
    }

    private func refreshLivePreview() {
        guard let layout = draftLayout else { return }
        let sampleClient = Client(
            organization: "Atelier Helvetia Sàrl",
            address: "Rue du Lac 14",
            zip: "1000",
            city: "Lausanne",
            countryCode: "CH"
        )
        let sampleProject = Project(clientId: sampleClient.id, name: "atelier-helvetia.ch")
        let sampleDoc = Document(
            kind: layout.documentKind,
            number: layout.documentKind == .estimate ? "00081" : "00348",
            title: layout.documentKind == .estimate ? "Refonte du site web" : "Maintenance & Hébergement 2026",
            issueDate: Date(),
            paymentDays: 30,
            currencyCode: "CHF",
            language: previewLanguage
        )
        let sampleItems: [DocumentItem] = layout.config.showQuantityColumn ? [
            DocumentItem(documentId: sampleDoc.id, sortOrder: 0, kind: .cost, title: "Développement web", notes: "• 29.05.26 - Corrections & optimisations\n• 16.08.26 - Intégration logos et design", quantity: 5, unit: "h", durationSeconds: 18000, unitPrice: 120),
            DocumentItem(documentId: sampleDoc.id, sortOrder: 1, kind: .cost, title: "Workshop de conception", notes: "• 3h de séance matin", quantity: 1, unit: "", unitPrice: 385),
            DocumentItem(documentId: sampleDoc.id, sortOrder: 2, kind: .subtotal, title: "Sous-total")
        ] : [
            DocumentItem(documentId: sampleDoc.id, sortOrder: 0, kind: .cost, title: "Phase 1 : Architecture & Backend", notes: "Installation, configuration et migration des données.\nMise en place de l’API multilingue (FR, DE, IT).", quantity: 20, unit: "h", unitPrice: 120),
            DocumentItem(documentId: sampleDoc.id, sortOrder: 1, kind: .cost, title: "Phase 2 : Intégration UI/UX", notes: "Page <b>Accueil</b> : Intégration design et animations.\nPage <b>Agenda</b> : Filtres dynamiques.", quantity: 30, unit: "h", unitPrice: 120),
            DocumentItem(documentId: sampleDoc.id, sortOrder: 2, kind: .subtotal, title: "Sous-total"),
            DocumentItem(documentId: sampleDoc.id, sortOrder: 3, kind: .dynamicCost, title: "Rabais de soutien culturel (-20%)", percentage: 20, percentageMode: .subtract)
        ]

        let logoData = appState.package?.readAsset(relativePath: draftConfig.logoAssetRelPath ?? appState.profile.logoAssetRelPath)
        let sigData = appState.package?.readAsset(relativePath: draftConfig.signatureAssetRelPath ?? appState.profile.signatureAssetRelPath)

        let ctx = DocumentRenderContext(
            document: sampleDoc,
            items: sampleItems,
            profile: appState.profile,
            client: sampleClient,
            project: sampleProject,
            paymentMethod: appState.paymentMethods.first(where: { $0.isDefault }) ?? appState.paymentMethods.first,
            layout: draftConfig,
            logoData: logoData,
            signatureData: sigData
        )
        previewPDFData = DocumentPDFRenderer.renderPDFData(context: ctx)
    }

    private func saveCurrentLayout() {
        guard var layout = draftLayout, let store = appState.store else { return }
        layout.config = draftConfig
        do {
            try store.saveLayout(layout)
            appState.reloadAll()
            appState.showToast("Saved layout '\(layout.name)'")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func createLayout(kind: DocumentKind) {
        guard let store = appState.store else { return }
        let cfg = LayoutConfig(
            showQuantityColumn: false,
            showUnitPriceColumn: false,
            footerMode: kind == .estimate ? .estimateSignature : .swissQRAndBank,
            showCGVAnnex: true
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
        let newVL = VoucherLayout(name: "New Voucher Layout", config: VoucherLayoutConfig())
        do {
            try store.saveVoucherLayout(newVL)
            appState.reloadAll()
            selection = .voucher(newVL.id)
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func duplicateSelected() {
        guard let layout = draftLayout, let store = appState.store else { return }
        do {
            let copy = try store.duplicateLayout(layout, newName: "\(layout.name) Copy")
            appState.reloadAll()
            selection = .document(copy.id)
            appState.showToast("Duplicated layout")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func setAsDefault(_ layout: LayoutTemplate) {
        guard let store = appState.store else { return }
        var copy = layout
        copy.isDefault = true
        do {
            try store.saveLayout(copy)
            appState.reloadAll()
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func deleteLayout(_ layout: LayoutTemplate) {
        guard let store = appState.store else { return }
        do {
            try store.deleteLayout(id: layout.id)
            appState.reloadAll()
            if selection == .document(layout.id) {
                selection = appState.layouts.first.map { .document($0.id) }
            }
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func uploadAsset(isLogo: Bool) {
        guard let pkg = appState.package else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf, .png, .jpeg]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) {
            let ext = url.pathExtension.lowercased()
            let rel = isLogo ? "assets/logo.\(ext)" : "assets/signature.\(ext)"
            if let savedRel = try? pkg.writeAsset(data: data, relativePath: rel) {
                if isLogo {
                    draftConfig.logoAssetRelPath = savedRel
                } else {
                    draftConfig.signatureAssetRelPath = savedRel
                }
                refreshLivePreview()
            }
        }
    }
}

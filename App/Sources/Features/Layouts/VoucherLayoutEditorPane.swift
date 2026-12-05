import SwiftUI
import AppKit
import UniformTypeIdentifiers
import ChiffresCore
import ChiffresPDF

/// Structured visual designer & live PDF preview for Voucher ("Bon cadeau") layouts.
struct VoucherLayoutEditorPane: View {
    @Environment(AppState.self) private var appState

    let layout: VoucherLayout
    var onDuplicated: (VoucherLayout) -> Void

    @State private var draftLayout: VoucherLayout
    @State private var draftConfig: VoucherLayoutConfig
    @State private var selectedTab: VoucherInspectorTab = .format
    @State private var previewLanguage: DocumentLanguage = .fr
    @State private var previewSampleType: VoucherType = .service
    @State private var previewPDFData: Data?

    enum VoucherInspectorTab: String, CaseIterable, Identifiable {
        case format = "Format"
        case branding = "Branding"
        case fields = "Fields"
        case footer = "Footer"

        var id: String { rawValue }
    }

    init(layout: VoucherLayout, onDuplicated: @escaping (VoucherLayout) -> Void) {
        self.layout = layout
        self.onDuplicated = onDuplicated
        _draftLayout = State(initialValue: layout)
        _draftConfig = State(initialValue: layout.config)
    }

    var body: some View {
        ResizableSplitView(
            initialLeadingWidth: 410,
            minLeadingWidth: 360,
            maxLeadingWidth: 520,
            minTrailingWidth: 360
        ) {
            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(draftLayout.name)
                            .font(.title3.weight(.semibold))
                            .lineLimit(1)
                        Text("Voucher • \(draftConfig.pageFormat.shortName)" + (draftLayout.isDefault ? " • Default" : ""))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Duplicate") { duplicateLayout() }
                    Button("Save Layout") { saveLayout() }
                        .buttonStyle(.borderedProminent)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)

                Picker("Section", selection: $selectedTab) {
                    ForEach(VoucherInspectorTab.allCases) { tab in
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
                        switch selectedTab {
                        case .format: formatAndStyleInspector
                        case .branding: brandingInspector
                        case .fields: fieldsInspector
                        case .footer: footerInspector
                        }
                    }
                    .padding(16)
                }
            }
        } trailing: {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Label("Live Voucher Preview", systemImage: "giftcard")
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                    Spacer()
                    Picker("Sample Type", selection: $previewSampleType) {
                        Text("Service").tag(VoucherType.service)
                        Text("Amount").tag(VoucherType.amount)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize()

                    Picker("Preview Language", selection: $previewLanguage) {
                        ForEach(DocumentLanguage.allCases) { lang in
                            Text(lang.rawValue.uppercased()).tag(lang)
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
        .onAppear { refreshPreview() }
        .onChange(of: draftConfig) { _, _ in refreshPreview() }
        .onChange(of: previewLanguage) { _, _ in refreshPreview() }
        .onChange(of: previewSampleType) { _, _ in refreshPreview() }
    }

    // MARK: - Inspector Tabs

    private var formatAndStyleInspector: some View {
        VStack(alignment: .leading, spacing: 14) {
            GroupBox("General") {
                VStack(alignment: .leading, spacing: 10) {
                    TextField("Layout Name", text: $draftLayout.name)
                        .textFieldStyle(.roundedBorder)
                    Picker("Page Format", selection: $draftConfig.pageFormat) {
                        ForEach(VoucherPageFormat.allCases) { fmt in
                            Text(fmt.displayName).tag(fmt)
                        }
                    }
                    Picker("Border Style", selection: $draftConfig.borderStyle) {
                        ForEach(VoucherBorderStyle.allCases) { st in
                            Text(st.displayName).tag(st)
                        }
                    }
                    HStack {
                        Text("Margin")
                        Slider(value: $draftConfig.marginMm, in: 0...30, step: 1)
                        Text("\(Int(draftConfig.marginMm)) mm").monospacedDigit().frame(width: 46)
                    }
                    Toggle("Set as default voucher layout", isOn: $draftLayout.isDefault)
                }
                .padding(6)
            }

            GroupBox("Typography & Colors") {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("Font Family", selection: $draftConfig.fontFamily) {
                        Text("Georgia").tag("Georgia")
                        Text("Helvetica Neue").tag("Helvetica Neue")
                        Text("Avenir Next").tag("Avenir Next")
                        Text("Palatino").tag("Palatino")
                        Text("Baskerville").tag("Baskerville")
                        Text("Futura").tag("Futura")
                    }
                    HStack {
                        Text("Title Size")
                        Slider(value: $draftConfig.titleFontSizePt, in: 18...44, step: 1)
                        Text("\(Int(draftConfig.titleFontSizePt)) pt").monospacedDigit().frame(width: 44)
                    }
                    HStack {
                        Text("Body Size")
                        Slider(value: $draftConfig.bodyFontSizePt, in: 8...15, step: 0.5)
                        Text(String(format: "%.1f pt", draftConfig.bodyFontSizePt)).monospacedDigit().frame(width: 48)
                    }

                    Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                        GridRow {
                            LabeledContent("Background") {
                                TextField("#FAF8F5", text: $draftConfig.backgroundColorHex).textFieldStyle(.roundedBorder)
                            }
                            LabeledContent("Accent") {
                                TextField("#5E7164", text: $draftConfig.accentColorHex).textFieldStyle(.roundedBorder)
                            }
                        }
                        GridRow {
                            LabeledContent("Text") {
                                TextField("#1D221F", text: $draftConfig.textColorHex).textFieldStyle(.roundedBorder)
                            }
                            LabeledContent("Muted") {
                                TextField("#626B65", text: $draftConfig.mutedColorHex).textFieldStyle(.roundedBorder)
                            }
                        }
                    }

                    HStack(spacing: 8) {
                        Text("Presets:").font(.caption).foregroundStyle(.secondary)
                        palettePreset("Deep Navy", bg: "#0A1926", accent: "#2A4A5E", text: "#FFFFFF", muted: "#8FA3B3", isDark: true)
                        palettePreset("Midnight", bg: "#1B2028", accent: "#D4B483", text: "#F5F2EB", muted: "#A8B0BC", isDark: true)
                        palettePreset("Sage Linen", bg: "#FAF8F5", accent: "#5E7164", text: "#1D221F", muted: "#626B65", isDark: false)
                        palettePreset("Swiss Minimal", bg: "#FFFFFF", accent: "#111111", text: "#111111", muted: "#666666", isDark: false)
                    }
                }
                .padding(6)
            }
        }
    }

    private func palettePreset(_ name: String, bg: String, accent: String, text: String, muted: String, isDark: Bool) -> some View {
        Button(name) {
            draftConfig.backgroundColorHex = bg
            draftConfig.accentColorHex = accent
            draftConfig.textColorHex = text
            draftConfig.mutedColorHex = muted
            draftConfig.renderLogoInLightColor = isDark
        }
        .controlSize(.mini)
    }

    private var brandingInspector: some View {
        VStack(alignment: .leading, spacing: 14) {
            GroupBox("Studio Title & Eyebrow") {
                VStack(alignment: .leading, spacing: 10) {
                    TextField("Brand / Studio Title (empty = Business Profile name)", text: $draftConfig.brandTitle)
                        .textFieldStyle(.roundedBorder)
                    TextField("Subtitle (e.g. Massages & Bien-être)", text: $draftConfig.brandSubtitle)
                        .textFieldStyle(.roundedBorder)
                    Divider()
                    LabeledContent("Eyebrow (FR)") { TextField("BON CADEAU", text: $draftConfig.eyebrowFR).textFieldStyle(.roundedBorder) }
                    LabeledContent("Eyebrow (EN)") { TextField("GIFT VOUCHER", text: $draftConfig.eyebrowEN).textFieldStyle(.roundedBorder) }
                    LabeledContent("Eyebrow (DE)") { TextField("GESCHENKGUTSCHEIN", text: $draftConfig.eyebrowDE).textFieldStyle(.roundedBorder) }
                }
                .padding(6)
            }

            GroupBox("Logo & Background Image") {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Show Logo", isOn: $draftConfig.showLogo)
                    Toggle("Render logo in light/white (for dark cards)", isOn: $draftConfig.renderLogoInLightColor)
                        .disabled(!draftConfig.showLogo)
                    HStack {
                        Text("Logo Size")
                        Slider(value: $draftConfig.logoSizeMm, in: 8...40, step: 1)
                        Text("\(Int(draftConfig.logoSizeMm)) mm").monospacedDigit().frame(width: 46)
                    }
                    HStack {
                        Button("Upload Voucher Logo...") { uploadAsset(kind: .logo) }
                        if draftConfig.logoAssetRelPath != nil {
                            Button("Use Profile Logo") { draftConfig.logoAssetRelPath = nil }
                                .controlSize(.small)
                        }
                    }

                    Divider()

                    HStack {
                        Button("Upload Background Image...") { uploadAsset(kind: .background) }
                        if draftConfig.backgroundImageRelPath != nil {
                            Button("Clear Background", role: .destructive) { draftConfig.backgroundImageRelPath = nil }
                                .controlSize(.small)
                        }
                    }
                    if draftConfig.backgroundImageRelPath != nil {
                        HStack {
                            Text("Background Opacity")
                            Slider(value: $draftConfig.backgroundImageOpacity, in: 0.04...0.60, step: 0.02)
                            Text("\(Int(draftConfig.backgroundImageOpacity * 100))%").monospacedDigit().frame(width: 42)
                        }
                    }
                }
                .padding(6)
            }
        }
    }

    private var fieldsInspector: some View {
        GroupBox("Visible Voucher Fields") {
            VStack(alignment: .leading, spacing: 10) {
                Toggle("Show Recipient line (Pour : ...)", isOn: $draftConfig.showRecipient)
                Toggle("Show Buyer line (Offert par : ...)", isOn: $draftConfig.showBuyer)
                Toggle("Show CHF amount on Service vouchers", isOn: $draftConfig.showValueAmount)
                Toggle("Show Voucher Code in footer", isOn: $draftConfig.showVoucherCode)
                Toggle("Show Validity Date in footer", isOn: $draftConfig.showValidityDate)
                Text("Turn off \"Show CHF amount on Service vouchers\" when gifting a named service (like \"Massage sur-mesure\") without revealing its price on the printed card.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(6)
        }
    }

    private var footerInspector: some View {
        GroupBox("Booking Instructions & Contact Line") {
            VStack(alignment: .leading, spacing: 10) {
                Text("Instructions (FR)").font(.caption).foregroundStyle(.secondary)
                TextEditor(text: $draftConfig.footerNoteFR)
                    .frame(height: 58)
                    .border(Color.secondary.opacity(0.2))

                Text("Instructions (EN)").font(.caption).foregroundStyle(.secondary)
                TextEditor(text: $draftConfig.footerNoteEN)
                    .frame(height: 52)
                    .border(Color.secondary.opacity(0.2))

                Text("Instructions (DE)").font(.caption).foregroundStyle(.secondary)
                TextEditor(text: $draftConfig.footerNoteDE)
                    .frame(height: 52)
                    .border(Color.secondary.opacity(0.2))

                Divider()
                Text("Custom Contact Line (leave empty to use Business Profile address/email/phone)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("Rue ... • +41 ... • hello@example.ch", text: $draftConfig.footerContactOverride)
                    .textFieldStyle(.roundedBorder)
            }
            .padding(6)
        }
    }

    // MARK: - Helpers

    private enum AssetKind { case logo, background }

    private func uploadAsset(kind: AssetKind) {
        guard let pkg = appState.package else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf, .png, .jpeg]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) {
            let ext = url.pathExtension.lowercased()
            let rel = kind == .logo
                ? "assets/voucher-logo-\(draftLayout.id.prefix(8)).\(ext)"
                : "assets/voucher-bg-\(draftLayout.id.prefix(8)).\(ext)"
            if let savedRel = try? pkg.writeAsset(data: data, relativePath: rel) {
                if kind == .logo { draftConfig.logoAssetRelPath = savedRel }
                else { draftConfig.backgroundImageRelPath = savedRel }
                refreshPreview()
            }
        }
    }

    private func refreshPreview() {
        let now = Date()
        let valid = Calendar.current.date(byAdding: .year, value: 1, to: now)
        let sample = Voucher(
            code: "BC-2026-0001",
            source: .stripe,
            status: .issued,
            voucherType: previewSampleType,
            deliveryType: .printAtHome,
            buyerName: "Marie Dupont",
            buyerEmail: "marie@example.ch",
            recipientName: "Paul",
            serviceId: "massage-sur-mesure-60",
            serviceName: "Massage sur-mesure (60 min)",
            serviceOriginalPriceCHF: 120,
            serviceVoucherPriceCHF: 96,
            voucherValueCHF: previewSampleType == .service ? 96 : 200,
            shippingFeeCHF: 0,
            amountPaidCHF: previewSampleType == .service ? 96 : 200,
            purchaseDate: now,
            validUntil: valid,
            language: previewLanguage
        )
        previewPDFData = appState.renderVoucherPDF(for: sample, customLayout: draftConfig)
    }

    private func saveLayout() {
        guard let store = appState.store else { return }
        var toSave = draftLayout
        toSave.config = draftConfig
        do {
            try store.saveVoucherLayout(toSave)
            draftLayout = toSave
            appState.reloadAll()
            appState.showToast("Saved voucher layout '\(toSave.name)'")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func duplicateLayout() {
        guard let store = appState.store else { return }
        var source = draftLayout
        source.config = draftConfig
        do {
            let copy = try store.duplicateVoucherLayout(source, newName: "\(source.name) Copy")
            appState.reloadAll()
            onDuplicated(copy)
            appState.showToast("Duplicated voucher layout")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }
}

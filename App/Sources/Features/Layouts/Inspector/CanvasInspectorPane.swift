import SwiftUI
import AppKit
import ChiffresCore

/// Context-sensitive right inspector:
/// - No selection → Page & Theme Inspector (format, margins, presets, global typography/palette, voucher surface, CGV annex)
/// - 1 block selected → Block Inspector (Essential controls + collapsible Advanced sections)
/// - 2+ blocks selected → Multi-Selection Alignment & Batch Inspector
struct CanvasInspectorPane: View {
    @Bindable var state: CanvasEditorState
    let mode: StudioTargetMode

    @Binding var layoutName: String
    @Binding var isDefaultLayout: Bool
    @Binding var docConfig: LayoutConfig // For CGV annex on documents

    let onUploadAsset: (_ purpose: InspectorAssetPurpose) -> Void

    @State private var showAdvancedTypo = false
    @State private var showBoxStyle = false
    @State private var showFlowRules = false
    @State private var showCGVSection = false
    @State private var richTextEditLang: DocumentLanguage = .fr

    enum InspectorAssetPurpose {
        case blockLogo(String)
        case blockImage(String)
        case paymentSignature(String)
        case pageBackground
    }

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if state.selectedBlockIds.count >= 2 {
                        multiSelectionInspector
                    } else if let selected = state.primarySelectedBlock {
                        singleBlockInspector(binding: state.safeBlockBinding(id: selected.id, fallback: selected))
                            .id(selected.id)
                    } else {
                        pageAndThemeInspector
                    }
                }
                .padding(14)
                .frame(width: geo.size.width, alignment: .leading)
            }
        }
        .background(ChiffresTheme.surface)
    }

    // MARK: - 1. Page & Theme Inspector (No Selection)

    private var pageAndThemeInspector: some View {
        VStack(alignment: .leading, spacing: 14) {
            inspectorHeader(title: "Page & Theme", subtitle: mode.isVoucher ? "Voucher layout settings" : "Document layout settings")

            GroupBox("General") {
                VStack(alignment: .leading, spacing: 10) {
                    TextField("Layout Name", text: $layoutName)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: layoutName) { _, _ in state.markDirty() }

                    Toggle("Set as default layout", isOn: $isDefaultLayout)
                        .onChange(of: isDefaultLayout) { _, _ in state.markDirty() }
                }
            }
            .groupBoxStyle(.chiffres)

            // Curated Starter Presets
            GroupBox("Starter Presets") {
                VStack(alignment: .leading, spacing: 0) {
                    let presets = mode.isVoucher
                        ? LayoutCanvasPresets.voucherPresets()
                        : LayoutCanvasPresets.documentPresets(for: mode.documentKind ?? .invoice)
                    ForEach(Array(presets.enumerated()), id: \.element.id) { idx, preset in
                        Button {
                            state.recordUndoSnapshot()
                            state.canvas = preset.canvas
                            state.clearSelection()
                            state.needsAutoFit = true
                        } label: {
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(preset.name)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(ChiffresTheme.inkPrimary)
                                    Text(preset.subtitle)
                                        .font(.caption2)
                                        .foregroundStyle(ChiffresTheme.inkTertiary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 4)
                                Text("Apply")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(ChiffresTheme.inkSecondary)
                            }
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if idx < presets.count - 1 {
                            Divider()
                        }
                    }
                }
            }
            .groupBoxStyle(.chiffres)

            // Page Format & Margins
            GroupBox("Page Format & Margins (mm)") {
                VStack(alignment: .leading, spacing: 10) {
                    let currentPreset = CanvasPagePreset.matching(widthMm: state.canvas.pageWidthMm, heightMm: state.canvas.pageHeightMm)
                    HStack(spacing: 8) {
                        Text("Format")
                            .font(.caption)
                            .foregroundStyle(ChiffresTheme.inkSecondary)
                            .frame(width: 44, alignment: .leading)

                        Picker("Format", selection: Binding(
                            get: { currentPreset },
                            set: { newPreset in
                                if let sz = newPreset.sizeMm {
                                    state.recordUndoSnapshot()
                                    state.canvas.pageWidthMm = sz.width
                                    state.canvas.pageHeightMm = sz.height
                                    state.needsAutoFit = true
                                }
                            }
                        )) {
                            ForEach(CanvasPagePreset.allCases) { p in
                                Text(p.displayName).tag(p)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: .infinity)
                    }

                    HStack(spacing: 8) {
                        MillimeterField(label: "W", value: $state.canvas.pageWidthMm, range: 60...420, step: 1) { state.recordUndoSnapshot() }
                        MillimeterField(label: "H", value: $state.canvas.pageHeightMm, range: 60...594, step: 1) { state.recordUndoSnapshot() }
                    }

                    Divider()

                    HStack(spacing: 8) {
                        MillimeterField(label: "T", value: $state.canvas.marginTopMm, range: 0...60, step: 1) { state.recordUndoSnapshot() }
                        MillimeterField(label: "B", value: $state.canvas.marginBottomMm, range: 0...60, step: 1) { state.recordUndoSnapshot() }
                    }
                    HStack(spacing: 8) {
                        MillimeterField(label: "L", value: $state.canvas.marginLeftMm, range: 0...60, step: 1) { state.recordUndoSnapshot() }
                        MillimeterField(label: "R", value: $state.canvas.marginRightMm, range: 0...60, step: 1) { state.recordUndoSnapshot() }
                    }
                }
            }
            .groupBoxStyle(.chiffres)

            // Global Typography & Palette
            GroupBox("Global Typography & Colors") {
                VStack(alignment: .leading, spacing: 10) {
                    SystemFontPicker(label: "Font", selection: $state.canvas.defaultFontFamily)
                        .onChange(of: state.canvas.defaultFontFamily) { _, _ in state.markDirty() }

                    HStack {
                        Text("Body Size").font(.caption).foregroundStyle(ChiffresTheme.inkSecondary)
                        Slider(value: $state.canvas.defaultFontSizePt, in: 7...16, step: 0.5)
                        Text(String(format: "%.1f pt", state.canvas.defaultFontSizePt))
                            .font(.caption.monospacedDigit())
                            .frame(width: 44, alignment: .trailing)
                    }

                    Divider()

                    SwatchColorPicker(label: "Text", hex: $state.canvas.defaultTextColorHex, swatches: $state.canvas.paletteSwatches) { state.recordUndoSnapshot() }
                    SwatchColorPicker(label: "Muted", hex: $state.canvas.defaultMutedColorHex, swatches: $state.canvas.paletteSwatches) { state.recordUndoSnapshot() }
                    SwatchColorPicker(label: "Accent", hex: $state.canvas.defaultAccentColorHex, swatches: $state.canvas.paletteSwatches) { state.recordUndoSnapshot() }
                    SwatchColorPicker(label: "Rules", hex: $state.canvas.defaultRuleColorHex, swatches: $state.canvas.paletteSwatches) { state.recordUndoSnapshot() }
                    SwatchColorPicker(label: "Page Bg", hex: $state.canvas.pageBackgroundColorHex, swatches: $state.canvas.paletteSwatches) { state.recordUndoSnapshot() }
                }
            }
            .groupBoxStyle(.chiffres)

            // Voucher / Card Surface
            if mode.isVoucher {
                GroupBox("Card Surface & Background") {
                    VStack(alignment: .leading, spacing: 10) {
                        SwatchColorPicker(
                            label: "Card Bg",
                            hex: Binding(
                                get: { state.canvas.cardBackgroundColorHex ?? "#0A1926" },
                                set: { state.canvas.cardBackgroundColorHex = $0 }
                            ),
                            swatches: $state.canvas.paletteSwatches
                        ) { state.recordUndoSnapshot() }

                        Picker("Border", selection: Binding(
                            get: { state.canvas.decorativeBorderStyle ?? .none },
                            set: { state.recordUndoSnapshot(); state.canvas.decorativeBorderStyle = $0 }
                        )) {
                            ForEach(VoucherBorderStyle.allCases) { st in
                                Text(st.displayName).tag(st)
                            }
                        }

                        HStack(spacing: 8) {
                            MillimeterField(
                                label: "In",
                                value: Binding(get: { state.canvas.cardInsetMm ?? 8 }, set: { state.canvas.cardInsetMm = $0 }),
                                range: 0...30, step: 1
                            ) { state.recordUndoSnapshot() }
                            MillimeterField(
                                label: "R",
                                value: Binding(get: { state.canvas.cardCornerRadiusMm ?? 8 }, set: { state.canvas.cardCornerRadiusMm = $0 }),
                                range: 0...25, step: 1
                            ) { state.recordUndoSnapshot() }
                        }

                        Toggle("Subtle ambient circles", isOn: $state.canvas.showAmbientCircles)

                        Divider()

                        HStack {
                            Button("Background Image...") { onUploadAsset(.pageBackground) }
                                .buttonStyle(.chiffresSecondaryCompact)
                            if state.canvas.backgroundImageRelPath != nil {
                                Button("Clear", role: .destructive) {
                                    state.recordUndoSnapshot()
                                    state.canvas.backgroundImageRelPath = nil
                                }
                                .buttonStyle(.chiffresGhost)
                            }
                        }
                        if state.canvas.backgroundImageRelPath != nil {
                            HStack {
                                Text("Opacity").font(.caption).foregroundStyle(ChiffresTheme.inkSecondary)
                                Slider(value: $state.canvas.backgroundImageOpacity, in: 0.04...0.7, step: 0.02)
                                Text("\(Int(state.canvas.backgroundImageOpacity * 100))%").font(.caption.monospacedDigit()).frame(width: 36)
                            }
                        }
                    }
                }
                .groupBoxStyle(.chiffres)
            }

            // CGV Annex (Documents only)
            if !mode.isVoucher {
                DisclosureGroup("CGV Annex (\(docConfig.showCGVAnnex ? "On" : "Off"))", isExpanded: $showCGVSection) {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle("Append CGV Annex Page(s)", isOn: $docConfig.showCGVAnnex)
                            .onChange(of: docConfig.showCGVAnnex) { _, _ in state.markDirty() }
                        if docConfig.showCGVAnnex {
                            TextField("Annex Title", text: $docConfig.cgvTitle).textFieldStyle(.roundedBorder)
                            Picker("Columns", selection: $docConfig.cgvColumns) {
                                Text("1 Col").tag(1)
                                Text("2 Cols").tag(2)
                            }
                            .pickerStyle(.segmented)
                            HStack {
                                Text("Size").font(.caption)
                                Slider(value: $docConfig.cgvFontSizePt, in: 6.0...9.0, step: 0.1)
                                Text(String(format: "%.1f pt", docConfig.cgvFontSizePt)).font(.caption.monospacedDigit()).frame(width: 42)
                            }
                            HStack {
                                Text("Articles (\(docConfig.cgvArticles.count))").font(.caption.weight(.semibold))
                                Spacer()
                                Button("+ Add") {
                                    docConfig.cgvArticles.append(CGVArticle(heading: "ART. \(docConfig.cgvArticles.count + 1). NOUVEAU", body: ""))
                                    state.markDirty()
                                }
                                .buttonStyle(.chiffresSecondaryCompact)
                            }
                            ForEach($docConfig.cgvArticles) { $article in
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        TextField("Heading", text: $article.heading)
                                            .font(.caption.weight(.bold))
                                            .textFieldStyle(.roundedBorder)
                                        Button(role: .destructive) {
                                            docConfig.cgvArticles.removeAll { $0.id == article.id }
                                            state.markDirty()
                                        } label: { Image(systemName: "trash").font(.caption) }
                                        .buttonStyle(.chiffresGhost)
                                    }
                                    TextEditor(text: $article.body)
                                        .font(.caption)
                                        .frame(height: 54)
                                        .border(ChiffresTheme.hairline)
                                }
                            }
                        }
                    }
                    .padding(.top, 8)
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .chiffresCard(cornerRadius: 12)
            }
        }
    }

    // MARK: - 2. Single Block Inspector (Safe ID-Keyed Binding — Zero Index-Out-of-Range)

    private func singleBlockInspector(binding: Binding<CanvasBlock>) -> some View {
        let block = binding.wrappedValue
        return VStack(alignment: .leading, spacing: 12) {
            // Pure Property Header (Lock / Duplicate / Delete live in the Canvas Top Bar)
            HStack(spacing: 8) {
                Image(systemName: block.kind.systemImage)
                    .font(.subheadline)
                    .foregroundStyle(ChiffresTheme.inkSecondary)
                TextField("Block Name", text: binding.name)
                    .textFieldStyle(.plain)
                    .font(.headline)
                if block.isLocked {
                    Image(systemName: "lock.fill")
                        .font(.caption2)
                        .foregroundStyle(ChiffresTheme.inkTertiary)
                }
            }

            // Position & Size (mm)
            GroupBox("Position & Size (mm)") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        MillimeterField(label: "X", value: binding.xMm, range: 0...state.canvas.pageWidthMm) { state.recordUndoSnapshot() }
                        MillimeterField(label: "Y", value: binding.yMm, range: 0...state.canvas.pageHeightMm) { state.recordUndoSnapshot() }
                    }
                    HStack(spacing: 8) {
                        MillimeterField(label: "W", value: binding.widthMm, range: 4...state.canvas.pageWidthMm) { state.recordUndoSnapshot() }
                        MillimeterField(label: "H", value: binding.heightMm, range: 2...state.canvas.pageHeightMm) { state.recordUndoSnapshot() }
                    }

                    Divider()

                    HStack(spacing: 2) {
                        Text("Align").font(.caption2).foregroundStyle(ChiffresTheme.inkTertiary)
                        Spacer()
                        quickAlignBtn("align.horizontal.left") { state.alignSelection(.left) }
                        quickAlignBtn("align.horizontal.center") { state.alignSelection(.centerH) }
                        quickAlignBtn("align.horizontal.right") { state.alignSelection(.right) }
                        Divider().frame(height: 12)
                        quickAlignBtn("align.vertical.top") { state.alignSelection(.top) }
                        quickAlignBtn("align.vertical.center") { state.alignSelection(.centerV) }
                        quickAlignBtn("align.vertical.bottom") { state.alignSelection(.bottom) }
                    }
                }
            }
            .groupBoxStyle(.chiffres)

            // Block-Specific Content & Settings
            blockSpecificSection(binding: binding)

            // Essential Typography (when supported)
            if block.kind.supportsTypography {
                GroupBox("Typography") {
                    VStack(alignment: .leading, spacing: 9) {
                        SystemFontPicker(
                            label: "Font",
                            selection: Binding(
                                get: { binding.wrappedValue.typography.fontFamily ?? "" },
                                set: { state.recordUndoSnapshot(); binding.wrappedValue.typography.fontFamily = $0.isEmpty ? nil : $0 }
                            ),
                            allowInherit: true
                        )

                        HStack(spacing: 8) {
                            Picker("Weight", selection: Binding(
                                get: { binding.wrappedValue.typography.fontWeight ?? .regular },
                                set: { state.recordUndoSnapshot(); binding.wrappedValue.typography.fontWeight = $0 }
                            )) {
                                ForEach(CanvasTextWeight.allCases) { w in Text(w.displayName).tag(w) }
                            }
                            .labelsHidden()

                            Stepper(
                                value: Binding(
                                    get: { binding.wrappedValue.typography.fontSizePt ?? state.canvas.defaultFontSizePt },
                                    set: { state.recordUndoSnapshot(); binding.wrappedValue.typography.fontSizePt = $0 }
                                ),
                                in: 6...64, step: 0.5
                            ) {
                                Text(String(format: "%.1f pt", binding.wrappedValue.typography.fontSizePt ?? state.canvas.defaultFontSizePt))
                                    .font(.caption.monospacedDigit())
                            }
                        }

                        Picker("Align", selection: binding.typography.alignment) {
                            Image(systemName: "text.alignleft").tag(CanvasTextAlignment.leading)
                            Image(systemName: "text.aligncenter").tag(CanvasTextAlignment.center)
                            Image(systemName: "text.alignright").tag(CanvasTextAlignment.trailing)
                        }
                        .pickerStyle(.segmented)

                        SwatchColorPicker(
                            label: "Color",
                            hex: Binding(
                                get: { binding.wrappedValue.typography.textColorHex ?? state.canvas.defaultTextColorHex },
                                set: { binding.wrappedValue.typography.textColorHex = $0 }
                            ),
                            swatches: $state.canvas.paletteSwatches
                        ) { state.recordUndoSnapshot() }

                        DisclosureGroup("Fine Typography", isExpanded: $showAdvancedTypo) {
                            VStack(alignment: .leading, spacing: 8) {
                                Toggle("Italic", isOn: binding.typography.isItalic)
                                HStack(spacing: 8) {
                                    Text("Casing")
                                        .font(.caption)
                                        .foregroundStyle(ChiffresTheme.inkSecondary)
                                        .frame(width: 44, alignment: .leading)
                                    Picker("Casing", selection: binding.typography.textTransform) {
                                        Text("Aa").tag(CanvasTextTransform.none)
                                        Text("AA").tag(CanvasTextTransform.uppercase)
                                        Text("aa").tag(CanvasTextTransform.lowercase)
                                    }
                                    .labelsHidden()
                                    .pickerStyle(.segmented)
                                }
                                HStack {
                                    Text("Line Height").font(.caption)
                                    Slider(value: binding.typography.lineHeightMultiple, in: 0.4...2.2, step: 0.05)
                                    Text(String(format: "%.2f", block.typography.lineHeightMultiple)).font(.caption.monospacedDigit()).frame(width: 34)
                                }
                                HStack {
                                    Text("Tracking").font(.caption)
                                    Slider(value: binding.typography.letterSpacingPt, in: -1...5, step: 0.2)
                                    Text(String(format: "%.1f pt", block.typography.letterSpacingPt)).font(.caption.monospacedDigit()).frame(width: 40)
                                }
                            }
                            .padding(.top, 6)
                        }
                        .font(.caption.weight(.semibold))
                    }
                }
                .groupBoxStyle(.chiffres)
            }

            // Collapsible Box, Fill & Border
            DisclosureGroup("Box, Fill & Borders", isExpanded: $showBoxStyle) {
                VStack(alignment: .leading, spacing: 9) {
                    Toggle("Background Fill", isOn: Binding(
                        get: { binding.wrappedValue.boxStyle.fillColorHex != nil },
                        set: { enabled in
                            state.recordUndoSnapshot()
                            binding.wrappedValue.boxStyle.fillColorHex = enabled ? state.canvas.defaultAccentColorHex : nil
                            if enabled && binding.wrappedValue.boxStyle.fillOpacity < 0.05 {
                                binding.wrappedValue.boxStyle.fillOpacity = 0.12
                            }
                        }
                    ))
                    if block.boxStyle.fillColorHex != nil {
                        SwatchColorPicker(
                            label: "Fill",
                            hex: Binding(
                                get: { binding.wrappedValue.boxStyle.fillColorHex ?? "#F4F4F6" },
                                set: { binding.wrappedValue.boxStyle.fillColorHex = $0 }
                            ),
                            swatches: $state.canvas.paletteSwatches
                        ) { state.recordUndoSnapshot() }
                        HStack {
                            Text("Fill Opacity").font(.caption)
                            Slider(value: binding.boxStyle.fillOpacity, in: 0.05...1.0, step: 0.05)
                            Text("\(Int(block.boxStyle.fillOpacity * 100))%").font(.caption.monospacedDigit()).frame(width: 36)
                        }
                    }

                    Divider()

                    HStack {
                        Text("Border").font(.caption)
                        Slider(value: binding.boxStyle.borderWidthPt, in: 0...4, step: 0.25)
                        Text(String(format: "%.2f pt", block.boxStyle.borderWidthPt)).font(.caption.monospacedDigit()).frame(width: 44)
                    }
                    if block.boxStyle.borderWidthPt > 0.05 {
                        SwatchColorPicker(
                            label: "Stroke",
                            hex: Binding(
                                get: { binding.wrappedValue.boxStyle.borderColorHex ?? state.canvas.defaultRuleColorHex },
                                set: { binding.wrappedValue.boxStyle.borderColorHex = $0 }
                            ),
                            swatches: $state.canvas.paletteSwatches
                        ) { state.recordUndoSnapshot() }
                        Picker("Style", selection: binding.boxStyle.borderStyle) {
                            ForEach(CanvasBorderStyle.allCases) { s in Text(s.displayName).tag(s) }
                        }
                        .pickerStyle(.segmented)
                        HStack(spacing: 6) {
                            Text("Edges").font(.caption2).foregroundStyle(ChiffresTheme.inkSecondary)
                            Toggle("T", isOn: binding.boxStyle.borderEdges.top).toggleStyle(.button).controlSize(.mini)
                            Toggle("B", isOn: binding.boxStyle.borderEdges.bottom).toggleStyle(.button).controlSize(.mini)
                            Toggle("L", isOn: binding.boxStyle.borderEdges.left).toggleStyle(.button).controlSize(.mini)
                            Toggle("R", isOn: binding.boxStyle.borderEdges.right).toggleStyle(.button).controlSize(.mini)
                        }
                    }

                    Divider()

                    HStack(spacing: 8) {
                        MillimeterField(label: "R", value: binding.boxStyle.cornerRadiusMm, range: 0...25, step: 0.5) { state.recordUndoSnapshot() }
                        MillimeterField(label: "P", value: Binding(
                            get: { binding.wrappedValue.boxStyle.paddingLeftMm },
                            set: { v in
                                binding.wrappedValue.boxStyle.paddingTopMm = v
                                binding.wrappedValue.boxStyle.paddingBottomMm = v
                                binding.wrappedValue.boxStyle.paddingLeftMm = v
                                binding.wrappedValue.boxStyle.paddingRightMm = v
                            }
                        ), range: 0...15, step: 0.5) { state.recordUndoSnapshot() }
                    }

                    HStack {
                        Text("Opacity").font(.caption)
                        Slider(value: binding.boxStyle.opacity, in: 0.1...1.0, step: 0.05)
                        Text("\(Int(block.boxStyle.opacity * 100))%").font(.caption.monospacedDigit()).frame(width: 36)
                    }
                }
                .padding(.top, 8)
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .chiffresCard(cornerRadius: 12)

            // Multi-Page & Flow Rules (Documents only)
            if !mode.isVoucher {
                DisclosureGroup("Multi-Page & Layer Order", isExpanded: $showFlowRules) {
                    VStack(alignment: .leading, spacing: 9) {
                        Picker("Visibility", selection: binding.pageVisibility) {
                            ForEach(CanvasPageVisibility.allCases) { pv in Text(pv.displayName).tag(pv) }
                        }
                        Picker("Flow Anchor", selection: binding.flowAnchor) {
                            ForEach(CanvasFlowAnchor.allCases) { fa in Text(fa.displayName).tag(fa) }
                        }
                        HStack {
                            Button("Bring Forward") { state.bringForward(block.id) }.buttonStyle(.chiffresSecondaryCompact)
                            Button("Send Backward") { state.sendBackward(block.id) }.buttonStyle(.chiffresSecondaryCompact)
                        }
                    }
                    .padding(.top, 8)
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .chiffresCard(cornerRadius: 12)
            }
        }
    }

    // MARK: - Block-Specific Content Sections

    @ViewBuilder
    private func blockSpecificSection(binding: Binding<CanvasBlock>) -> some View {
        let block = binding.wrappedValue
        switch block.kind {
        case .logo:
            let cfg = Binding(
                get: { binding.wrappedValue.logoConfig ?? LogoBlockConfig() },
                set: { binding.wrappedValue.logoConfig = $0 }
            )
            GroupBox("Logo Asset") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Button("Choose Logo (PDF/PNG)...") { onUploadAsset(.blockLogo(block.id)) }
                            .buttonStyle(.chiffresSecondaryCompact)
                        if cfg.wrappedValue.assetRelPath != nil {
                            Button("Profile Default") { cfg.wrappedValue.assetRelPath = nil }
                                .buttonStyle(.chiffresGhost)
                        }
                    }
                    Toggle("Render logo in light tint (dark cards)", isOn: cfg.renderInLightColor)
                    Picker("Fit Mode", selection: cfg.contentMode) {
                        ForEach(CanvasImageContentMode.allCases) { m in Text(m.displayName).tag(m) }
                    }
                    .pickerStyle(.segmented)
                }
            }
            .groupBoxStyle(.chiffres)

        case .customImage:
            let cfg = Binding(
                get: { binding.wrappedValue.imageConfig ?? CustomImageBlockConfig() },
                set: { binding.wrappedValue.imageConfig = $0 }
            )
            GroupBox("Image Asset") {
                VStack(alignment: .leading, spacing: 8) {
                    Button("Choose Image (PDF/PNG/JPG)...") { onUploadAsset(.blockImage(block.id)) }
                        .buttonStyle(.chiffresSecondaryCompact)
                    Picker("Fit Mode", selection: cfg.contentMode) {
                        ForEach(CanvasImageContentMode.allCases) { m in Text(m.displayName).tag(m) }
                    }
                    .pickerStyle(.segmented)
                }
            }
            .groupBoxStyle(.chiffres)

        case .customText:
            let cfg = Binding(
                get: { binding.wrappedValue.textConfig ?? CustomTextBlockConfig() },
                set: { binding.wrappedValue.textConfig = $0 }
            )
            let activeLang: DocumentLanguage = cfg.wrappedValue.useSingleText ? .fr : richTextEditLang
            let runsBinding = Binding<[RichTextRun]>(
                get: { cfg.wrappedValue.resolvedRuns(for: activeLang) },
                set: { newRuns in
                    var updated = cfg.wrappedValue
                    updated.setRuns(newRuns, for: activeLang)
                    cfg.wrappedValue = updated
                    state.markDirty()
                }
            )
            GroupBox("Rich Text & Dynamic Tags") {
                VStack(alignment: .leading, spacing: 8) {
                    if !cfg.wrappedValue.useSingleText {
                        Picker("Edit Language", selection: $richTextEditLang) {
                            ForEach(DocumentLanguage.allCases) { lang in
                                Text(lang.rawValue.uppercased()).tag(lang)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                    }

                    RichTextBlockEditor(
                        runs: runsBinding,
                        baseFontSizePt: block.typography.fontSizePt ?? state.canvas.defaultFontSizePt,
                        baseColorHex: block.typography.textColorHex ?? state.canvas.defaultTextColorHex,
                        isVoucher: mode.isVoucher,
                        onCommitEdit: { state.recordUndoSnapshot() }
                    )

                    Toggle("Same content for FR / EN / DE", isOn: cfg.useSingleText)
                        .font(.caption)
                    Toggle("Auto-collapse empty tag lines", isOn: cfg.collapseEmptyTagLines)
                        .font(.caption)
                }
            }
            .groupBoxStyle(.chiffres)

        case .dividerLine:
            let cfg = Binding(
                get: { binding.wrappedValue.dividerConfig ?? DividerLineBlockConfig() },
                set: { binding.wrappedValue.dividerConfig = $0 }
            )
            GroupBox("Line Style") {
                VStack(alignment: .leading, spacing: 8) {
                    Picker("Orientation", selection: cfg.orientation) {
                        ForEach(CanvasLineOrientation.allCases) { o in Text(o.displayName).tag(o) }
                    }
                    .pickerStyle(.segmented)
                    Picker("Stroke", selection: cfg.lineStyle) {
                        ForEach(CanvasBorderStyle.allCases) { s in Text(s.displayName).tag(s) }
                    }
                    .pickerStyle(.segmented)
                    HStack {
                        Text("Thickness").font(.caption)
                        Slider(value: cfg.thicknessPt, in: 0.25...6, step: 0.25)
                        Text(String(format: "%.2f pt", cfg.wrappedValue.thicknessPt)).font(.caption.monospacedDigit()).frame(width: 44)
                    }
                    SwatchColorPicker(
                        label: "Color",
                        hex: Binding(
                            get: { cfg.wrappedValue.colorHex ?? state.canvas.defaultRuleColorHex },
                            set: { cfg.wrappedValue.colorHex = $0 }
                        ),
                        swatches: $state.canvas.paletteSwatches
                    ) { state.recordUndoSnapshot() }
                }
            }
            .groupBoxStyle(.chiffres)

        case .shapeRect:
            let cfg = Binding(
                get: { binding.wrappedValue.shapeConfig ?? ShapeRectBlockConfig() },
                set: { binding.wrappedValue.shapeConfig = $0 }
            )
            GroupBox("Shape") {
                VStack(alignment: .leading, spacing: 8) {
                    Picker("Kind", selection: cfg.shapeKind) {
                        ForEach(CanvasShapeKind.allCases) { k in Text(k.displayName).tag(k) }
                    }
                    .pickerStyle(.segmented)
                    SwatchColorPicker(
                        label: "Fill",
                        hex: Binding(
                            get: { binding.wrappedValue.boxStyle.fillColorHex ?? state.canvas.defaultAccentColorHex },
                            set: { binding.wrappedValue.boxStyle.fillColorHex = $0 }
                        ),
                        swatches: $state.canvas.paletteSwatches
                    ) { state.recordUndoSnapshot() }
                    HStack {
                        Text("Opacity").font(.caption)
                        Slider(value: binding.boxStyle.fillOpacity, in: 0.05...1.0, step: 0.05)
                        Text("\(Int(block.boxStyle.fillOpacity * 100))%").font(.caption.monospacedDigit()).frame(width: 36)
                    }
                }
            }
            .groupBoxStyle(.chiffres)

        case .lineItemsTable:
            let cfg = Binding(
                get: { binding.wrappedValue.tableConfig ?? TableBlockConfig() },
                set: { binding.wrappedValue.tableConfig = $0 }
            )
            GroupBox("Table Columns & Styling") {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Show Quantity Column", isOn: cfg.showQuantityColumn)
                    Toggle("Show Unit Price Column", isOn: cfg.showUnitPriceColumn)

                    Picker("Header Style", selection: cfg.headerStyle) {
                        ForEach(TableHeaderStyle.allCases) { s in Text(s.displayName).tag(s) }
                    }
                    Toggle("Uppercase Headers", isOn: cfg.headerUppercase)
                    if cfg.wrappedValue.headerStyle == .tintedBand {
                        SwatchColorPicker(label: "Header Bg", hex: cfg.headerFillHex, swatches: $state.canvas.paletteSwatches) { state.recordUndoSnapshot() }
                    }

                    Toggle("Row Separators", isOn: cfg.showRowSeparators)
                    Toggle("Zebra Row Striping", isOn: cfg.zebraStriping)

                    HStack {
                        Text("Item Spacing").font(.caption)
                        Slider(value: cfg.itemSpacingPt, in: 6...28, step: 1)
                        Text("\(Int(cfg.wrappedValue.itemSpacingPt)) pt").font(.caption.monospacedDigit()).frame(width: 38)
                    }

                    Divider()
                    LabeledContent("Title (FR)") { TextField("", text: cfg.serviceColumnTitleFR).textFieldStyle(.roundedBorder) }
                    LabeledContent("Title (EN)") { TextField("", text: cfg.serviceColumnTitleEN).textFieldStyle(.roundedBorder) }
                    LabeledContent("Title (DE)") { TextField("", text: cfg.serviceColumnTitleDE).textFieldStyle(.roundedBorder) }
                }
            }
            .groupBoxStyle(.chiffres)

        case .paymentFooter:
            let cfg = Binding(
                get: { binding.wrappedValue.paymentConfig ?? PaymentFooterBlockConfig() },
                set: { binding.wrappedValue.paymentConfig = $0 }
            )
            let activeTermsLang: DocumentLanguage = cfg.wrappedValue.useSingleTermsNote ? .fr : richTextEditLang
            let termsNoteBinding = Binding<String>(
                get: {
                    switch activeTermsLang {
                    case .fr: return cfg.wrappedValue.termsNoteFR
                    case .en: return cfg.wrappedValue.termsNoteEN
                    case .de: return cfg.wrappedValue.termsNoteDE
                    }
                },
                set: { newValue in
                    var updated = cfg.wrappedValue
                    switch activeTermsLang {
                    case .fr: updated.termsNoteFR = newValue
                    case .en: updated.termsNoteEN = newValue
                    case .de: updated.termsNoteDE = newValue
                    }
                    cfg.wrappedValue = updated
                    state.markDirty()
                }
            )
            GroupBox("Totals & Payment / QR") {
                VStack(alignment: .leading, spacing: 8) {
                    Picker("Footer Mode", selection: cfg.footerMode) {
                        ForEach(LayoutFooterMode.allCases) { m in Text(m.displayName).tag(m) }
                    }
                    .onChange(of: cfg.wrappedValue.footerMode) { _, newMode in
                        if newMode == .fullSwissQRBill {
                            binding.wrappedValue.xMm = 0
                            binding.wrappedValue.widthMm = state.canvas.pageWidthMm
                            binding.wrappedValue.heightMm = 105
                            binding.wrappedValue.yMm = state.canvas.pageHeightMm - 105
                            binding.wrappedValue.flowAnchor = .bottomOfLastPage
                        }
                    }

                    Toggle("Show VAT-exempt notice", isOn: cfg.showVatExemptionNotice)
                    Toggle("Show due date", isOn: cfg.showDueDate)

                    Divider()

                    HStack {
                        Text("Conditions / Note")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(ChiffresTheme.inkSecondary)
                        Spacer()
                        Menu {
                            Button("Due Date ({document.dueDate})") {
                                state.recordUndoSnapshot()
                                termsNoteBinding.wrappedValue += "{document.dueDate}"
                            }
                            Button("Payment Terms Days ({document.paymentDays})") {
                                state.recordUndoSnapshot()
                                termsNoteBinding.wrappedValue += "{document.paymentDays}"
                            }
                            Button("Issue Date ({document.date})") {
                                state.recordUndoSnapshot()
                                termsNoteBinding.wrappedValue += "{document.date}"
                            }
                            Button("Document Number ({document.number})") {
                                state.recordUndoSnapshot()
                                termsNoteBinding.wrappedValue += "{document.number}"
                            }
                            Button("Grand Total ({total})") {
                                state.recordUndoSnapshot()
                                termsNoteBinding.wrappedValue += "{total}"
                            }
                        } label: {
                            Label("Insert Tag", systemImage: "curlybraces")
                                .font(.caption2)
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }

                    if !cfg.wrappedValue.useSingleTermsNote {
                        Picker("Note Language", selection: $richTextEditLang) {
                            ForEach(DocumentLanguage.allCases) { lang in
                                Text(lang.rawValue.uppercased()).tag(lang)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                    }

                    TextEditor(text: termsNoteBinding)
                        .font(.caption)
                        .frame(height: 60)
                        .border(ChiffresTheme.hairline)

                    Toggle("Same note for FR / EN / DE", isOn: cfg.useSingleTermsNote)
                        .font(.caption)

                    if cfg.wrappedValue.footerMode == .estimateSignature {
                        Divider()
                        Button("Choose Signature (PDF/PNG)...") { onUploadAsset(.paymentSignature(block.id)) }
                            .buttonStyle(.chiffresSecondaryCompact)
                        Text("Approval Notice (FR) — {number}").font(.caption2).foregroundStyle(ChiffresTheme.inkSecondary)
                        TextEditor(text: cfg.signatureApprovalTextFR)
                            .font(.caption)
                            .frame(height: 54)
                            .border(ChiffresTheme.hairline)
                    }
                }
            }
            .groupBoxStyle(.chiffres)

        default:
            EmptyView()
        }
    }

    // MARK: - 3. Multi-Selection Inspector

    private var multiSelectionInspector: some View {
        VStack(alignment: .leading, spacing: 14) {
            inspectorHeader(title: "\(state.selectedBlockIds.count) Blocks Selected", subtitle: "Align, distribute, or batch edit")

            GroupBox("Alignment & Distribution") {
                VStack(spacing: 10) {
                    HStack {
                        quickAlignBtn("align.horizontal.left") { state.alignSelection(.left) }
                        quickAlignBtn("align.horizontal.center") { state.alignSelection(.centerH) }
                        quickAlignBtn("align.horizontal.right") { state.alignSelection(.right) }
                        Spacer()
                        quickAlignBtn("align.vertical.top") { state.alignSelection(.top) }
                        quickAlignBtn("align.vertical.center") { state.alignSelection(.centerV) }
                        quickAlignBtn("align.vertical.bottom") { state.alignSelection(.bottom) }
                    }
                    if state.selectedBlockIds.count >= 3 {
                        HStack {
                            Button("Distribute H") { state.distributeSelection(horizontal: true) }.buttonStyle(.chiffresSecondaryCompact)
                            Button("Distribute V") { state.distributeSelection(horizontal: false) }.buttonStyle(.chiffresSecondaryCompact)
                        }
                    }
                }
            }
            .groupBoxStyle(.chiffres)

            GroupBox("Batch Actions") {
                HStack {
                    Button("Duplicate") { state.duplicateSelection() }.buttonStyle(.chiffresSecondaryCompact)
                    Button("Delete Selected", role: .destructive) { state.deleteOrHideSelection() }.buttonStyle(.chiffresSecondaryCompact)
                }
            }
            .groupBoxStyle(.chiffres)
        }
    }

    private func inspectorHeader(title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.headline).foregroundStyle(ChiffresTheme.inkPrimary)
            Text(subtitle).font(.caption).foregroundStyle(ChiffresTheme.inkTertiary)
        }
    }

    private func quickAlignBtn(_ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11))
                .foregroundStyle(ChiffresTheme.inkSecondary)
                .frame(width: 24, height: 22)
                .background(ChiffresTheme.surfaceSubtle.opacity(0.6), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

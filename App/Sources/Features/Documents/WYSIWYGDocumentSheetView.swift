import SwiftUI
import AppKit
import ChiffresCore
import ChiffresPDF

struct CopiedDocumentLine: Codable {
    let item: DocumentItem
    let children: [DocumentItem]
}

enum DocumentItemClipboard {
    private static let pasteboardType = NSPasteboard.PasteboardType("ch.minguely.chiffres.document-items")

    static var copiedLineCount: Int {
        guard let data = NSPasteboard.general.data(forType: pasteboardType),
              let lines = try? JSONDecoder().decode([CopiedDocumentLine].self, from: data)
        else { return 0 }
        return lines.count
    }

    static var hasCopiedItems: Bool { copiedLineCount > 0 }

    static func copy(line: ComputedLineItem) {
        copy(lines: [line])
    }

    static func copy(lines: [ComputedLineItem]) {
        let payload = lines.map { line in
            CopiedDocumentLine(item: line.item, children: line.children.map(\.item))
        }
        guard !payload.isEmpty, let data = try? JSONEncoder().encode(payload) else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setData(data, forType: pasteboardType)
    }

    static func readForDocument(targetDocumentId: String, startingSortOrder: Int) -> [DocumentItem] {
        guard let data = NSPasteboard.general.data(forType: pasteboardType),
              let lines = try? JSONDecoder().decode([CopiedDocumentLine].self, from: data),
              !lines.isEmpty
        else { return [] }

        var result: [DocumentItem] = []
        var nextOrder = startingSortOrder
        let now = Date()

        for copied in lines {
            let newParentId = UUID().uuidString
            var parent = copied.item
            parent.id = newParentId
            parent.documentId = targetDocumentId
            parent.parentItemId = nil
            parent.sortOrder = nextOrder
            parent.createdAt = now
            parent.externalSource = nil
            parent.externalId = nil
            parent.externalHash = nil
            result.append(parent)
            nextOrder += 1

            for (childIdx, rawChild) in copied.children.enumerated() {
                var child = rawChild
                child.id = UUID().uuidString
                child.documentId = targetDocumentId
                child.parentItemId = newParentId
                child.sortOrder = childIdx
                child.createdAt = now
                child.externalSource = nil
                child.externalId = nil
                child.externalHash = nil
                result.append(child)
            }
        }
        return result
    }
}

/// Direct WYSIWYG A4 paper editor for Invoices and Estimates.
/// Renders the document's active `LayoutCanvas` at 1:1 PostScript points with uniform pinch-to-zoom,
/// live real-data header/footer blocks, and inline-editable line items directly inside the table zone.
struct WYSIWYGDocumentSheetView: View {
    @Binding var doc: Document
    @Binding var items: [DocumentItem]
    let calculation: DocumentCalculation
    let layout: LayoutConfig
    let profile: BusinessProfile
    let client: Client?
    let project: Project?
    let paymentMethod: PaymentMethod?
    let assetLoader: @Sendable (String) -> Data?
    let fallbackLogoData: Data?

    @Binding var zoom: CGFloat
    @Binding var needsAutoFit: Bool

    let onAddItem: (LineItemKind, DynamicPercentageMode) -> Void
    let onAddChildToGroup: (String, Decimal) -> Void
    let onMoveTopLevelItem: (String, Int) -> Void
    let onRemoveItem: (String) -> Void
    let onOpenCatalog: () -> Void
    let onUnlockRequested: () -> Void
    let copiedLineCount: Int
    let onCopyLine: (ComputedLineItem) -> Void
    let onPasteLines: () -> Void
    let richController: RichFormattingController

    private let ptPerMm: CGFloat = 72.0 / 25.4
    @State private var pinchBaseZoom: CGFloat? = nil
    @State private var isPinching: Bool = false
    @State private var lastViewportSize: CGSize = .zero
    @State private var hoveredItemId: String? = nil
    @State private var headerBackdropImage: NSImage? = nil

    private struct HeaderBackdropKey: Equatable {
        let docId: String
        let number: String
        let title: String
        let issueDate: TimeInterval
        let dueDate: TimeInterval
        let paymentDays: Int
        let language: DocumentLanguage
        let layoutId: String?
        let clientId: String?
        let projectId: String?
        let layout: LayoutConfig
        let client: Client?
        let project: Project?
        let profile: BusinessProfile
    }

    private var headerBackdropKey: HeaderBackdropKey {
        HeaderBackdropKey(
            docId: doc.id,
            number: doc.number,
            title: doc.title,
            issueDate: doc.issueDate.timeIntervalSinceReferenceDate,
            dueDate: doc.dueDate?.timeIntervalSinceReferenceDate ?? 0,
            paymentDays: doc.paymentDays,
            language: doc.language,
            layoutId: doc.layoutId,
            clientId: doc.clientId,
            projectId: doc.projectId,
            layout: layout,
            client: client,
            project: project,
            profile: profile
        )
    }

    private var canvas: LayoutCanvas {
        layout.resolvedCanvas(kind: doc.kind).upgradingLegacyTextBlocks(documentKind: doc.kind)
    }

    private var tableBlock: CanvasBlock? {
        canvas.blocks.first(where: { $0.kind == .lineItemsTable && $0.isVisible })
    }

    private var paymentBlock: CanvasBlock? {
        canvas.blocks.first(where: { $0.kind == .paymentFooter && $0.isVisible })
    }

    var body: some View {
        let pageW_pt = CGFloat(canvas.pageWidthMm) * ptPerMm
        let pageH_pt = CGFloat(canvas.pageHeightMm) * ptPerMm
        let displayW = pageW_pt * zoom

        GeometryReader { viewportGeo in
            ZStack(alignment: .bottom) {
                ScrollView([.horizontal, .vertical]) {
                    VStack(spacing: 12) {
                        if doc.isLocked {
                            lockedBanner
                                .frame(width: min(max(displayW, 420), 680))
                        }

                        // 1:1 PostScript point A4 paper sheet with uniform scaleEffect
                        paperSheet(pageW: pageW_pt, minPageH: pageH_pt)
                            .frame(width: pageW_pt, alignment: .topLeading)
                            .scaleEffect(zoom, anchor: .topLeading)
                            .frame(width: displayW, alignment: .topLeading)
                            .background(Color.clear)
                    }
                    .padding(28)
                    .frame(
                        minWidth: max(viewportGeo.size.width, displayW + 56),
                        minHeight: viewportGeo.size.height,
                        alignment: .top
                    )
                }
                .background(ChiffresTheme.canvas)
                .simultaneousGesture(
                    MagnifyGesture()
                        .onChanged { value in
                            if pinchBaseZoom == nil {
                                pinchBaseZoom = zoom
                                isPinching = true
                            }
                            if let base = pinchBaseZoom {
                                zoom = min(max(base * value.magnification, 0.45), 2.2)
                            }
                        }
                        .onEnded { _ in
                            pinchBaseZoom = nil
                            isPinching = false
                        }
                )

                if isPinching {
                    Text("\(Int((zoom * 100).rounded()))%")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.84), in: Capsule())
                        .padding(.bottom, 14)
                        .transition(.opacity)
                }
            }
            .onAppear {
                lastViewportSize = viewportGeo.size
                if needsAutoFit { fitZoom(viewportGeo.size, pageW_pt: pageW_pt) }
                refreshHeaderBackdrop()
            }
            .onChange(of: headerBackdropKey) { _, _ in
                refreshHeaderBackdrop()
            }
            .onChange(of: viewportGeo.size) { _, newSize in
                lastViewportSize = newSize
                if needsAutoFit { fitZoom(newSize, pageW_pt: pageW_pt) }
            }
            .onChange(of: needsAutoFit) { _, shouldFit in
                if shouldFit { fitZoom(lastViewportSize, pageW_pt: pageW_pt) }
            }
        }
    }

    private func fitZoom(_ size: CGSize, pageW_pt: CGFloat) {
        guard size.width > 100 else { return }
        let availW = max(200, size.width - 64)
        zoom = min(1.12, max(0.55, availW / pageW_pt))
        needsAutoFit = false
    }

    private var lockedBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.fill")
                .font(.caption)
                .foregroundStyle(ChiffresTheme.inkSecondary)
            Text("This \(doc.kind.displayName.lowercased()) is locked because it was finalized. Unlock to edit.")
                .font(.caption)
                .foregroundStyle(ChiffresTheme.inkSecondary)
            Spacer()
            Button("Unlock...") { onUnlockRequested() }
                .buttonStyle(.chiffresSecondaryCompact)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(ChiffresTheme.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(ChiffresTheme.hairline, lineWidth: 1))
    }

    // MARK: - Live WYSIWYG Paper Sheet

    @ViewBuilder
    private func paperSheet(pageW: CGFloat, minPageH: CGFloat) -> some View {
        let tBlock = tableBlock
        let tableStartY = CGFloat(tBlock?.yMm ?? 115) * ptPerMm
        let tableX = CGFloat(tBlock?.xMm ?? canvas.marginLeftMm) * ptPerMm
        let tableW = CGFloat(tBlock?.widthMm ?? canvas.contentWidthMm) * ptPerMm
        let mBottom = CGFloat(canvas.marginBottomMm) * ptPerMm

        ZStack(alignment: .topLeading) {
            // 1. Paper surface (shadow applied strictly to the sheet background, never to child blocks)
            Color.fromHex(canvas.pageBackgroundColorHex)
                .shadow(color: .black.opacity(0.11), radius: 14, x: 0, y: 5)

            // 2. Pixel-identical CoreGraphics + CoreText Page 1 header & graphic backdrop
            if let backdrop = headerBackdropImage {
                Image(nsImage: backdrop)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: pageW, height: minPageH, alignment: .topLeading)
                    .allowsHitTesting(false)
            }

            // 3. Flowing Editable Content Column (Table + Inline Add Controls + Live Totals + Payment/QR)
            VStack(alignment: .leading, spacing: 0) {
                Spacer().frame(height: tableStartY)

                editableTableSection(tBlock: tBlock, tableW: tableW)
                    .frame(minWidth: tableW, alignment: .leading)
                    .padding(.leading, tableX)

                Spacer(minLength: 28)

                // Live Totals + Payment / QR Footer
                liveFooterSection(pageW: pageW, tableX: tableX, tableW: tableW)
                    .padding(.bottom, (paymentBlock?.paymentConfig?.footerMode == .fullSwissQRBill) ? 0 : mBottom)
            }
            .frame(minWidth: pageW, maxWidth: pageW, minHeight: minPageH, alignment: .topLeading)
        }
        .frame(minWidth: pageW, maxWidth: pageW, minHeight: minPageH, alignment: .topLeading)
    }

    // MARK: - CoreGraphics Header Backdrop Rendering

    private func refreshHeaderBackdrop() {
        let ctx = DocumentRenderContext(
            document: doc,
            items: [],
            profile: profile,
            client: client,
            project: project,
            paymentMethod: paymentMethod,
            layout: layout,
            logoData: fallbackLogoData,
            signatureData: nil,
            assetLoader: assetLoader
        )
        let pdfData = DocumentPDFRenderer.renderHeaderBackdropPDFData(context: ctx)
        guard let provider = CGDataProvider(data: pdfData as CFData),
              let pdfDoc = CGPDFDocument(provider),
              let page = pdfDoc.page(at: 1) else {
            headerBackdropImage = nil
            return
        }
        let box = page.getBoxRect(.mediaBox)
        guard box.width > 0, box.height > 0 else {
            headerBackdropImage = nil
            return
        }
        let scale: CGFloat = 2.5
        let pxW = max(1, Int(ceil(box.width * scale)))
        let pxH = max(1, Int(ceil(box.height * scale)))
        guard let cgCtx = CGContext(
            data: nil,
            width: pxW,
            height: pxH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            headerBackdropImage = nil
            return
        }
        cgCtx.interpolationQuality = .high
        cgCtx.scaleBy(x: scale, y: scale)
        cgCtx.translateBy(x: -box.minX, y: -box.minY)
        cgCtx.drawPDFPage(page)
        if let cgImg = cgCtx.makeImage() {
            headerBackdropImage = NSImage(cgImage: cgImg, size: NSSize(width: box.width, height: box.height))
        }
    }

    // MARK: - Inline Editable Line-Items Table (Directly on the A4 Sheet!)

    @ViewBuilder
    private func editableTableSection(tBlock: CanvasBlock?, tableW: CGFloat) -> some View {
        let cfg = tBlock?.tableConfig ?? TableBlockConfig(
            showQuantityColumn: layout.showQuantityColumn,
            showUnitPriceColumn: layout.showUnitPriceColumn,
            quantityColumnWidthMm: layout.quantityColumnWidthMm,
            unitPriceColumnWidthMm: layout.unitPriceColumnWidthMm,
            priceColumnWidthMm: layout.priceColumnWidthMm,
            serviceColumnTitleFR: layout.serviceColumnTitleFR,
            serviceColumnTitleEN: layout.serviceColumnTitleEN,
            serviceColumnTitleDE: layout.serviceColumnTitleDE
        )
        let baseSize = CGFloat(tBlock?.typography.fontSizePt ?? canvas.defaultFontSizePt)
        let notesSize = CGFloat(cfg.notesFontSizePt)
        let textColor = Color.fromHex(tBlock?.typography.textColorHex ?? canvas.defaultTextColorHex)
        let mutedColor = Color.fromHex(canvas.defaultMutedColorHex)
        let ruleColor = Color.fromHex(canvas.defaultRuleColorHex)
        let strings = DocumentPDFStrings.forLanguage(doc.language)

        let qtyW = cfg.showQuantityColumn ? CGFloat(cfg.quantityColumnWidthMm) * ptPerMm : 0
        let unitW = cfg.showUnitPriceColumn ? CGFloat(cfg.unitPriceColumnWidthMm) * ptPerMm : 0
        let priceW = CGFloat(cfg.priceColumnWidthMm) * ptPerMm

        let serviceTitleRaw = cfg.serviceColumnTitle(for: doc.language)
        let serviceTitle = cfg.headerUppercase ? serviceTitleRaw.uppercased() : serviceTitleRaw
        let qtyTitle = cfg.headerUppercase ? strings.quantityHeader.uppercased() : strings.quantityHeader
        let unitTitle = cfg.headerUppercase ? strings.unitPriceHeader.uppercased() : strings.unitPriceHeader
        let priceTitle = cfg.headerUppercase ? strings.priceHeader.uppercased() : strings.priceHeader

        let topLines = calculation.topLevelLines

        VStack(alignment: .leading, spacing: 0) {
            if cfg.headerStyle == .hairline && cfg.showQuantityColumn {
                Rectangle().fill(ruleColor).frame(width: tableW, height: 0.65)
                    .padding(.bottom, 4)
            }

            // Table Header Row (matches layout's real header style!)
            HStack(spacing: 6) {
                if cfg.showQuantityColumn {
                    Text(qtyTitle).frame(width: qtyW, alignment: .leading)
                }
                Text(serviceTitle).frame(maxWidth: .infinity, alignment: .leading)
                if cfg.showUnitPriceColumn {
                    Text(unitTitle).frame(width: unitW, alignment: .trailing)
                }
                Text(priceTitle).frame(width: priceW, alignment: .trailing)
            }
            .font(.system(size: baseSize, weight: cfg.headerStyle == .tintedBand ? .semibold : .regular))
            .foregroundStyle(cfg.headerTextHex.map { Color.fromHex($0) } ?? (cfg.headerStyle == .minimal ? mutedColor : textColor))
            .padding(.vertical, cfg.headerStyle == .tintedBand ? 5 : 4)
            .padding(.horizontal, cfg.headerStyle == .tintedBand ? 5 : 0)
            .frame(width: tableW, alignment: .leading)
            .background(cfg.headerStyle == .tintedBand ? Color.fromHex(cfg.headerFillHex) : .clear)

            if cfg.headerStyle == .hairline {
                Rectangle().fill(ruleColor).frame(width: tableW, height: 0.7)
            }

            // Editable Line Item Rows
            if topLines.isEmpty {
                VStack(spacing: 6) {
                    Text("No line items yet")
                        .font(.system(size: baseSize))
                        .foregroundStyle(mutedColor.opacity(0.7))
                    if !doc.isLocked {
                        Button("+ Add First Line") { onAddItem(.cost, .subtract) }
                            .buttonStyle(.chiffresSecondaryCompact)
                    }
                }
                .frame(width: tableW)
                .padding(.vertical, 24)
            } else {
                ForEach(Array(topLines.enumerated()), id: \.element.item.id) { idx, line in
                    editableRow(
                        line: line,
                        rowIndex: idx,
                        totalRows: topLines.count,
                        tableW: tableW,
                        cfg: cfg,
                        qtyW: qtyW,
                        unitW: unitW,
                        priceW: priceW,
                        baseSize: baseSize,
                        notesSize: notesSize,
                        textColor: textColor,
                        mutedColor: mutedColor,
                        ruleColor: ruleColor
                    )
                }
            }

            // Quiet Inline Add Bar directly on the paper (hidden when locked)
            if !doc.isLocked {
                HStack(spacing: 6) {
                    inlineAddPill("Line", icon: "plus") { onAddItem(.cost, .subtract) }
                    inlineAddPill("Group", icon: "folder.badge.plus") { onAddItem(.group, .subtract) }
                    inlineAddPill("Catalog", icon: "books.vertical") { onOpenCatalog() }
                    if copiedLineCount > 0 {
                        inlineAddPill(
                            copiedLineCount == 1 ? "Paste Line" : "Paste \(copiedLineCount) Lines",
                            icon: "doc.on.clipboard"
                        ) { onPasteLines() }
                    }

                    Menu {
                        Button("Subtotal") { onAddItem(.subtotal, .subtract) }
                        Button("Discount (-%)") { onAddItem(.dynamicCost, .subtract) }
                        Button("Surcharge (+%)") { onAddItem(.dynamicCost, .add) }
                        Divider()
                        Button("Section Title") { onAddItem(.title, .subtract) }
                        Button("Note Paragraph") { onAddItem(.note, .subtract) }
                        Divider()
                        Button("Page Break") { onAddItem(.pageBreak, .subtract) }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(ChiffresTheme.inkSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.05), in: Capsule())
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
                .frame(width: tableW, alignment: .leading)
                .padding(.top, 12)
                .padding(.bottom, 6)
            }
        }
    }

    @ViewBuilder
    private func editableRow(
        line: ComputedLineItem,
        rowIndex: Int,
        totalRows: Int,
        tableW: CGFloat,
        cfg: TableBlockConfig,
        qtyW: CGFloat,
        unitW: CGFloat,
        priceW: CGFloat,
        baseSize: CGFloat,
        notesSize: CGFloat,
        textColor: Color,
        mutedColor: Color,
        ruleColor: Color
    ) -> some View {
        let itemId = line.item.id
        let isHovered = hoveredItemId == itemId
        let itemBinding = safeItemBinding(id: itemId, fallback: line.item)

        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                rowContent(
                    line: line,
                    item: itemBinding,
                    cfg: cfg,
                    qtyW: qtyW,
                    unitW: unitW,
                    priceW: priceW,
                    baseSize: baseSize,
                    notesSize: notesSize,
                    textColor: textColor,
                    mutedColor: mutedColor,
                    ruleColor: ruleColor
                )
                .padding(.vertical, max(4, CGFloat(cfg.itemSpacingPt) * 0.42))
                .padding(.horizontal, 3)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(
                            isHovered
                                ? (doc.isLocked ? ChiffresTheme.inkSecondary.opacity(0.04) : ChiffresTheme.vermilion.opacity(0.04))
                                : (cfg.zebraStriping && rowIndex % 2 == 1 ? Color.fromHex(cfg.zebraFillHex) : .clear)
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .strokeBorder(
                            isHovered
                                ? (doc.isLocked ? ChiffresTheme.hairline : ChiffresTheme.vermilion.opacity(0.28))
                                : .clear,
                            lineWidth: 0.75
                        )
                )

                if cfg.showRowSeparators {
                    Rectangle().fill(Color.fromHex(cfg.rowSeparatorHex)).frame(height: 0.5)
                }
            }
            .frame(width: tableW, alignment: .leading)

            // Hover-reveal quiet row actions inside the same hover hit-area (including the 6pt margin)
            HStack(spacing: 2) {
                rowMiniIcon("doc.on.doc") { onCopyLine(line) }
                    .help(line.item.kind == .group ? "Copy Group" : "Copy Line")
                if !doc.isLocked {
                    if rowIndex > 0 {
                        rowMiniIcon("arrow.up") { onMoveTopLevelItem(itemId, -1) }
                    }
                    if rowIndex < totalRows - 1 {
                        rowMiniIcon("arrow.down") { onMoveTopLevelItem(itemId, 1) }
                    }
                    rowMiniIcon("trash", destructive: true) { onRemoveItem(itemId) }
                }
            }
            .padding(2)
            .background(Color.white.opacity(0.96), in: Capsule())
            .overlay(Capsule().strokeBorder(ChiffresTheme.hairline, lineWidth: 0.75))
            .fixedSize()
            .padding(.leading, 6)
            .padding(.top, 2)
            .frame(width: 92, alignment: .leading)
            .opacity(isHovered ? 1 : 0)
            .allowsHitTesting(isHovered)
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering {
                hoveredItemId = itemId
            } else if hoveredItemId == itemId {
                hoveredItemId = nil
            }
        }
        .contextMenu {
            Button(line.item.kind == .group ? "Copy Group" : "Copy Line") {
                onCopyLine(line)
            }
            if !doc.isLocked {
                Button("Paste Line(s)") {
                    onPasteLines()
                }
                .disabled(copiedLineCount == 0)
                Divider()
                Button("Delete", role: .destructive) {
                    onRemoveItem(itemId)
                }
            }
        }
    }

    @ViewBuilder
    private func rowContent(
        line: ComputedLineItem,
        item: Binding<DocumentItem>,
        cfg: TableBlockConfig,
        qtyW: CGFloat,
        unitW: CGFloat,
        priceW: CGFloat,
        baseSize: CGFloat,
        notesSize: CGFloat,
        textColor: Color,
        mutedColor: Color,
        ruleColor: Color
    ) -> some View {
        switch line.item.kind {
        case .pageBreak:
            HStack(spacing: 6) {
                Rectangle().fill(ruleColor.opacity(0.35)).frame(height: 0.75)
                Text("PAGE BREAK")
                    .font(.system(size: 7.5, weight: .semibold))
                    .foregroundStyle(mutedColor)
                Rectangle().fill(ruleColor.opacity(0.35)).frame(height: 0.75)
            }
            .padding(.vertical, 4)

        case .title:
            TextField("Section Title", text: item.title)
                .textFieldStyle(.plain)
                .font(.system(size: baseSize + 0.5, weight: .semibold))
                .foregroundStyle(textColor)
                .disabled(doc.isLocked)

        case .note:
            VStack(alignment: .leading, spacing: 2) {
                TextField("Note heading (optional)", text: item.title)
                    .textFieldStyle(.plain)
                    .font(.system(size: notesSize, weight: .semibold))
                    .foregroundStyle(mutedColor)
                    .disabled(doc.isLocked)
                if !doc.isLocked || !InlineMarkup.plainText(from: item.notes.wrappedValue).isEmpty {
                    InlineRichTextEditor(
                        markup: item.notes,
                        placeholder: "Note text...",
                        fontFamily: tableBlock?.typography.fontFamily ?? canvas.defaultFontFamily,
                        fontSize: notesSize,
                        textColor: NSColor(mutedColor),
                        isEditable: !doc.isLocked,
                        controller: richController
                    )
                }
            }

        case .subtotal:
            VStack(alignment: .leading, spacing: 4) {
                Rectangle().fill(ruleColor).frame(height: 0.65)
                HStack(spacing: 6) {
                    TextField("Sous-total", text: item.title)
                        .textFieldStyle(.plain)
                        .font(.system(size: baseSize, weight: .medium))
                        .foregroundStyle(textColor)
                        .disabled(doc.isLocked)
                    Text(SwissFormat.amount(line.amount))
                        .font(.system(size: baseSize, weight: .medium).monospacedDigit())
                        .foregroundStyle(textColor)
                        .frame(width: priceW, alignment: .trailing)
                }
            }

        case .dynamicCost:
            HStack(alignment: .top, spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    TextField("Discount or surcharge label", text: item.title)
                        .textFieldStyle(.plain)
                        .font(.system(size: baseSize, weight: .semibold))
                        .foregroundStyle(textColor)
                        .disabled(doc.isLocked)
                    if !doc.isLocked {
                        HStack(spacing: 4) {
                            Picker("", selection: item.percentageMode) {
                                Text("− %").tag(DynamicPercentageMode.subtract)
                                Text("+ %").tag(DynamicPercentageMode.add)
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .controlSize(.mini)
                            .frame(width: 68)
                            TextField("10", text: item.percentage)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 8.5).monospacedDigit())
                                .frame(width: 40)
                            Text("%").font(.system(size: 8.5)).foregroundStyle(mutedColor)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(SwissFormat.amount(line.amount))
                    .font(.system(size: baseSize).monospacedDigit())
                    .foregroundStyle(textColor)
                    .frame(width: priceW, alignment: .trailing)
            }

        case .cost, .group:
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .top, spacing: 6) {
                    if cfg.showQuantityColumn {
                        if line.item.kind == .group {
                            Text(SwissFormat.quantity(line.effectiveQuantity, unit: line.effectiveUnit, durationSeconds: line.effectiveDurationSeconds))
                                .font(.system(size: baseSize).monospacedDigit())
                                .foregroundStyle(textColor)
                                .frame(width: qtyW, alignment: .leading)
                        } else {
                            HStack(spacing: 2) {
                                TextField("1", text: item.quantity)
                                    .textFieldStyle(.plain)
                                    .font(.system(size: baseSize).monospacedDigit())
                                    .frame(width: max(22, qtyW * 0.55))
                                TextField("h", text: item.unit)
                                    .textFieldStyle(.plain)
                                    .font(.system(size: baseSize - 0.5))
                                    .foregroundStyle(mutedColor)
                                    .frame(width: max(14, qtyW * 0.4))
                            }
                            .disabled(doc.isLocked)
                            .frame(width: qtyW, alignment: .leading)
                        }
                    }

                    // Description + Notes
                    VStack(alignment: .leading, spacing: 2) {
                        TextField("Service or item title...", text: item.title)
                            .textFieldStyle(.plain)
                            .font(.system(size: baseSize, weight: .semibold))
                            .foregroundStyle(textColor)
                            .disabled(doc.isLocked)

                        if !doc.isLocked || !InlineMarkup.plainText(from: item.notes.wrappedValue).isEmpty {
                            InlineRichTextEditor(
                                markup: item.notes,
                                placeholder: "Details / bullet points...",
                                fontFamily: tableBlock?.typography.fontFamily ?? canvas.defaultFontFamily,
                                fontSize: notesSize,
                                textColor: NSColor(textColor.opacity(0.86)),
                                isEditable: !doc.isLocked,
                                controller: richController
                            )
                        }

                        // Compact inline qty × unit price pill when those columns are hidden in the layout
                        if !doc.isLocked && line.item.kind == .cost && (!cfg.showQuantityColumn || !cfg.showUnitPriceColumn) {
                            HStack(spacing: 4) {
                                TextField("1", text: item.quantity)
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 8.5).monospacedDigit())
                                    .frame(width: 28)
                                    .padding(.horizontal, 3)
                                    .background(Color.black.opacity(0.04), in: RoundedRectangle(cornerRadius: 3))
                                TextField("unit", text: item.unit)
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 8.5))
                                    .frame(width: 24)
                                    .padding(.horizontal, 3)
                                    .background(Color.black.opacity(0.04), in: RoundedRectangle(cornerRadius: 3))
                                Text("×").font(.system(size: 8)).foregroundStyle(mutedColor)
                                TextField("0.00", text: item.unitPrice)
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 8.5).monospacedDigit())
                                    .frame(width: 48)
                                    .padding(.horizontal, 3)
                                    .background(Color.black.opacity(0.04), in: RoundedRectangle(cornerRadius: 3))
                            }
                            .foregroundStyle(mutedColor)
                            .padding(.top, 1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if cfg.showUnitPriceColumn {
                        TextField("0.00", text: item.unitPrice)
                            .textFieldStyle(.plain)
                            .multilineTextAlignment(.trailing)
                            .font(.system(size: baseSize).monospacedDigit())
                            .foregroundStyle(textColor)
                            .frame(width: unitW, alignment: .trailing)
                            .disabled(doc.isLocked)
                    }

                    Text(SwissFormat.amount(line.amount))
                        .font(.system(size: baseSize).monospacedDigit())
                        .foregroundStyle(textColor)
                        .frame(width: priceW, alignment: .trailing)
                }

                // Group sub-items
                if line.item.kind == .group {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(line.children, id: \.item.id) { child in
                            let childBinding = safeItemBinding(id: child.item.id, fallback: child.item)
                            HStack(alignment: .top, spacing: 4) {
                                Text("•").font(.system(size: notesSize)).foregroundStyle(mutedColor)
                                InlineRichTextEditor(
                                    markup: childBinding.notes,
                                    placeholder: "Sub-item note...",
                                    fontFamily: tableBlock?.typography.fontFamily ?? canvas.defaultFontFamily,
                                    fontSize: notesSize,
                                    textColor: NSColor(textColor.opacity(0.88)),
                                    isEditable: !doc.isLocked,
                                    controller: richController
                                )
                                TextField("1", text: childBinding.quantity)
                                    .textFieldStyle(.plain)
                                    .font(.system(size: notesSize).monospacedDigit())
                                    .frame(width: 28)
                                    .multilineTextAlignment(.trailing)
                                    .disabled(doc.isLocked)
                                Text(child.item.unit.isEmpty ? "h" : child.item.unit)
                                    .font(.system(size: notesSize))
                                    .foregroundStyle(mutedColor)
                                if !doc.isLocked {
                                    Button { onRemoveItem(child.item.id) } label: {
                                        Image(systemName: "xmark").font(.system(size: 7.5))
                                            .foregroundStyle(mutedColor)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.leading, cfg.showQuantityColumn ? qtyW + 6 : 8)
                        }
                        if !doc.isLocked {
                            Button("+ Add Sub-item") {
                                onAddChildToGroup(line.item.id, line.item.unitPriceDecimal)
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 8.5, weight: .medium))
                            .foregroundStyle(ChiffresTheme.vermilion)
                            .padding(.leading, cfg.showQuantityColumn ? qtyW + 6 : 8)
                            .padding(.top, 2)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Live Totals & Payment / QR Footer

    @ViewBuilder
    private func liveFooterSection(pageW: CGFloat, tableX: CGFloat, tableW: CGFloat) -> some View {
        let pCfg = paymentBlock?.paymentConfig ?? PaymentFooterBlockConfig(
            footerMode: layout.footerMode,
            showVatExemptionNotice: layout.showVatExemptionNotice
        )
        let baseSize = CGFloat(paymentBlock?.typography.fontSizePt ?? canvas.defaultFontSizePt)
        let textColor = Color.fromHex(paymentBlock?.typography.textColorHex ?? canvas.defaultTextColorHex)
        let ruleColor = Color.fromHex(canvas.defaultRuleColorHex)
        let strings = DocumentPDFStrings.forLanguage(doc.language)

        VStack(alignment: .leading, spacing: 14) {
            // Totals Summary
            VStack(alignment: .leading, spacing: 4) {
                Rectangle().fill(ruleColor).frame(height: 0.7)

                if calculation.documentDiscountAmount != 0 {
                    HStack {
                        Text("\(strings.discountLabel) (\(doc.documentDiscountPercentDecimal.exactString)%)")
                        Spacer()
                        Text(SwissFormat.amount(calculation.documentDiscountAmount)).monospacedDigit()
                    }
                    .font(.system(size: baseSize))
                    .foregroundStyle(textColor)
                }

                if doc.vatEnabled && calculation.vatAmount > 0 {
                    HStack {
                        Text("\(strings.vatLabel) (\(doc.vatRateDecimal.exactString)%)")
                        Spacer()
                        Text(SwissFormat.amount(calculation.vatAmount)).monospacedDigit()
                    }
                    .font(.system(size: baseSize))
                    .foregroundStyle(textColor)
                }

                HStack {
                    Text(strings.totalLabel)
                        .fontWeight(doc.kind == .invoice ? .bold : .medium)
                    Spacer()
                    Text(SwissFormat.amount(calculation.grandTotal, currency: doc.currencyCode))
                        .fontWeight(doc.kind == .invoice ? .bold : .medium)
                        .monospacedDigit()
                }
                .font(.system(size: baseSize + 0.5))
                .foregroundStyle(textColor)

                if !doc.vatEnabled && pCfg.showVatExemptionNotice {
                    Text(strings.vatExemptNotice)
                        .font(.system(size: max(7, baseSize - 1)))
                        .foregroundStyle(textColor.opacity(0.72))
                }
            }
            .frame(width: tableW)
            .padding(.leading, tableX)

            // Payment / QR / Signature visual block
            if pCfg.footerMode == .fullSwissQRBill {
                sixQRBillPreview(pageW: pageW)
            } else if pCfg.footerMode != .none {
                compactFooterPreview(cfg: pCfg, baseSize: baseSize, textColor: textColor, ruleColor: ruleColor, strings: strings)
                    .frame(width: tableW, alignment: .leading)
                    .padding(.leading, tableX)
            }
        }
    }

    private func sixQRBillPreview(pageW: CGFloat) -> some View {
        let slipH = 105.0 * ptPerMm
        let receiptW = 62.0 * ptPerMm
        let iban = (paymentMethod?.iban.isEmpty == false ? paymentMethod!.iban : profile.iban)
        return VStack(spacing: 0) {
            Rectangle().fill(Color.secondary.opacity(0.45)).frame(height: 0.75)
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Récépissé").font(.system(size: 10, weight: .bold))
                    Text("Compte / Payable à\n\(iban)\n\(profile.displayName)")
                        .font(.system(size: 7))
                    Spacer()
                    Text("\(doc.currencyCode) \(SwissFormat.amount(calculation.grandTotal))")
                        .font(.system(size: 8.5, weight: .semibold).monospacedDigit())
                }
                .padding(12)
                .frame(width: receiptW, height: slipH, alignment: .topLeading)
                .overlay(alignment: .trailing) {
                    Rectangle().fill(Color.secondary.opacity(0.4)).frame(width: 0.75)
                }

                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Section paiement").font(.system(size: 10, weight: .bold))
                        ZStack {
                            Rectangle().fill(.black.opacity(0.05)).overlay(Rectangle().strokeBorder(.black.opacity(0.3), lineWidth: 0.7))
                            Image(systemName: "qrcode").font(.system(size: 46))
                        }
                        .frame(width: 46 * ptPerMm * 0.85, height: 46 * ptPerMm * 0.85)
                        Text("\(doc.currencyCode) \(SwissFormat.amount(calculation.grandTotal))")
                            .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Compte / Payable à").font(.system(size: 7.5, weight: .bold))
                        Text("\(iban)\n\(profile.displayName)").font(.system(size: 8.5))
                        if let c = client {
                            Text("Payable par").font(.system(size: 7.5, weight: .bold)).padding(.top, 4)
                            Text(c.formattedAddressLines.joined(separator: "\n")).font(.system(size: 8.5))
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(12)
                .frame(maxWidth: .infinity, minHeight: slipH, maxHeight: slipH, alignment: .topLeading)
            }
            .foregroundStyle(.black)
            .background(.white)
        }
        .frame(width: pageW)
    }

    @ViewBuilder
    private func compactFooterPreview(cfg: PaymentFooterBlockConfig, baseSize: CGFloat, textColor: Color, ruleColor: Color, strings: DocumentPDFStrings) -> some View {
        let iban = (paymentMethod?.iban.isEmpty == false ? paymentMethod!.iban : profile.iban)
        let bank = (paymentMethod?.bankName.isEmpty == false ? paymentMethod!.bankName : profile.bankName)

        VStack(alignment: .leading, spacing: 8) {
            Rectangle().fill(ruleColor).frame(height: 0.65)
            switch cfg.footerMode {
            case .swissQRAndBank:
                HStack(alignment: .top, spacing: 12) {
                    ZStack {
                        Rectangle().fill(textColor.opacity(0.06))
                        Image(systemName: "qrcode").font(.system(size: 28)).foregroundStyle(textColor)
                    }
                    .frame(width: 24.5 * ptPerMm, height: 24.5 * ptPerMm)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(String(format: strings.payableFormat, doc.paymentDays))
                        if !bank.isEmpty { Text("\(strings.bankLabel) \(bank)") }
                        if !iban.isEmpty { Text("\(strings.ibanLabel) \(iban)") }
                    }
                    .font(.system(size: baseSize))
                    .foregroundStyle(textColor)
                }
            case .bankOnly:
                VStack(alignment: .leading, spacing: 3) {
                    Text(String(format: strings.payableFormat, doc.paymentDays))
                    if !bank.isEmpty { Text("\(strings.bankLabel) \(bank)") }
                    if !iban.isEmpty { Text("\(strings.ibanLabel) \(iban)") }
                }
                .font(.system(size: baseSize))
                .foregroundStyle(textColor)
            case .estimateSignature:
                VStack(alignment: .leading, spacing: 14) {
                    Text(cfg.signatureApprovalText(for: doc.language, number: doc.number))
                        .font(.system(size: baseSize))
                        .foregroundStyle(textColor)
                    HStack(spacing: 32) {
                        VStack(alignment: .leading) {
                            Text(strings.placeDateLabel).font(.system(size: baseSize))
                            Rectangle().fill(ruleColor).frame(height: 0.6).padding(.top, 22)
                        }
                        VStack(alignment: .leading) {
                            Text(strings.clientSignatureLabel).font(.system(size: baseSize))
                            Rectangle().fill(ruleColor).frame(height: 0.6).padding(.top, 22)
                        }
                    }
                    .foregroundStyle(textColor)
                }
            default:
                EmptyView()
            }
        }
    }

    // MARK: - Helpers

    private func safeItemBinding(id: String, fallback: DocumentItem) -> Binding<DocumentItem> {
        Binding(
            get: { items.first(where: { $0.id == id }) ?? fallback },
            set: { updated in
                guard let i = items.firstIndex(where: { $0.id == id }) else { return }
                items[i] = updated
            }
        )
    }

    private func inlineAddPill(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 8.5, weight: .semibold))
                Text(title).font(.system(size: 9, weight: .medium)).lineLimit(1)
            }
            .foregroundStyle(ChiffresTheme.inkSecondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 3.5)
            .background(Color.black.opacity(0.045), in: Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
    }

    private func rowMiniIcon(_ icon: String, destructive: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(destructive ? ChiffresTheme.critical : ChiffresTheme.inkSecondary)
                .frame(width: 18, height: 18)
        }
        .buttonStyle(.plain)
    }
}

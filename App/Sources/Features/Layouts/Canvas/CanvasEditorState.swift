import SwiftUI
import AppKit
import ChiffresCore

/// Swiss standard C5/C6 window envelope guide overlay.
enum EnvelopeWindowGuide: String, CaseIterable, Identifiable {
    case none = "Off"
    case c5Right = "C5/C6 Right Window"
    case c5Left = "C5/C6 Left Window"

    var id: String { rawValue }

    /// Standard Swiss Post / DIN window coordinates in mm from top-left of an A4 page.
    var rectMm: CGRect? {
        switch self {
        case .none: return nil
        case .c5Right: return CGRect(x: 118, y: 45, width: 82, height: 45)
        case .c5Left: return CGRect(x: 20, y: 45, width: 85, height: 45)
        }
    }
}

enum CanvasBlockAlignment {
    case left, centerH, right
    case top, centerV, bottom
}

/// Interactive state, undo/redo history, selection, and commands for the unified Layout Canvas Studio.
@Observable
@MainActor
final class CanvasEditorState {
    var canvas: LayoutCanvas
    var selectedBlockIds: Set<String> = []
    var activeGuides: [SmartGuide] = []
    var liveGeometryBadge: String? = nil

    // Viewport & overlays
    var zoom: CGFloat = 0.85
    var needsAutoFit: Bool = true
    var showRulers: Bool = true
    var showGrid: Bool = false
    var gridStepMm: Double = 5.0
    var showMargins: Bool = true
    var snapEnabled: Bool = true
    var envelopeGuide: EnvelopeWindowGuide = .none
    var hasUnsavedChanges: Bool = false

    static let minZoom: CGFloat = 0.35
    static let maxZoom: CGFloat = 2.50

    func setZoom(_ value: CGFloat) {
        zoom = min(max(value, Self.minZoom), Self.maxZoom)
    }

    func zoomIn() {
        setZoom((zoom + 0.15).roundedToStep(0.05))
    }

    func zoomOut() {
        setZoom((zoom - 0.15).roundedToStep(0.05))
    }

    func fitToViewport(_ size: CGSize, basePxPerMm: CGFloat = 2.6) {
        guard size.width > 80, size.height > 80 else { return }
        let rulerAllowance: CGFloat = showRulers ? 22 : 0
        let padding: CGFloat = 56
        let availW = max(120, size.width - rulerAllowance - padding)
        let availH = max(120, size.height - rulerAllowance - padding)
        let pageBaseW = CGFloat(max(40, canvas.pageWidthMm)) * basePxPerMm
        let pageBaseH = CGFloat(max(40, canvas.pageHeightMm)) * basePxPerMm
        let fitScale = min(availW / pageBaseW, availH / pageBaseH)
        setZoom(min(1.15, fitScale))
        needsAutoFit = false
    }

    // Undo / Redo
    private var undoStack: [LayoutCanvas] = []
    private var redoStack: [LayoutCanvas] = []
    private let maxUndoSteps = 60

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    init(canvas: LayoutCanvas = LayoutCanvas()) {
        self.canvas = canvas
    }

    func load(_ newCanvas: LayoutCanvas) {
        self.canvas = newCanvas
        self.selectedBlockIds = []
        self.activeGuides = []
        self.liveGeometryBadge = nil
        self.undoStack = []
        self.redoStack = []
        self.hasUnsavedChanges = false
        self.needsAutoFit = true
    }

    var primarySelectedBlockId: String? {
        selectedBlockIds.count == 1 ? selectedBlockIds.first : nil
    }

    var primarySelectedBlockIndex: Int? {
        guard let id = primarySelectedBlockId else { return nil }
        return canvas.blocks.firstIndex(where: { $0.id == id })
    }

    var primarySelectedBlock: CanvasBlock? {
        guard let id = primarySelectedBlockId else { return nil }
        return canvas.blocks.first(where: { $0.id == id })
    }

    /// Safe ID-keyed binding that never crashes with Index Out of Range if the block is deleted,
    /// undone, or swapped while SwiftUI's AttributeGraph reconciles the inspector.
    func safeBlockBinding(id: String, fallback: CanvasBlock) -> Binding<CanvasBlock> {
        Binding(
            get: { [weak self] in
                self?.canvas.blocks.first(where: { $0.id == id }) ?? fallback
            },
            set: { [weak self] newValue in
                guard let self, let i = self.canvas.blocks.firstIndex(where: { $0.id == id }) else { return }
                self.canvas.blocks[i] = newValue
            }
        )
    }

    var selectedBlocks: [CanvasBlock] {
        canvas.blocks.filter { selectedBlockIds.contains($0.id) }
    }

    // MARK: - Undo / Redo

    func recordUndoSnapshot() {
        if undoStack.last == canvas { return }
        undoStack.append(canvas)
        if undoStack.count > maxUndoSteps {
            undoStack.removeFirst()
        }
        redoStack.removeAll()
        hasUnsavedChanges = true
    }

    func markDirty() {
        hasUnsavedChanges = true
    }

    func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(canvas)
        canvas = previous
        selectedBlockIds = selectedBlockIds.filter { id in canvas.blocks.contains(where: { $0.id == id }) }
        hasUnsavedChanges = true
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(canvas)
        canvas = next
        selectedBlockIds = selectedBlockIds.filter { id in canvas.blocks.contains(where: { $0.id == id }) }
        hasUnsavedChanges = true
    }

    // MARK: - Selection

    func select(_ id: String, additive: Bool = false) {
        if additive {
            if selectedBlockIds.contains(id) {
                selectedBlockIds.remove(id)
            } else {
                selectedBlockIds.insert(id)
            }
        } else {
            selectedBlockIds = [id]
        }
    }

    func clearSelection() {
        selectedBlockIds.removeAll()
    }

    // MARK: - Nudging & Alignment

    func nudgeSelection(dxMm: Double, dyMm: Double) {
        guard !selectedBlockIds.isEmpty else { return }
        recordUndoSnapshot()
        for idx in canvas.blocks.indices where selectedBlockIds.contains(canvas.blocks[idx].id) {
            guard !canvas.blocks[idx].isLocked else { continue }
            canvas.blocks[idx].xMm = clamp(canvas.blocks[idx].xMm + dxMm, min: 0, max: canvas.pageWidthMm - 4)
            canvas.blocks[idx].yMm = clamp(canvas.blocks[idx].yMm + dyMm, min: 0, max: canvas.pageHeightMm - 4)
        }
    }

    func alignSelection(_ alignment: CanvasBlockAlignment) {
        let indices = canvas.blocks.indices.filter { selectedBlockIds.contains(canvas.blocks[$0].id) && !canvas.blocks[$0].isLocked }
        guard !indices.isEmpty else { return }
        recordUndoSnapshot()

        if indices.count == 1 {
            // Single block -> align against page margins
            let i = indices[0]
            switch alignment {
            case .left: canvas.blocks[i].xMm = canvas.marginLeftMm
            case .centerH: canvas.blocks[i].xMm = (canvas.pageWidthMm - canvas.blocks[i].widthMm) / 2.0
            case .right: canvas.blocks[i].xMm = canvas.pageWidthMm - canvas.marginRightMm - canvas.blocks[i].widthMm
            case .top: canvas.blocks[i].yMm = canvas.marginTopMm
            case .centerV: canvas.blocks[i].yMm = (canvas.pageHeightMm - canvas.blocks[i].heightMm) / 2.0
            case .bottom: canvas.blocks[i].yMm = canvas.pageHeightMm - canvas.marginBottomMm - canvas.blocks[i].heightMm
            }
            return
        }

        let blocks = indices.map { canvas.blocks[$0] }
        let minX = blocks.map(\.xMm).min() ?? 0
        let maxX = blocks.map(\.maxXMm).max() ?? 0
        let midX = (minX + maxX) / 2.0
        let minY = blocks.map(\.yMm).min() ?? 0
        let maxY = blocks.map(\.maxYMm).max() ?? 0
        let midY = (minY + maxY) / 2.0

        for i in indices {
            switch alignment {
            case .left: canvas.blocks[i].xMm = minX
            case .centerH: canvas.blocks[i].xMm = midX - canvas.blocks[i].widthMm / 2.0
            case .right: canvas.blocks[i].xMm = maxX - canvas.blocks[i].widthMm
            case .top: canvas.blocks[i].yMm = minY
            case .centerV: canvas.blocks[i].yMm = midY - canvas.blocks[i].heightMm / 2.0
            case .bottom: canvas.blocks[i].yMm = maxY - canvas.blocks[i].heightMm
            }
        }
    }

    func distributeSelection(horizontal: Bool) {
        let indices = canvas.blocks.indices.filter { selectedBlockIds.contains(canvas.blocks[$0].id) && !canvas.blocks[$0].isLocked }
        guard indices.count >= 3 else { return }
        recordUndoSnapshot()

        if horizontal {
            let sorted = indices.sorted { canvas.blocks[$0].xMm < canvas.blocks[$1].xMm }
            let first = canvas.blocks[sorted.first!]
            let last = canvas.blocks[sorted.last!]
            let totalWidth = sorted.reduce(0.0) { $0 + canvas.blocks[$1].widthMm }
            let span = (last.maxXMm - first.xMm)
            let gap = (span - totalWidth) / Double(sorted.count - 1)
            var cursor = first.xMm
            for i in sorted {
                canvas.blocks[i].xMm = cursor
                cursor += canvas.blocks[i].widthMm + gap
            }
        } else {
            let sorted = indices.sorted { canvas.blocks[$0].yMm < canvas.blocks[$1].yMm }
            let first = canvas.blocks[sorted.first!]
            let last = canvas.blocks[sorted.last!]
            let totalHeight = sorted.reduce(0.0) { $0 + canvas.blocks[$1].heightMm }
            let span = (last.maxYMm - first.yMm)
            let gap = (span - totalHeight) / Double(sorted.count - 1)
            var cursor = first.yMm
            for i in sorted {
                canvas.blocks[i].yMm = cursor
                cursor += canvas.blocks[i].heightMm + gap
            }
        }
    }

    // MARK: - Block CRUD & Layering

    func addBlock(kind: CanvasBlockKind) {
        recordUndoSnapshot()
        let cx = max(canvas.marginLeftMm, (canvas.pageWidthMm - 60) / 2)
        let cy = max(canvas.marginTopMm, (canvas.pageHeightMm - 18) / 2)

        let block: CanvasBlock
        switch kind {
        case .customText:
            block = CanvasBlock(
                kind: .customText,
                name: "Text Block",
                xMm: cx, yMm: cy, widthMm: 64, heightMm: 14,
                pageVisibility: .firstPageOnly,
                textConfig: CustomTextBlockConfig(textFR: "Texte personnalisé", textEN: "Custom text", textDE: "Eigener Text", useSingleText: true)
            )
        case .customImage:
            block = CanvasBlock(
                kind: .customImage,
                name: "Image",
                xMm: cx, yMm: cy, widthMm: 36, heightMm: 26,
                pageVisibility: .firstPageOnly,
                imageConfig: CustomImageBlockConfig()
            )
        case .dividerLine:
            block = CanvasBlock(
                kind: .dividerLine,
                name: "Divider Line",
                xMm: canvas.marginLeftMm, yMm: cy, widthMm: canvas.contentWidthMm, heightMm: 4,
                pageVisibility: .firstPageOnly,
                dividerConfig: DividerLineBlockConfig(orientation: .horizontal, thicknessPt: 0.75)
            )
        case .shapeRect:
            block = CanvasBlock(
                kind: .shapeRect,
                name: "Accent Shape",
                xMm: cx, yMm: cy, widthMm: 44, heightMm: 18,
                pageVisibility: .firstPageOnly,
                boxStyle: BlockBoxStyle(fillColorHex: canvas.defaultAccentColorHex, fillOpacity: 0.14, cornerRadiusMm: 2),
                shapeConfig: ShapeRectBlockConfig(shapeKind: .rectangle)
            )
        case .logo:
            block = CanvasBlock(
                kind: .logo,
                name: "Brand Logo",
                xMm: canvas.marginLeftMm, yMm: canvas.marginTopMm, widthMm: 20, heightMm: 20,
                logoConfig: LogoBlockConfig()
            )
        default:
            // If semantic block already exists (hidden), reveal & select it; otherwise append
            if let existingIdx = canvas.blocks.firstIndex(where: { $0.kind == kind }) {
                canvas.blocks[existingIdx].isVisible = true
                selectedBlockIds = [canvas.blocks[existingIdx].id]
                return
            }
            block = CanvasBlock(
                kind: kind,
                xMm: cx, yMm: cy, widthMm: 65, heightMm: 20
            )
        }

        canvas.blocks.append(block)
        selectedBlockIds = [block.id]
    }

    func duplicateSelection() {
        let toDup = canvas.blocks.filter { selectedBlockIds.contains($0.id) }
        guard !toDup.isEmpty else { return }
        recordUndoSnapshot()
        var newIds: Set<String> = []
        for var copy in toDup {
            copy.id = UUID().uuidString
            copy.name = "\(copy.name) Copy"
            copy.xMm = min(canvas.pageWidthMm - copy.widthMm, copy.xMm + 5)
            copy.yMm = min(canvas.pageHeightMm - copy.heightMm, copy.yMm + 5)
            copy.isLocked = false
            canvas.blocks.append(copy)
            newIds.insert(copy.id)
        }
        selectedBlockIds = newIds
    }

    func deleteOrHideSelection() {
        guard !selectedBlockIds.isEmpty else { return }
        recordUndoSnapshot()
        canvas.blocks.removeAll { selectedBlockIds.contains($0.id) }
        selectedBlockIds.removeAll()
    }

    func bringForward(_ id: String) {
        guard let idx = canvas.blocks.firstIndex(where: { $0.id == id }), idx < canvas.blocks.count - 1 else { return }
        recordUndoSnapshot()
        canvas.blocks.swapAt(idx, idx + 1)
    }

    func sendBackward(_ id: String) {
        guard let idx = canvas.blocks.firstIndex(where: { $0.id == id }), idx > 0 else { return }
        recordUndoSnapshot()
        canvas.blocks.swapAt(idx, idx - 1)
    }

    // MARK: - Universal Cross-Layout Copy & Paste (⌘C / ⌘V)

    private struct ClipboardPayload: Codable {
        let sourceLayoutId: String
        let blocks: [CanvasBlock]
    }

    private static let pasteboardType = NSPasteboard.PasteboardType("ch.minguely.chiffres.canvas-blocks")

    var canPasteBlocks: Bool {
        NSPasteboard.general.data(forType: Self.pasteboardType) != nil
    }

    func copySelection(sourceLayoutId: String) {
        let selected = canvas.blocks.filter { selectedBlockIds.contains($0.id) }
        guard !selected.isEmpty else { return }
        let payload = ClipboardPayload(sourceLayoutId: sourceLayoutId, blocks: selected)
        guard let data = try? JSONEncoder().encode(payload) else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setData(data, forType: Self.pasteboardType)
    }

    @discardableResult
    func pasteFromClipboard(targetLayoutId: String) -> Int {
        guard let data = NSPasteboard.general.data(forType: Self.pasteboardType),
              let payload = try? JSONDecoder().decode(ClipboardPayload.self, from: data),
              !payload.blocks.isEmpty
        else { return 0 }

        recordUndoSnapshot()
        let isSameLayout = (payload.sourceLayoutId == targetLayoutId)
        let offsetMm: Double = isSameLayout ? 5.0 : 0.0

        var newIds: Set<String> = []
        for var block in payload.blocks {
            block.id = UUID().uuidString
            block.xMm = min(max(0, block.xMm + offsetMm), max(0, canvas.pageWidthMm - 4))
            block.yMm = min(max(0, block.yMm + offsetMm), max(0, canvas.pageHeightMm - 4))
            block.isLocked = false
            block.isVisible = true
            canvas.blocks.append(block)
            newIds.insert(block.id)
        }
        selectedBlockIds = newIds
        return newIds.count
    }

    // MARK: - Pre-filled Rich Text Block Templates

    enum RichTextTemplateKind: String, CaseIterable, Identifiable {
        case empty
        case sender
        case recipient
        case dateLocation
        case documentTitle
        case pageCounter
        case voucherHero
        case voucherRecipient
        case voucherCode

        var id: String { rawValue }
    }

    func addRichTextTemplate(_ template: RichTextTemplateKind) {
        recordUndoSnapshot()
        let block: CanvasBlock
        switch template {
        case .empty:
            let runs = [RichTextRun(text: "Texte personnalisé")]
            block = CanvasBlock(
                kind: .customText, name: "Text Block",
                xMm: canvas.marginLeftMm, yMm: max(canvas.marginTopMm, canvas.pageHeightMm / 2 - 10),
                widthMm: 64, heightMm: 14,
                textConfig: CustomTextBlockConfig(textFR: "Texte personnalisé", useSingleText: true, runsFR: runs)
            )
        case .sender:
            let runs = [
                RichTextRun(text: "{sender.name}\n", isBold: true),
                RichTextRun(text: "{sender.street}\n{sender.zip} {sender.city}\n{sender.country}")
            ]
            block = CanvasBlock(
                kind: .customText, name: "Sender Address",
                xMm: canvas.marginLeftMm, yMm: canvas.marginTopMm, widthMm: 70, heightMm: 24,
                textConfig: CustomTextBlockConfig(textFR: RichTextTagResolver.plainText(from: runs), useSingleText: true, runsFR: runs)
            )
        case .recipient:
            let runs = [
                RichTextRun(text: "{client.organization}\n", isBold: true),
                RichTextRun(text: "{client.contact}\n{client.street}\n{client.zip} {client.city}\n{client.country}")
            ]
            block = CanvasBlock(
                kind: .customText, name: "Recipient Address",
                xMm: 118, yMm: 58, widthMm: 71, heightMm: 28,
                textConfig: CustomTextBlockConfig(textFR: RichTextTagResolver.plainText(from: runs), useSingleText: true, runsFR: runs)
            )
        case .dateLocation:
            let runs = [RichTextRun(text: "{document.cityDate}")]
            block = CanvasBlock(
                kind: .customText, name: "Date & Location",
                xMm: 118, yMm: canvas.marginTopMm, widthMm: 71, heightMm: 10,
                textConfig: CustomTextBlockConfig(textFR: "{document.cityDate}", useSingleText: true, runsFR: runs)
            )
        case .documentTitle:
            let runs = [
                RichTextRun(text: "{document.kind} {document.number}\n", isBold: true),
                RichTextRun(text: "{project.lead}")
            ]
            block = CanvasBlock(
                kind: .customText, name: "Document Title",
                xMm: canvas.marginLeftMm, yMm: 95, widthMm: canvas.contentWidthMm, heightMm: 18,
                textConfig: CustomTextBlockConfig(textFR: RichTextTagResolver.plainText(from: runs), useSingleText: true, runsFR: runs)
            )
        case .pageCounter:
            let runs = [RichTextRun(text: "Page {page} / {pages}")]
            block = CanvasBlock(
                kind: .customText, name: "Page Counter",
                xMm: canvas.pageWidthMm - canvas.marginRightMm - 44, yMm: canvas.pageHeightMm - 14,
                widthMm: 44, heightMm: 8,
                pageVisibility: .allPages,
                typography: BlockTypography(fontSizePt: 8, alignment: .trailing, textColorHex: canvas.defaultMutedColorHex),
                textConfig: CustomTextBlockConfig(textFR: "Page {page} / {pages}", useSingleText: true, runsFR: runs)
            )
        case .voucherHero:
            let runs = [
                RichTextRun(text: "{voucher.eyebrow}\n", fontSizePt: 10, colorHex: canvas.defaultMutedColorHex),
                RichTextRun(text: "{voucher.headline}", isBold: true, fontSizePt: 24)
            ]
            block = CanvasBlock(
                kind: .customText, name: "Voucher Hero",
                xMm: 60, yMm: 42, widthMm: 120, heightMm: 36,
                typography: BlockTypography(alignment: .trailing),
                textConfig: CustomTextBlockConfig(textFR: RichTextTagResolver.plainText(from: runs), useSingleText: true, runsFR: runs)
            )
        case .voucherRecipient:
            let runs = [
                RichTextRun(text: "Pour : "),
                RichTextRun(text: "{voucher.recipient}", isBold: true)
            ]
            block = CanvasBlock(
                kind: .customText, name: "Voucher Recipient",
                xMm: 20, yMm: 92, widthMm: 90, heightMm: 16,
                textConfig: CustomTextBlockConfig(textFR: RichTextTagResolver.plainText(from: runs), useSingleText: true, runsFR: runs)
            )
        case .voucherCode:
            let runs = [RichTextRun(text: "{voucher.code}\nValable jusqu'au {voucher.validUntil}")]
            block = CanvasBlock(
                kind: .customText, name: "Voucher Code",
                xMm: 110, yMm: 106, widthMm: 78, heightMm: 18,
                typography: BlockTypography(fontFamily: "Menlo", fontSizePt: 8, alignment: .trailing, textColorHex: canvas.defaultMutedColorHex),
                textConfig: CustomTextBlockConfig(textFR: RichTextTagResolver.plainText(from: runs), useSingleText: true, runsFR: runs)
            )
        }
        canvas.blocks.append(block)
        selectedBlockIds = [block.id]
    }

    private func clamp(_ v: Double, min minVal: Double, max maxVal: Double) -> Double {
        Swift.min(Swift.max(v, minVal), Swift.max(minVal, maxVal))
    }
}

private extension CGFloat {
    func roundedToStep(_ step: CGFloat) -> CGFloat {
        (self / step).rounded() * step
    }
}

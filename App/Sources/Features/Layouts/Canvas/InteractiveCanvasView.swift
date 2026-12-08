import SwiftUI
import AppKit
import ChiffresCore

/// Interactive WYSIWYG page canvas with mm rulers, optional snap grid, C5/C6 envelope window guide,
/// Keynote-style Swiss Vermilion smart alignment guides, 8-handle resizing, marquee selection, and multi-align bar.
struct InteractiveCanvasView: View {
    @Bindable var state: CanvasEditorState
    let previewData: CanvasPreviewData

    /// Canonical 1:1 PostScript point space (72 pt / 25.4 mm = 2.83464567 pt/mm).
    /// The entire sheet is laid out at 1:1 PDF points and uniformly scaled via `.scaleEffect(state.zoom)`
    /// so text line heights, wrapping, and vertical baselines NEVER shift across zoom levels.
    private let ptPerMm: CGFloat = 72.0 / 25.4
    private var scaledPxPerMm: CGFloat { ptPerMm * state.zoom }

    // Marquee selection & pinch-to-zoom state
    @State private var marqueeStart: CGPoint? = nil
    @State private var marqueeCurrent: CGPoint? = nil
    @State private var pinchBaseZoom: CGFloat? = nil
    @State private var isPinching: Bool = false
    @State private var lastViewportSize: CGSize = .zero

    var body: some View {
        let pageW_pt = CGFloat(state.canvas.pageWidthMm) * ptPerMm
        let pageH_pt = CGFloat(state.canvas.pageHeightMm) * ptPerMm
        let displayW = pageW_pt * state.zoom
        let displayH = pageH_pt * state.zoom
        let rulerThickness: CGFloat = state.showRulers ? 22 : 0

        GeometryReader { viewportGeo in
            ZStack(alignment: .bottom) {
                ScrollView([.horizontal, .vertical]) {
                    VStack(alignment: .leading, spacing: 0) {
                        if state.showRulers {
                            HStack(spacing: 0) {
                                Text("mm")
                                    .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(ChiffresTheme.inkTertiary)
                                    .frame(width: rulerThickness, height: rulerThickness)
                                    .background(ChiffresTheme.surface)
                                    .overlay(Rectangle().strokeBorder(ChiffresTheme.hairline, lineWidth: 0.5))

                                CanvasRulerView(
                                    orientation: .horizontal,
                                    lengthMm: state.canvas.pageWidthMm,
                                    pxPerMm: scaledPxPerMm,
                                    highlightRangeMm: selectedSpanX
                                )
                                .frame(width: displayW, height: rulerThickness)
                            }
                        }

                        HStack(alignment: .top, spacing: 0) {
                            if state.showRulers {
                                CanvasRulerView(
                                    orientation: .vertical,
                                    lengthMm: state.canvas.pageHeightMm,
                                    pxPerMm: scaledPxPerMm,
                                    highlightRangeMm: selectedSpanY
                                )
                                .frame(width: rulerThickness, height: displayH)
                            }

                            // 1:1 PostScript point sheet with uniform scaleEffect -> zero font/line-height drift!
                            pageSheet(pageW: pageW_pt, pageH: pageH_pt)
                                .frame(width: pageW_pt, height: pageH_pt, alignment: .topLeading)
                                .scaleEffect(state.zoom, anchor: .topLeading)
                                .frame(width: displayW, height: displayH, alignment: .topLeading)
                                .shadow(color: .black.opacity(0.11), radius: 14, x: 0, y: 5)
                        }
                    }
                    .padding(28)
                    .frame(
                        minWidth: max(viewportGeo.size.width, displayW + rulerThickness + 56),
                        minHeight: max(viewportGeo.size.height, displayH + rulerThickness + 56),
                        alignment: .center
                    )
                }
                .background(ChiffresTheme.canvas)
                .simultaneousGesture(
                    MagnifyGesture()
                        .onChanged { value in
                            if pinchBaseZoom == nil {
                                pinchBaseZoom = state.zoom
                                isPinching = true
                            }
                            if let base = pinchBaseZoom {
                                state.setZoom(base * value.magnification)
                            }
                        }
                        .onEnded { _ in
                            pinchBaseZoom = nil
                            isPinching = false
                        }
                )

                // Floating bottom pills: Pinch Zoom Readout / Live Geometry Readout / Multi-Selection Align Bar
                VStack(spacing: 8) {
                    if isPinching {
                        Text("\(Int((state.zoom * 100).rounded()))%")
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.black.opacity(0.84), in: Capsule())
                            .transition(.opacity)
                    } else if let badge = state.liveGeometryBadge {
                        Text(badge)
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.black.opacity(0.84), in: Capsule())
                            .transition(.opacity)
                    }

                    if state.selectedBlockIds.count >= 2 {
                        multiAlignToolbar
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .padding(.bottom, 14)
            }
            .onAppear {
                lastViewportSize = viewportGeo.size
                if state.needsAutoFit {
                    state.fitToViewport(viewportGeo.size, basePxPerMm: ptPerMm)
                }
            }
            .onChange(of: viewportGeo.size) { _, newSize in
                lastViewportSize = newSize
                if state.needsAutoFit {
                    state.fitToViewport(newSize, basePxPerMm: ptPerMm)
                }
            }
            .onChange(of: state.needsAutoFit) { _, shouldFit in
                if shouldFit {
                    state.fitToViewport(lastViewportSize, basePxPerMm: ptPerMm)
                }
            }
        }
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.leftArrow) { handleArrow(dx: -1, dy: 0) }
        .onKeyPress(.rightArrow) { handleArrow(dx: 1, dy: 0) }
        .onKeyPress(.upArrow) { handleArrow(dx: 0, dy: -1) }
        .onKeyPress(.downArrow) { handleArrow(dx: 0, dy: 1) }
        .onKeyPress(.delete) {
            state.deleteOrHideSelection()
            return .handled
        }
        .onKeyPress(.escape) {
            state.clearSelection()
            return .handled
        }
    }

    private func handleArrow(dx: Double, dy: Double) -> KeyPress.Result {
        guard !state.selectedBlockIds.isEmpty else { return .ignored }
        let step: Double = NSEvent.modifierFlags.contains(.shift) ? 5.0 : 0.5
        state.nudgeSelection(dxMm: dx * step, dyMm: dy * step)
        return .handled
    }

    // MARK: - Paper Sheet

    @ViewBuilder
    private func pageSheet(pageW: CGFloat, pageH: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            // 1. Page background
            Color.fromHex(state.canvas.pageBackgroundColorHex)

            // 2. Voucher / Card Surface (when configured)
            if let cardBg = state.canvas.cardBackgroundColorHex {
                voucherCardSurface(pageW: pageW, pageH: pageH, cardBgHex: cardBg)
            } else if let bgRel = state.canvas.backgroundImageRelPath,
                      let data = previewData.assetLoader(bgRel),
                      let img = CanvasBlockPreviewView.nsImage(from: data) {
                Image(nsImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(width: pageW, height: pageH)
                    .clipped()
                    .opacity(state.canvas.backgroundImageOpacity)
            }

            // 3. Optional Grid
            if state.showGrid {
                gridOverlay(pageW: pageW, pageH: pageH)
            }

            // 4. Optional Page Margin Guides
            if state.showMargins {
                let mL = CGFloat(state.canvas.marginLeftMm) * ptPerMm
                let mR = CGFloat(state.canvas.marginRightMm) * ptPerMm
                let mT = CGFloat(state.canvas.marginTopMm) * ptPerMm
                let mB = CGFloat(state.canvas.marginBottomMm) * ptPerMm
                Rectangle()
                    .strokeBorder(Color.secondary.opacity(0.28), style: StrokeStyle(lineWidth: 0.75, dash: [4, 4]))
                    .frame(width: max(1, pageW - mL - mR), height: max(1, pageH - mT - mB))
                    .offset(x: mL, y: mT)
                    .allowsHitTesting(false)
            }

            // 5. Optional Swiss C5/C6 Window Envelope Guide
            if let envRect = state.envelopeGuide.rectMm {
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(ChiffresTheme.vermilion.opacity(0.06))
                        .overlay(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .strokeBorder(ChiffresTheme.vermilion.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [5, 3]))
                        )
                    Text(state.envelopeGuide.rawValue)
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(ChiffresTheme.vermilion)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.white.opacity(0.85), in: Capsule())
                        .padding(4)
                }
                .frame(width: envRect.width * ptPerMm, height: envRect.height * ptPerMm)
                .offset(x: envRect.minX * ptPerMm, y: envRect.minY * ptPerMm)
                .allowsHitTesting(false)
            }

            // 6. Empty-canvas tap & marquee drag background
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { state.clearSelection() }
                .gesture(
                    DragGesture(minimumDistance: 6, coordinateSpace: .named("canvasSheet"))
                        .onChanged { value in
                            if marqueeStart == nil { marqueeStart = value.startLocation }
                            marqueeCurrent = value.location
                        }
                        .onEnded { value in
                            if let start = marqueeStart {
                                let rect = CGRect(
                                    x: min(start.x, value.location.x),
                                    y: min(start.y, value.location.y),
                                    width: abs(value.location.x - start.x),
                                    height: abs(value.location.y - start.y)
                                )
                                selectBlocksIntersecting(pxRect: rect)
                            }
                            marqueeStart = nil
                            marqueeCurrent = nil
                        }
                )

            // 7. Blocks in z-order (1:1 PostScript point space)
            ForEach(state.canvas.blocks) { block in
                if block.isVisible {
                    CanvasInteractiveBlockView(
                        block: block,
                        state: state,
                        pxPerMm: ptPerMm,
                        previewData: previewData
                    )
                }
            }

            // 8. Marquee Selection Box
            if let s = marqueeStart, let c = marqueeCurrent {
                let r = CGRect(x: min(s.x, c.x), y: min(s.y, c.y), width: abs(c.x - s.x), height: abs(c.y - s.y))
                Rectangle()
                    .fill(ChiffresTheme.vermilion.opacity(0.08))
                    .overlay(Rectangle().strokeBorder(ChiffresTheme.vermilion, lineWidth: 1))
                    .frame(width: r.width, height: r.height)
                    .offset(x: r.minX, y: r.minY)
                    .allowsHitTesting(false)
            }

            // 9. Smart Alignment Guides (Swiss Vermilion)
            SmartGuideOverlayView(guides: state.activeGuides, pxPerMm: ptPerMm)
                .allowsHitTesting(false)
        }
        .coordinateSpace(name: "canvasSheet")
        .clipped()
    }

    @ViewBuilder
    private func voucherCardSurface(pageW: CGFloat, pageH: CGFloat, cardBgHex: String) -> some View {
        let insetMm = state.canvas.cardInsetMm ?? 0
        let cardFrame: CGRect = {
            if pageH > pageW * 1.15 {
                let m = max(CGFloat(insetMm) * ptPerMm, 12 * ptPerMm)
                let cw = max(100, pageW - m * 2)
                let ch = min(pageH - m * 2, cw / 1.65)
                return CGRect(x: (pageW - cw) / 2, y: (pageH - ch) / 2, width: cw, height: ch)
            } else {
                let m = CGFloat(max(0, insetMm)) * ptPerMm
                return CGRect(x: m, y: m, width: max(20, pageW - m * 2), height: max(20, pageH - m * 2))
            }
        }()
        let cornerR = CGFloat(state.canvas.cardCornerRadiusMm ?? 0) * ptPerMm
        let accent = Color.fromHex(state.canvas.defaultAccentColorHex)

        ZStack {
            RoundedRectangle(cornerRadius: cornerR, style: .continuous)
                .fill(Color.fromHex(cardBgHex))

            if let bgRel = state.canvas.backgroundImageRelPath,
               let data = previewData.assetLoader(bgRel),
               let img = CanvasBlockPreviewView.nsImage(from: data) {
                Image(nsImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(width: cardFrame.width, height: cardFrame.height)
                    .opacity(state.canvas.backgroundImageOpacity)
            }

            if state.canvas.showAmbientCircles {
                Canvas { ctx, size in
                    let r1 = max(size.width, size.height) * 0.42
                    ctx.fill(Path(ellipseIn: CGRect(x: size.width - r1 * 0.72, y: -r1 * 0.22, width: r1, height: r1)), with: .color(accent.opacity(0.18)))
                    let r2 = max(size.width, size.height) * 0.30
                    ctx.fill(Path(ellipseIn: CGRect(x: -r2 * 0.35, y: size.height - r2 * 0.65, width: r2, height: r2)), with: .color(accent.opacity(0.12)))
                }
            }

            if let bStyle = state.canvas.decorativeBorderStyle, bStyle != .none {
                let inset = 4 * ptPerMm
                switch bStyle {
                case .none: EmptyView()
                case .thinFrame:
                    RoundedRectangle(cornerRadius: max(0, cornerR - 4), style: .continuous)
                        .strokeBorder(accent.opacity(0.65), lineWidth: 1)
                        .padding(inset)
                case .doubleFrame:
                    ZStack {
                        RoundedRectangle(cornerRadius: max(0, cornerR - 4), style: .continuous)
                            .strokeBorder(accent.opacity(0.65), lineWidth: 1)
                            .padding(inset)
                        RoundedRectangle(cornerRadius: max(0, cornerR - 6), style: .continuous)
                            .strokeBorder(accent.opacity(0.55), lineWidth: 0.75)
                            .padding(inset + 3.5)
                    }
                case .accentBarTop:
                    VStack { Rectangle().fill(accent).frame(height: 6); Spacer() }
                case .accentBarLeft:
                    HStack { Rectangle().fill(accent).frame(width: 8); Spacer() }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerR, style: .continuous))
        .frame(width: cardFrame.width, height: cardFrame.height)
        .offset(x: cardFrame.minX, y: cardFrame.minY)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func gridOverlay(pageW: CGFloat, pageH: CGFloat) -> some View {
        let stepPx = CGFloat(max(2, state.gridStepMm)) * ptPerMm
        Canvas { ctx, size in
            var path = Path()
            var x: CGFloat = stepPx
            while x < size.width {
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
                x += stepPx
            }
            var y: CGFloat = stepPx
            while y < size.height {
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
                y += stepPx
            }
            ctx.stroke(path, with: .color(.secondary.opacity(0.14)), lineWidth: 0.5)
        }
        .frame(width: pageW, height: pageH)
        .allowsHitTesting(false)
    }

    private func selectBlocksIntersecting(pxRect: CGRect) {
        var hits: Set<String> = []
        for b in state.canvas.blocks where b.isVisible {
            let bRect = CGRect(
                x: CGFloat(b.xMm) * ptPerMm,
                y: CGFloat(b.yMm) * ptPerMm,
                width: CGFloat(b.widthMm) * ptPerMm,
                height: CGFloat(b.heightMm) * ptPerMm
            )
            if bRect.intersects(pxRect) {
                hits.insert(b.id)
            }
        }
        state.selectedBlockIds = hits
    }

    private var selectedSpanX: ClosedRange<Double>? {
        let blocks = state.selectedBlocks
        guard let lo = blocks.map(\.xMm).min(), let hi = blocks.map(\.maxXMm).max() else { return nil }
        return lo...hi
    }

    private var selectedSpanY: ClosedRange<Double>? {
        let blocks = state.selectedBlocks
        guard let lo = blocks.map(\.yMm).min(), let hi = blocks.map(\.maxYMm).max() else { return nil }
        return lo...hi
    }

    // MARK: - Floating Multi-Align Toolbar

    private var multiAlignToolbar: some View {
        HStack(spacing: 4) {
            Text("\(state.selectedBlockIds.count) selected")
                .font(.caption.weight(.semibold))
                .foregroundStyle(ChiffresTheme.inkSecondary)
                .padding(.trailing, 4)

            alignBtn("align.horizontal.left", help: "Align Left") { state.alignSelection(.left) }
            alignBtn("align.horizontal.center", help: "Align Horizontal Center") { state.alignSelection(.centerH) }
            alignBtn("align.horizontal.right", help: "Align Right") { state.alignSelection(.right) }
            Divider().frame(height: 14)
            alignBtn("align.vertical.top", help: "Align Top") { state.alignSelection(.top) }
            alignBtn("align.vertical.center", help: "Align Vertical Center") { state.alignSelection(.centerV) }
            alignBtn("align.vertical.bottom", help: "Align Bottom") { state.alignSelection(.bottom) }

            if state.selectedBlockIds.count >= 3 {
                Divider().frame(height: 14)
                alignBtn("distribute.horizontal", help: "Distribute Horizontally") { state.distributeSelection(horizontal: true) }
                alignBtn("distribute.vertical", help: "Distribute Vertically") { state.distributeSelection(horizontal: false) }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(ChiffresTheme.surface, in: Capsule())
        .overlay(Capsule().strokeBorder(ChiffresTheme.hairline, lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 8, x: 0, y: 3)
    }

    private func alignBtn(_ icon: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12))
                .frame(width: 24, height: 22)
        }
        .buttonStyle(.chiffresGhost)
        .help(help)
    }
}

// MARK: - Interactive Draggable & 8-Handle Resizable Block

private struct CanvasInteractiveBlockView: View {
    let block: CanvasBlock
    @Bindable var state: CanvasEditorState
    let pxPerMm: CGFloat
    let previewData: CanvasPreviewData

    @State private var isHovered = false
    @State private var dragStartPositions: [String: (x: Double, y: Double)] = [:]
    @State private var resizeStartFrame: (x: Double, y: Double, w: Double, h: Double)? = nil

    private var isSelected: Bool { state.selectedBlockIds.contains(block.id) }

    var body: some View {
        let w = max(6, CGFloat(block.widthMm) * pxPerMm)
        let h = max(6, CGFloat(block.heightMm) * pxPerMm)
        let x = CGFloat(block.xMm) * pxPerMm
        let y = CGFloat(block.yMm) * pxPerMm

        ZStack(alignment: .topLeading) {
            CanvasBlockPreviewView(block: block, canvas: state.canvas, pxPerMm: pxPerMm, previewData: previewData)
                .frame(width: w, height: h)
                .contentShape(Rectangle())
                .overlay {
                    if isSelected {
                        Rectangle()
                            .strokeBorder(ChiffresTheme.vermilion, lineWidth: 1.5)
                    } else if isHovered {
                        Rectangle()
                            .strokeBorder(ChiffresTheme.inkTertiary.opacity(0.65), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                    }
                }
                .overlay(alignment: .topLeading) {
                    if isSelected || isHovered {
                        HStack(spacing: 3) {
                            if block.isLocked {
                                Image(systemName: "lock.fill").font(.system(size: 7))
                            }
                            Text(block.name)
                                .font(.system(size: 8.5, weight: .semibold))
                        }
                        .foregroundStyle(isSelected ? .white : ChiffresTheme.inkPrimary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(isSelected ? ChiffresTheme.vermilion : ChiffresTheme.surface.opacity(0.92), in: Capsule())
                        .offset(y: -15)
                        .allowsHitTesting(false)
                    }
                }
                .onHover { isHovered = $0 }
                .onTapGesture {
                    let additive = NSEvent.modifierFlags.contains(.shift)
                    state.select(block.id, additive: additive)
                }
                .gesture(moveGesture)

            // 8 Resize Handles (single selection & unlocked)
            if isSelected && state.selectedBlockIds.count == 1 && !block.isLocked {
                resizeHandles(w: w, h: h)
            }
        }
        .offset(x: x, y: y)
    }

    private var moveGesture: some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named("canvasSheet"))
            .onChanged { value in
                guard !block.isLocked else { return }
                if dragStartPositions.isEmpty {
                    let isOption = NSEvent.modifierFlags.contains(.option)
                    if !isSelected {
                        state.select(block.id, additive: NSEvent.modifierFlags.contains(.shift))
                    }
                    if isOption {
                        state.duplicateSelection()
                    } else {
                        state.recordUndoSnapshot()
                    }
                    for b in state.selectedBlocks where !b.isLocked {
                        dragStartPositions[b.id] = (b.xMm, b.yMm)
                    }
                }

                let dxMm = Double(value.translation.width / pxPerMm)
                let dyMm = Double(value.translation.height / pxPerMm)

                guard let anchorStart = dragStartPositions[block.id] else { return }
                let snap = SmartGuideEngine.snapMove(
                    proposedX: anchorStart.x + dxMm,
                    proposedY: anchorStart.y + dyMm,
                    widthMm: block.widthMm,
                    heightMm: block.heightMm,
                    movingIds: state.selectedBlockIds,
                    canvas: state.canvas,
                    snapEnabled: state.snapEnabled && !NSEvent.modifierFlags.contains(.command),
                    gridEnabled: state.showGrid,
                    gridStepMm: state.gridStepMm
                )

                let snappedDx = snap.xMm - anchorStart.x
                let snappedDy = snap.yMm - anchorStart.y

                for idx in state.canvas.blocks.indices {
                    let id = state.canvas.blocks[idx].id
                    guard let start = dragStartPositions[id] else { continue }
                    state.canvas.blocks[idx].xMm = max(0, min(state.canvas.pageWidthMm - 4, start.x + snappedDx))
                    state.canvas.blocks[idx].yMm = max(0, min(state.canvas.pageHeightMm - 4, start.y + snappedDy))
                }

                state.activeGuides = snap.guides
                state.liveGeometryBadge = String(format: "X %.1f  Y %.1f  •  %.1f × %.1f mm", snap.xMm, snap.yMm, block.widthMm, block.heightMm)
            }
            .onEnded { _ in
                dragStartPositions.removeAll()
                state.activeGuides = []
                state.liveGeometryBadge = nil
            }
    }

    private enum HandleCorner: CaseIterable {
        case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left
    }

    @ViewBuilder
    private func resizeHandles(w: CGFloat, h: CGFloat) -> some View {
        ForEach(HandleCorner.allCases, id: \.self) { corner in
            let pos = handlePoint(corner, w: w, h: h)
            Circle()
                .fill(Color.white)
                .overlay(Circle().strokeBorder(ChiffresTheme.vermilion, lineWidth: 1.5))
                .frame(width: 8, height: 8)
                .position(pos)
                .gesture(resizeGesture(for: corner))
        }
    }

    private func handlePoint(_ corner: HandleCorner, w: CGFloat, h: CGFloat) -> CGPoint {
        switch corner {
        case .topLeft: CGPoint(x: 0, y: 0)
        case .top: CGPoint(x: w / 2, y: 0)
        case .topRight: CGPoint(x: w, y: 0)
        case .right: CGPoint(x: w, y: h / 2)
        case .bottomRight: CGPoint(x: w, y: h)
        case .bottom: CGPoint(x: w / 2, y: h)
        case .bottomLeft: CGPoint(x: 0, y: h)
        case .left: CGPoint(x: 0, y: h / 2)
        }
    }

    private func resizeGesture(for corner: HandleCorner) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named("canvasSheet"))
            .onChanged { value in
                if resizeStartFrame == nil {
                    state.recordUndoSnapshot()
                    resizeStartFrame = (block.xMm, block.yMm, block.widthMm, block.heightMm)
                }
                guard let start = resizeStartFrame,
                      let idx = state.canvas.blocks.firstIndex(where: { $0.id == block.id })
                else { return }

                let dx = Double(value.translation.width / pxPerMm)
                let dy = Double(value.translation.height / pxPerMm)
                let minSize: Double = 4.0

                var nx = start.x, ny = start.y, nw = start.w, nh = start.h

                switch corner {
                case .topLeft:
                    nx = min(start.x + start.w - minSize, max(0, start.x + dx))
                    ny = min(start.y + start.h - minSize, max(0, start.y + dy))
                    nw = start.w - (nx - start.x)
                    nh = start.h - (ny - start.y)
                case .top:
                    ny = min(start.y + start.h - minSize, max(0, start.y + dy))
                    nh = start.h - (ny - start.y)
                case .topRight:
                    ny = min(start.y + start.h - minSize, max(0, start.y + dy))
                    nw = max(minSize, min(state.canvas.pageWidthMm - start.x, start.w + dx))
                    nh = start.h - (ny - start.y)
                case .right:
                    nw = max(minSize, min(state.canvas.pageWidthMm - start.x, start.w + dx))
                case .bottomRight:
                    nw = max(minSize, min(state.canvas.pageWidthMm - start.x, start.w + dx))
                    nh = max(minSize, min(state.canvas.pageHeightMm - start.y, start.h + dy))
                case .bottom:
                    nh = max(minSize, min(state.canvas.pageHeightMm - start.y, start.h + dy))
                case .bottomLeft:
                    nx = min(start.x + start.w - minSize, max(0, start.x + dx))
                    nw = start.w - (nx - start.x)
                    nh = max(minSize, min(state.canvas.pageHeightMm - start.y, start.h + dy))
                case .left:
                    nx = min(start.x + start.w - minSize, max(0, start.x + dx))
                    nw = start.w - (nx - start.x)
                }

                // Round to 0.5 mm precision
                state.canvas.blocks[idx].xMm = (nx * 2).rounded() / 2
                state.canvas.blocks[idx].yMm = (ny * 2).rounded() / 2
                state.canvas.blocks[idx].widthMm = (nw * 2).rounded() / 2
                state.canvas.blocks[idx].heightMm = (nh * 2).rounded() / 2
                state.liveGeometryBadge = String(
                    format: "X %.1f  Y %.1f  •  %.1f × %.1f mm",
                    state.canvas.blocks[idx].xMm,
                    state.canvas.blocks[idx].yMm,
                    state.canvas.blocks[idx].widthMm,
                    state.canvas.blocks[idx].heightMm
                )
            }
            .onEnded { _ in
                resizeStartFrame = nil
                state.liveGeometryBadge = nil
            }
    }
}

// MARK: - Smart Alignment Guides Overlay (Swiss Vermilion)

private struct SmartGuideOverlayView: View {
    let guides: [SmartGuide]
    let pxPerMm: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            Canvas { ctx, _ in
                for guide in guides {
                    switch guide.kind {
                    case .verticalLine(let xMm, let startYMm, let endYMm):
                        var p = Path()
                        p.move(to: CGPoint(x: CGFloat(xMm) * pxPerMm, y: CGFloat(startYMm) * pxPerMm))
                        p.addLine(to: CGPoint(x: CGFloat(xMm) * pxPerMm, y: CGFloat(endYMm) * pxPerMm))
                        ctx.stroke(p, with: .color(ChiffresTheme.vermilion), lineWidth: 1)

                    case .horizontalLine(let yMm, let startXMm, let endXMm):
                        var p = Path()
                        p.move(to: CGPoint(x: CGFloat(startXMm) * pxPerMm, y: CGFloat(yMm) * pxPerMm))
                        p.addLine(to: CGPoint(x: CGFloat(endXMm) * pxPerMm, y: CGFloat(yMm) * pxPerMm))
                        ctx.stroke(p, with: .color(ChiffresTheme.vermilion), lineWidth: 1)

                    case .verticalGap(let xMm, let fromYMm, let toYMm, _):
                        var p = Path()
                        let x = CGFloat(xMm) * pxPerMm
                        p.move(to: CGPoint(x: x, y: CGFloat(fromYMm) * pxPerMm))
                        p.addLine(to: CGPoint(x: x, y: CGFloat(toYMm) * pxPerMm))
                        ctx.stroke(p, with: .color(ChiffresTheme.vermilion), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))

                    case .horizontalGap(let yMm, let fromXMm, let toXMm, _):
                        var p = Path()
                        let y = CGFloat(yMm) * pxPerMm
                        p.move(to: CGPoint(x: CGFloat(fromXMm) * pxPerMm, y: y))
                        p.addLine(to: CGPoint(x: CGFloat(toXMm) * pxPerMm, y: y))
                        ctx.stroke(p, with: .color(ChiffresTheme.vermilion), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                    }
                }
            }

            // Equal-spacing distance badges
            ForEach(guides) { guide in
                if case .verticalGap(let xMm, let fromYMm, let toYMm, let gapMm) = guide.kind {
                    Text(String(format: "%.1f mm", gapMm))
                        .font(.system(size: 8.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(ChiffresTheme.vermilion, in: Capsule())
                        .position(x: CGFloat(xMm) * pxPerMm + 22, y: CGFloat((fromYMm + toYMm) / 2.0) * pxPerMm)
                }
            }
        }
    }
}

// MARK: - Precision Millimeter Ruler

private struct CanvasRulerView: View {
    enum Orientation { case horizontal, vertical }
    let orientation: Orientation
    let lengthMm: Double
    let pxPerMm: CGFloat
    let highlightRangeMm: ClosedRange<Double>?

    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(ChiffresTheme.surface))

            // Highlight selected span in subtle Swiss Vermilion
            if let range = highlightRangeMm {
                let lo = CGFloat(range.lowerBound) * pxPerMm
                let span = max(1, CGFloat(range.upperBound - range.lowerBound) * pxPerMm)
                let rect = orientation == .horizontal
                    ? CGRect(x: lo, y: 0, width: span, height: size.height)
                    : CGRect(x: 0, y: lo, width: size.width, height: span)
                ctx.fill(Path(rect), with: .color(ChiffresTheme.vermilion.opacity(0.14)))
            }

            let stepMm = pxPerMm < 1.8 ? 10 : 5
            var mmVal = 0
            while Double(mmVal) <= lengthMm {
                let pos = CGFloat(mmVal) * pxPerMm
                let isMajor = mmVal % 20 == 0
                let isMid = mmVal % 10 == 0
                let tickLen: CGFloat = isMajor ? 9 : (isMid ? 6 : 3.5)

                var p = Path()
                if orientation == .horizontal {
                    p.move(to: CGPoint(x: pos, y: size.height - tickLen))
                    p.addLine(to: CGPoint(x: pos, y: size.height))
                } else {
                    p.move(to: CGPoint(x: size.width - tickLen, y: pos))
                    p.addLine(to: CGPoint(x: size.width, y: pos))
                }
                ctx.stroke(p, with: .color(ChiffresTheme.inkTertiary.opacity(isMajor ? 0.7 : 0.4)), lineWidth: 0.6)

                if isMajor && mmVal > 0 {
                    let label = Text("\(mmVal)")
                        .font(.system(size: 8, weight: .regular, design: .monospaced))
                        .foregroundColor(ChiffresTheme.inkTertiary)
                    if orientation == .horizontal {
                        ctx.draw(label, at: CGPoint(x: pos + 2, y: 6), anchor: .topLeading)
                    } else {
                        ctx.draw(label, at: CGPoint(x: 2, y: pos + 2), anchor: .topLeading)
                    }
                }
                mmVal += stepMm
            }

            // Bottom/Right hairline
            var edge = Path()
            if orientation == .horizontal {
                edge.move(to: CGPoint(x: 0, y: size.height - 0.5))
                edge.addLine(to: CGPoint(x: size.width, y: size.height - 0.5))
            } else {
                edge.move(to: CGPoint(x: size.width - 0.5, y: 0))
                edge.addLine(to: CGPoint(x: size.width - 0.5, y: size.height))
            }
            ctx.stroke(edge, with: .color(ChiffresTheme.hairline), lineWidth: 0.75)
        }
    }
}

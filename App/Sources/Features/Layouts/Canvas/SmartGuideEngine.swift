import Foundation
import ChiffresCore

/// A visual smart alignment guide rendered in Swiss Vermilion on the interactive canvas.
struct SmartGuide: Identifiable, Hashable {
    enum Kind: Hashable {
        case verticalLine(xMm: Double, startYMm: Double, endYMm: Double)
        case horizontalLine(yMm: Double, startXMm: Double, endXMm: Double)
        case horizontalGap(yMm: Double, fromXMm: Double, toXMm: Double, gapMm: Double)
        case verticalGap(xMm: Double, fromYMm: Double, toYMm: Double, gapMm: Double)
    }

    let id: String
    let kind: Kind
}

struct SnapResult {
    var xMm: Double
    var yMm: Double
    var guides: [SmartGuide]
}

/// Keynote/Figma-style magnetic alignment solver (edges, centers, margins, grid, equal spacing).
enum SmartGuideEngine {
    static let snapThresholdMm: Double = 1.6

    static func snapMove(
        proposedX: Double,
        proposedY: Double,
        widthMm: Double,
        heightMm: Double,
        movingIds: Set<String>,
        canvas: LayoutCanvas,
        snapEnabled: Bool,
        gridEnabled: Bool,
        gridStepMm: Double
    ) -> SnapResult {
        guard snapEnabled else {
            return SnapResult(xMm: proposedX, yMm: proposedY, guides: [])
        }

        let others = canvas.blocks.filter { $0.isVisible && !movingIds.contains($0.id) }
        var guides: [SmartGuide] = []

        // Build vertical X snap targets (page edges, margins, center, and other blocks)
        var xTargets: [(value: Double, startY: Double, endY: Double)] = [
            (0, 0, canvas.pageHeightMm),
            (canvas.marginLeftMm, 0, canvas.pageHeightMm),
            (canvas.pageWidthMm / 2.0, 0, canvas.pageHeightMm),
            (canvas.pageWidthMm - canvas.marginRightMm, 0, canvas.pageHeightMm),
            (canvas.pageWidthMm, 0, canvas.pageHeightMm)
        ]
        for b in others {
            xTargets.append((b.xMm, min(proposedY, b.yMm), max(proposedY + heightMm, b.maxYMm)))
            xTargets.append((b.midXMm, min(proposedY, b.yMm), max(proposedY + heightMm, b.maxYMm)))
            xTargets.append((b.maxXMm, min(proposedY, b.yMm), max(proposedY + heightMm, b.maxYMm)))
        }

        // Build horizontal Y snap targets
        var yTargets: [(value: Double, startX: Double, endX: Double)] = [
            (0, 0, canvas.pageWidthMm),
            (canvas.marginTopMm, 0, canvas.pageWidthMm),
            (canvas.pageHeightMm / 2.0, 0, canvas.pageWidthMm),
            (canvas.pageHeightMm - canvas.marginBottomMm, 0, canvas.pageWidthMm),
            (canvas.pageHeightMm, 0, canvas.pageWidthMm)
        ]
        for b in others {
            yTargets.append((b.yMm, min(proposedX, b.xMm), max(proposedX + widthMm, b.maxXMm)))
            yTargets.append((b.midYMm, min(proposedX, b.xMm), max(proposedX + widthMm, b.maxXMm)))
            yTargets.append((b.maxYMm, min(proposedX, b.xMm), max(proposedX + widthMm, b.maxXMm)))
        }

        // Evaluate X candidates (left, mid, right of moving block)
        var bestX = proposedX
        var bestXDist = snapThresholdMm
        var matchedXGuide: SmartGuide?

        let xOffsets: [Double] = [0, widthMm / 2.0, widthMm]
        for offset in xOffsets {
            let edge = proposedX + offset
            for target in xTargets {
                let d = abs(edge - target.value)
                if d < bestXDist {
                    bestXDist = d
                    bestX = target.value - offset
                    matchedXGuide = SmartGuide(
                        id: "v-\(Int(target.value * 10))",
                        kind: .verticalLine(xMm: target.value, startYMm: target.startY, endYMm: target.endY)
                    )
                }
            }
        }

        if let g = matchedXGuide {
            guides.append(g)
        } else if gridEnabled && gridStepMm > 0.5 {
            let snapped = (proposedX / gridStepMm).rounded() * gridStepMm
            if abs(snapped - proposedX) < snapThresholdMm {
                bestX = snapped
            }
        }

        // Evaluate Y candidates (top, mid, bottom of moving block)
        var bestY = proposedY
        var bestYDist = snapThresholdMm
        var matchedYGuide: SmartGuide?

        let yOffsets: [Double] = [0, heightMm / 2.0, heightMm]
        for offset in yOffsets {
            let edge = proposedY + offset
            for target in yTargets {
                let d = abs(edge - target.value)
                if d < bestYDist {
                    bestYDist = d
                    bestY = target.value - offset
                    matchedYGuide = SmartGuide(
                        id: "h-\(Int(target.value * 10))",
                        kind: .horizontalLine(yMm: target.value, startXMm: target.startX, endXMm: target.endX)
                    )
                }
            }
        }

        if let g = matchedYGuide {
            guides.append(g)
        } else if gridEnabled && gridStepMm > 0.5 {
            let snapped = (proposedY / gridStepMm).rounded() * gridStepMm
            if abs(snapped - proposedY) < snapThresholdMm {
                bestY = snapped
            }
        }

        // Equal vertical spacing detection (if moving block sits cleanly between an upper and lower block)
        let overlappingHorizontally = others.filter { $0.xMm < bestX + widthMm && $0.maxXMm > bestX }
        let above = overlappingHorizontally.filter { $0.maxYMm <= bestY }.max(by: { $0.maxYMm < $1.maxYMm })
        let below = overlappingHorizontally.filter { $0.yMm >= bestY + heightMm }.min(by: { $0.yMm < $1.yMm })
        if let a = above, let b = below {
            let gapTop = bestY - a.maxYMm
            let gapBot = b.yMm - (bestY + heightMm)
            if abs(gapTop - gapBot) < snapThresholdMm && gapTop > 1 {
                let equalGap = (b.yMm - a.maxYMm - heightMm) / 2.0
                bestY = a.maxYMm + equalGap
                let midX = bestX + widthMm / 2.0
                guides.append(SmartGuide(id: "vg-top", kind: .verticalGap(xMm: midX, fromYMm: a.maxYMm, toYMm: bestY, gapMm: equalGap)))
                guides.append(SmartGuide(id: "vg-bot", kind: .verticalGap(xMm: midX, fromYMm: bestY + heightMm, toYMm: b.yMm, gapMm: equalGap)))
            }
        }

        return SnapResult(
            xMm: (bestX * 2).rounded() / 2.0,
            yMm: (bestY * 2).rounded() / 2.0,
            guides: guides
        )
    }
}

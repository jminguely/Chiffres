import Foundation

// MARK: - Computed Line Item & Document Totals

public struct ComputedLineItem: Sendable, Hashable, Identifiable {
    public var id: String { item.id }
    public let item: DocumentItem
    public let children: [ComputedLineItem]
    /// Computed effective quantity (for groups, sum of child quantities).
    public let effectiveQuantity: Decimal
    public let effectiveUnit: String
    public let effectiveDurationSeconds: Int?
    public let effectiveUnitPrice: Decimal
    /// Computed monetary value for this row (net line total, group total, subtotal value, or dynamic adjustment).
    public let amount: Decimal
    /// Whether this item displays an amount column in PDFs/tables.
    public let showsAmount: Bool

    public init(
        item: DocumentItem,
        children: [ComputedLineItem] = [],
        effectiveQuantity: Decimal = 0,
        effectiveUnit: String = "",
        effectiveDurationSeconds: Int? = nil,
        effectiveUnitPrice: Decimal = 0,
        amount: Decimal = 0,
        showsAmount: Bool = true
    ) {
        self.item = item
        self.children = children
        self.effectiveQuantity = effectiveQuantity
        self.effectiveUnit = effectiveUnit
        self.effectiveDurationSeconds = effectiveDurationSeconds
        self.effectiveUnitPrice = effectiveUnitPrice
        self.amount = amount
        self.showsAmount = showsAmount
    }
}

public struct DocumentCalculation: Sendable, Hashable {
    public let topLevelLines: [ComputedLineItem]
    public let lineAmountsById: [String: Decimal]
    public let subtotalBeforeDocDiscount: Decimal
    public let documentDiscountAmount: Decimal
    public let netTotal: Decimal
    public let vatAmount: Decimal
    public let grandTotal: Decimal

    public init(
        topLevelLines: [ComputedLineItem],
        lineAmountsById: [String: Decimal],
        subtotalBeforeDocDiscount: Decimal,
        documentDiscountAmount: Decimal,
        netTotal: Decimal,
        vatAmount: Decimal,
        grandTotal: Decimal
    ) {
        self.topLevelLines = topLevelLines
        self.lineAmountsById = lineAmountsById
        self.subtotalBeforeDocDiscount = subtotalBeforeDocDiscount
        self.documentDiscountAmount = documentDiscountAmount
        self.netTotal = netTotal
        self.vatAmount = vatAmount
        self.grandTotal = grandTotal
    }
}

public enum PricingEngine {
    /// Swiss CHF totals are rounded to the nearest 5 centimes (0.05 CHF), matching GrandTotal & Swiss billing practice.
    public static func shouldRoundToFiveCentimes(currencyCode: String) -> Bool {
        currencyCode.uppercased() == "CHF"
    }

    /// Evaluates a document's hierarchical line items following exact GrandTotal semantics.
    public static func calculate(
        items: [DocumentItem],
        documentDiscountPercent: Decimal = 0,
        vatEnabled: Bool = false,
        vatRate: Decimal = 0,
        roundToFiveCentimes: Bool = false
    ) -> DocumentCalculation {
        let sorted = items.sorted {
            if $0.sortOrder != $1.sortOrder { return $0.sortOrder < $1.sortOrder }
            return $0.id < $1.id
        }

        let childrenByParent = Dictionary(grouping: sorted.filter { $0.parentItemId != nil }) { $0.parentItemId! }
        let topItems = sorted.filter { $0.parentItemId == nil }

        var computedTop: [ComputedLineItem] = []
        var lineAmounts: [String: Decimal] = [:]

        var runningTotal: Decimal = 0
        var sectionAccumulator: Decimal = 0
        var lastSubtotalValue: Decimal? = nil

        for item in topItems {
            switch item.kind {
            case .cost:
                let lineTotal = computeCostAmount(item)
                lineAmounts[item.id] = lineTotal
                computedTop.append(ComputedLineItem(
                    item: item,
                    effectiveQuantity: item.quantityDecimal,
                    effectiveUnit: item.unit,
                    effectiveDurationSeconds: item.durationSeconds,
                    effectiveUnitPrice: item.unitPriceDecimal,
                    amount: lineTotal,
                    showsAmount: true
                ))
                if !item.isOptional {
                    runningTotal += lineTotal
                    sectionAccumulator += lineTotal
                }

            case .group:
                let rawChildren = (childrenByParent[item.id] ?? []).sorted { $0.sortOrder < $1.sortOrder }
                var computedChildren: [ComputedLineItem] = []
                var rawGroupTotal: Decimal = 0
                var groupQty: Decimal = 0
                var groupDuration: Int = 0
                var hasDuration = false
                var units = Set<String>()

                for child in rawChildren {
                    let rawChildTotal = computeRawCostAmount(child)
                    let childTotal = rawChildTotal.rounded(scale: 2)
                    lineAmounts[child.id] = childTotal
                    computedChildren.append(ComputedLineItem(
                        item: child,
                        effectiveQuantity: child.quantityDecimal,
                        effectiveUnit: child.unit,
                        effectiveDurationSeconds: child.durationSeconds,
                        effectiveUnitPrice: child.unitPriceDecimal,
                        amount: childTotal,
                        showsAmount: true
                    ))
                    if !child.isOptional {
                        rawGroupTotal += rawChildTotal
                        groupQty += child.quantityDecimal
                        if let dur = child.durationSeconds {
                            groupDuration += dur
                            hasDuration = true
                        } else if child.unit == "h" {
                            groupDuration += Int((child.quantityDecimal.doubleValue * 3600.0).rounded())
                            hasDuration = true
                        }
                        if !child.unit.isEmpty { units.insert(child.unit) }
                    }
                }

                let groupTotal = rawGroupTotal.rounded(scale: 2)

                let effUnit = units.count == 1 ? (units.first ?? "") : ""
                let effRate: Decimal
                if item.unitPriceDecimal > 0 {
                    effRate = item.unitPriceDecimal
                } else if let firstChild = rawChildren.first {
                    effRate = firstChild.unitPriceDecimal
                } else {
                    effRate = 0
                }

                lineAmounts[item.id] = groupTotal
                computedTop.append(ComputedLineItem(
                    item: item,
                    children: computedChildren,
                    effectiveQuantity: groupQty,
                    effectiveUnit: effUnit,
                    effectiveDurationSeconds: hasDuration ? groupDuration : nil,
                    effectiveUnitPrice: effRate,
                    amount: groupTotal,
                    showsAmount: true
                ))

                if !item.isOptional {
                    runningTotal += groupTotal
                    sectionAccumulator += groupTotal
                }

            case .subtotal:
                let subtotalVal = sectionAccumulator
                lineAmounts[item.id] = subtotalVal
                computedTop.append(ComputedLineItem(
                    item: item,
                    amount: subtotalVal,
                    showsAmount: true
                ))
                lastSubtotalValue = subtotalVal
                sectionAccumulator = 0

            case .dynamicCost:
                let baseAmount: Decimal
                switch item.percentageScope {
                case .precedingSection:
                    if sectionAccumulator != 0 {
                        baseAmount = sectionAccumulator
                    } else if let lastSub = lastSubtotalValue {
                        baseAmount = lastSub
                    } else {
                        baseAmount = runningTotal
                    }
                case .documentSoFar:
                    baseAmount = runningTotal
                }

                let pct = item.percentageDecimal != 0 ? item.percentageDecimal : item.quantityDecimal
                let rawDelta = (baseAmount * pct / Decimal(100)).rounded(scale: 2)
                let signedDelta = item.percentageMode == .subtract ? -abs(rawDelta) : abs(rawDelta)
                lineAmounts[item.id] = signedDelta

                computedTop.append(ComputedLineItem(
                    item: item,
                    effectiveQuantity: pct,
                    effectiveUnit: "%",
                    effectiveUnitPrice: baseAmount,
                    amount: signedDelta,
                    showsAmount: true
                ))
                if !item.isOptional {
                    runningTotal += signedDelta
                    sectionAccumulator += signedDelta
                }

            case .title, .note, .pageBreak:
                lineAmounts[item.id] = 0
                computedTop.append(ComputedLineItem(
                    item: item,
                    amount: 0,
                    showsAmount: false
                ))
            }
        }

        let subtotalBeforeDocDiscount = runningTotal.rounded(scale: 2)
        let docDiscount: Decimal
        if documentDiscountPercent != 0 {
            docDiscount = -(subtotalBeforeDocDiscount * documentDiscountPercent / Decimal(100)).rounded(scale: 2)
        } else {
            docDiscount = 0
        }

        let netTotal = (subtotalBeforeDocDiscount + docDiscount).rounded(scale: 2)
        let rawVat = vatEnabled && vatRate > 0 ? (netTotal * vatRate / Decimal(100)).rounded(scale: 2) : 0
        var grandTotal = (netTotal + rawVat).rounded(scale: 2)
        if roundToFiveCentimes {
            grandTotal = grandTotal.roundedToFiveCentimes()
        }

        return DocumentCalculation(
            topLevelLines: computedTop,
            lineAmountsById: lineAmounts,
            subtotalBeforeDocDiscount: subtotalBeforeDocDiscount,
            documentDiscountAmount: docDiscount,
            netTotal: netTotal,
            vatAmount: rawVat,
            grandTotal: grandTotal
        )
    }

    public static func computeRawCostAmount(_ item: DocumentItem) -> Decimal {
        let qty: Decimal
        if let dur = item.durationSeconds, item.unit == "h", item.quantityDecimal == 0 {
            qty = Decimal(dur) / Decimal(3600)
        } else {
            qty = item.quantityDecimal
        }
        let gross = qty * item.unitPriceDecimal
        if item.discountPercentDecimal != 0 {
            return gross * (Decimal(100) - item.discountPercentDecimal) / Decimal(100)
        }
        return gross
    }

    public static func computeCostAmount(_ item: DocumentItem) -> Decimal {
        computeRawCostAmount(item).rounded(scale: 2)
    }
}

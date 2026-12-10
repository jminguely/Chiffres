import SwiftUI
import AppKit
import PDFKit
import ChiffresCore

/// Sample preview data passed to the interactive canvas for high-fidelity 60fps WYSIWYG editing.
struct CanvasPreviewData {
    var mode: StudioTargetMode
    var language: DocumentLanguage
    var profile: BusinessProfile
    var voucherSampleType: VoucherType
    var assetLoader: (String) -> Data?
    var fallbackLogoData: Data?
    var fallbackSignatureData: Data?
}

enum StudioTargetMode: Equatable {
    case document(DocumentKind)
    case voucher

    var isVoucher: Bool {
        if case .voucher = self { return true }
        return false
    }

    var documentKind: DocumentKind? {
        if case .document(let k) = self { return k }
        return nil
    }
}

/// High-fidelity SwiftUI renderer for a single `CanvasBlock` at a given `pxPerMm` scale.
struct CanvasBlockPreviewView: View {
    let block: CanvasBlock
    let canvas: LayoutCanvas
    let pxPerMm: CGFloat
    let previewData: CanvasPreviewData

    private static let ptPerMm: CGFloat = 72.0 / 25.4
    private var ptScale: CGFloat { pxPerMm / Self.ptPerMm }

    var body: some View {
        let style = block.boxStyle
        let content = blockContent
            .padding(.top, CGFloat(style.paddingTopMm) * pxPerMm)
            .padding(.bottom, CGFloat(style.paddingBottomMm) * pxPerMm)
            .padding(.leading, CGFloat(style.paddingLeftMm) * pxPerMm)
            .padding(.trailing, CGFloat(style.paddingRightMm) * pxPerMm)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

        Group {
            if block.kind == .shapeRect || block.kind == .dividerLine {
                content
            } else {
                content
                    .background(boxFill)
                    .overlay(boxBorder)
                    .clipShape(RoundedRectangle(cornerRadius: CGFloat(style.cornerRadiusMm) * pxPerMm, style: .continuous))
            }
        }
        .opacity(style.opacity)
    }

    @ViewBuilder
    private var boxFill: some View {
        if let hex = block.boxStyle.fillColorHex, !hex.isEmpty, block.boxStyle.fillOpacity > 0.001 {
            RoundedRectangle(cornerRadius: CGFloat(block.boxStyle.cornerRadiusMm) * pxPerMm, style: .continuous)
                .fill(Color.fromHex(hex).opacity(block.boxStyle.fillOpacity))
        }
    }

    @ViewBuilder
    private var boxBorder: some View {
        let s = block.boxStyle
        if let hex = s.borderColorHex, !hex.isEmpty, s.borderWidthPt > 0.05, s.borderEdges.anyEdge {
            let lw = max(0.5, CGFloat(s.borderWidthPt) * ptScale)
            let strokeColor = Color.fromHex(hex)
            let dash: [CGFloat] = s.borderStyle == .dashed ? [4 * ptScale, 3 * ptScale] : []
            if s.borderEdges.allEdges {
                RoundedRectangle(cornerRadius: CGFloat(s.cornerRadiusMm) * pxPerMm, style: .continuous)
                    .strokeBorder(strokeColor, style: StrokeStyle(lineWidth: lw, dash: dash))
            } else {
                Canvas { ctx, size in
                    var path = Path()
                    if s.borderEdges.top { path.move(to: .zero); path.addLine(to: CGPoint(x: size.width, y: 0)) }
                    if s.borderEdges.bottom { path.move(to: CGPoint(x: 0, y: size.height)); path.addLine(to: CGPoint(x: size.width, y: size.height)) }
                    if s.borderEdges.left { path.move(to: .zero); path.addLine(to: CGPoint(x: 0, y: size.height)) }
                    if s.borderEdges.right { path.move(to: CGPoint(x: size.width, y: 0)); path.addLine(to: CGPoint(x: size.width, y: size.height)) }
                    ctx.stroke(path, with: .color(strokeColor), style: StrokeStyle(lineWidth: lw, dash: dash))
                }
            }
        }
    }

    @ViewBuilder
    private var blockContent: some View {
        switch block.kind {
        case .logo:
            logoPreview
        case .senderAddress:
            styledText(senderPreviewText)
        case .dateBlock:
            styledText(datePreviewText)
        case .recipientAddress:
            styledText("Atelier Helvetia Sàrl\nRue du Lac 14\n1000 Lausanne\nSuisse")
        case .documentTitle:
            styledText(documentTitlePreviewText)
        case .lineItemsTable:
            tablePreview
        case .paymentFooter:
            paymentFooterPreview
        case .voucherBrandTitle:
            voucherBrandPreview
        case .voucherHero:
            voucherHeroPreview
        case .voucherRecipient:
            voucherRecipientPreview
        case .voucherCode:
            voucherCodePreview
        case .voucherInstructions:
            voucherInstructionsPreview
        case .customText:
            let cfg = block.textConfig ?? CustomTextBlockConfig()
            richTextPreview(config: cfg)
        case .customImage:
            customImagePreview
        case .dividerLine:
            dividerPreview
        case .shapeRect:
            shapePreview
        }
    }

    // MARK: - Block Previews

    @ViewBuilder
    private var logoPreview: some View {
        let cfg = block.logoConfig ?? LogoBlockConfig()
        let data = cfg.assetRelPath.flatMap { previewData.assetLoader($0) } ?? previewData.fallbackLogoData
        if let data, let img = Self.nsImage(from: data) {
            Image(nsImage: img)
                .resizable()
                .aspectRatio(contentMode: cfg.contentMode == .fill ? .fill : .fit)
                .colorMultiply(cfg.renderInLightColor ? Color.fromHex(canvas.defaultTextColorHex) : .white)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .clipped()
        } else {
            let letter = String(previewData.profile.firstName.prefix(1)).uppercased()
            ZStack {
                Circle().fill(Color.fromHex(canvas.defaultTextColorHex))
                Text(letter.isEmpty ? "C" : letter)
                    .font(.system(size: max(8, CGFloat(min(block.widthMm, block.heightMm)) * pxPerMm * 0.45), weight: .bold))
                    .foregroundStyle(.white)
            }
            .aspectRatio(1, contentMode: .fit)
        }
    }

    @ViewBuilder
    private var customImagePreview: some View {
        let cfg = block.imageConfig ?? CustomImageBlockConfig()
        if let rel = cfg.assetRelPath, let data = previewData.assetLoader(rel), let img = Self.nsImage(from: data) {
            Image(nsImage: img)
                .resizable()
                .aspectRatio(contentMode: cfg.contentMode == .fill ? .fill : .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.secondary.opacity(0.1))
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.secondary.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                VStack(spacing: 4) {
                    Image(systemName: "photo")
                    Text("Choose Image").font(.caption2)
                }
                .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var dividerPreview: some View {
        let cfg = block.dividerConfig ?? DividerLineBlockConfig()
        let color = Color.fromHex(cfg.colorHex ?? canvas.defaultRuleColorHex)
        let lw = max(0.75, CGFloat(cfg.thicknessPt) * ptScale)
        let dash: [CGFloat] = cfg.lineStyle == .dashed ? [4 * ptScale, 3 * ptScale] : []
        Canvas { ctx, size in
            var p = Path()
            if cfg.orientation == .horizontal {
                p.move(to: CGPoint(x: 0, y: size.height / 2))
                p.addLine(to: CGPoint(x: size.width, y: size.height / 2))
            } else {
                p.move(to: CGPoint(x: size.width / 2, y: 0))
                p.addLine(to: CGPoint(x: size.width / 2, y: size.height))
            }
            ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: lw, dash: dash))
        }
    }

    @ViewBuilder
    private var shapePreview: some View {
        let cfg = block.shapeConfig ?? ShapeRectBlockConfig()
        let fillHex = block.boxStyle.fillColorHex ?? canvas.defaultAccentColorHex
        let fill = Color.fromHex(fillHex).opacity(block.boxStyle.fillOpacity)
        let strokeHex = block.boxStyle.borderColorHex
        let lw = max(0, CGFloat(block.boxStyle.borderWidthPt) * ptScale)

        switch cfg.shapeKind {
        case .rectangle:
            let r = CGFloat(block.boxStyle.cornerRadiusMm) * pxPerMm
            RoundedRectangle(cornerRadius: r, style: .continuous)
                .fill(fill)
                .overlay {
                    if let strokeHex, lw > 0.05 {
                        RoundedRectangle(cornerRadius: r, style: .continuous)
                            .strokeBorder(Color.fromHex(strokeHex), lineWidth: lw)
                    }
                }
        case .pill:
            Capsule()
                .fill(fill)
                .overlay {
                    if let strokeHex, lw > 0.05 {
                        Capsule().strokeBorder(Color.fromHex(strokeHex), lineWidth: lw)
                    }
                }
        case .ellipse:
            Ellipse()
                .fill(fill)
                .overlay {
                    if let strokeHex, lw > 0.05 {
                        Ellipse().strokeBorder(Color.fromHex(strokeHex), lineWidth: lw)
                    }
                }
        }
    }

    @ViewBuilder
    private var tablePreview: some View {
        let cfg = block.tableConfig ?? TableBlockConfig()
        let fontSize = max(5, CGFloat(block.typography.fontSizePt ?? canvas.defaultFontSizePt) * ptScale)
        let notesSize = max(4.5, CGFloat(cfg.notesFontSizePt) * ptScale)
        let textColor = Color.fromHex(block.typography.textColorHex ?? canvas.defaultTextColorHex)
        let ruleColor = Color.fromHex(canvas.defaultRuleColorHex)
        let titleRaw = cfg.serviceColumnTitle(for: previewData.language)
        let serviceTitle = cfg.headerUppercase ? titleRaw.uppercased() : titleRaw
        let qtyTitle = cfg.headerUppercase ? "QTÉ" : "Qté"
        let unitTitle = cfg.headerUppercase ? "TARIF" : "Tarif"
        let priceTitle = cfg.headerUppercase ? "PRIX" : "Prix"

        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack(spacing: 4) {
                if cfg.showQuantityColumn {
                    Text(qtyTitle).frame(width: CGFloat(cfg.quantityColumnWidthMm) * pxPerMm, alignment: .leading)
                }
                Text(serviceTitle).frame(maxWidth: .infinity, alignment: .leading)
                if cfg.showUnitPriceColumn {
                    Text(unitTitle).frame(width: CGFloat(cfg.unitPriceColumnWidthMm) * pxPerMm, alignment: .trailing)
                }
                Text(priceTitle).frame(width: CGFloat(cfg.priceColumnWidthMm) * pxPerMm, alignment: .trailing)
            }
            .font(.system(size: fontSize, weight: cfg.headerStyle == .tintedBand ? .semibold : .regular))
            .foregroundStyle(cfg.headerTextHex.map { Color.fromHex($0) } ?? textColor)
            .padding(.vertical, 3 * ptScale)
            .padding(.horizontal, cfg.headerStyle == .tintedBand ? 3 * ptScale : 0)
            .background(cfg.headerStyle == .tintedBand ? Color.fromHex(cfg.headerFillHex) : .clear)

            if cfg.headerStyle == .hairline {
                Rectangle().fill(ruleColor).frame(height: max(0.5, 0.7 * ptScale))
            }

            // Sample Rows
            let sampleRows: [(String, String, String, String, String)] = [
                ("05:00 h", "Phase 1 : Architecture & Backend", "Installation, configuration et migration.", "120.00", "2'400.00"),
                ("08:00 h", "Phase 2 : Intégration UI/UX", "Page Accueil & filtres dynamiques.", "120.00", "3'600.00"),
                ("", "Rabais de soutien (-20%)", "", "", "-1'200.00")
            ]

            ForEach(Array(sampleRows.enumerated()), id: \.offset) { idx, row in
                HStack(alignment: .top, spacing: 4) {
                    if cfg.showQuantityColumn {
                        Text(row.0).frame(width: CGFloat(cfg.quantityColumnWidthMm) * pxPerMm, alignment: .leading)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(row.1).fontWeight(.semibold)
                        if !row.2.isEmpty {
                            Text(row.2).font(.system(size: notesSize)).opacity(0.8)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if cfg.showUnitPriceColumn {
                        Text(row.3).frame(width: CGFloat(cfg.unitPriceColumnWidthMm) * pxPerMm, alignment: .trailing)
                    }
                    Text(row.4).frame(width: CGFloat(cfg.priceColumnWidthMm) * pxPerMm, alignment: .trailing)
                }
                .font(.system(size: fontSize))
                .foregroundStyle(textColor)
                .padding(.vertical, max(2, CGFloat(cfg.itemSpacingPt) * 0.28 * ptScale))
                .background(cfg.zebraStriping && idx % 2 == 1 ? Color.fromHex(cfg.zebraFillHex) : .clear)

                if cfg.showRowSeparators {
                    Rectangle().fill(Color.fromHex(cfg.rowSeparatorHex)).frame(height: max(0.4, 0.5 * ptScale))
                }
            }

            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var paymentFooterPreview: some View {
        let cfg = block.paymentConfig ?? PaymentFooterBlockConfig()
        let fontSize = max(5, CGFloat(block.typography.fontSizePt ?? canvas.defaultFontSizePt) * ptScale)
        let textColor = Color.fromHex(block.typography.textColorHex ?? canvas.defaultTextColorHex)
        let ruleColor = Color.fromHex(canvas.defaultRuleColorHex)

        if cfg.footerMode == .fullSwissQRBill {
            VStack(spacing: 0) {
                Rectangle().fill(Color.secondary.opacity(0.45)).frame(height: 1)
                HStack(spacing: 0) {
                    // Receipt (62 / 210)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Récépissé").font(.system(size: 8.5 * ptScale, weight: .bold))
                        Text("Compte / Payable à\nCH93 0076 2011 6238 5295 7\n\(previewData.profile.displayName)")
                            .font(.system(size: 5.5 * ptScale))
                        Spacer()
                        HStack {
                            Text("CHF 4'800.00").font(.system(size: 6.5 * ptScale, weight: .semibold))
                            Spacer()
                        }
                    }
                    .padding(4 * ptScale)
                    .frame(width: CGFloat(62.0 / 210.0) * CGFloat(block.widthMm) * pxPerMm, alignment: .leading)
                    .overlay(alignment: .trailing) {
                        Rectangle().fill(Color.secondary.opacity(0.4)).frame(width: 1)
                    }

                    // Payment part
                    HStack(alignment: .top, spacing: 6 * ptScale) {
                        VStack(alignment: .leading, spacing: 4 * ptScale) {
                            Text("Section paiement").font(.system(size: 8.5 * ptScale, weight: .bold))
                            ZStack {
                                Rectangle().fill(.black.opacity(0.08)).overlay(Rectangle().strokeBorder(.black.opacity(0.35), lineWidth: 0.7))
                                Image(systemName: "qrcode").font(.system(size: 20 * ptScale))
                            }
                            .frame(width: 40 * ptScale, height: 40 * ptScale)
                            Text("CHF 4'800.00").font(.system(size: 7.5 * ptScale, weight: .semibold))
                        }
                        VStack(alignment: .leading, spacing: 2 * ptScale) {
                            Text("Compte / Payable à").font(.system(size: 6 * ptScale, weight: .bold))
                            Text("CH93 0076 2011 6238 5295 7\n\(previewData.profile.displayName)").font(.system(size: 6 * ptScale))
                            Spacer().frame(height: 3 * ptScale)
                            Text("Payable par").font(.system(size: 6 * ptScale, weight: .bold))
                            Text("Atelier Helvetia Sàrl\n1000 Lausanne").font(.system(size: 6 * ptScale))
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(4 * ptScale)
                }
                .foregroundStyle(.black)
                .background(.white)
            }
        } else {
            VStack(alignment: .leading, spacing: 4 * ptScale) {
                Rectangle().fill(ruleColor).frame(height: max(0.5, 0.7 * ptScale))
                HStack {
                    Text("Total").fontWeight(.bold)
                    Spacer()
                    Text("CHF 4'800.00").fontWeight(.bold).monospacedDigit()
                }
                .font(.system(size: fontSize))
                .foregroundStyle(textColor)

                if cfg.showVatExemptionNotice {
                    Text("Non assujetti à la TVA").font(.system(size: max(4.5, fontSize * 0.85))).foregroundStyle(textColor.opacity(0.75))
                }

                if cfg.showDueDate {
                    let dueStr = previewTokens["document.dueDate"] ?? ""
                    let dueLabel: String = switch previewData.language {
                    case .fr: "Échéance : \(dueStr)"
                    case .en: "Due date: \(dueStr)"
                    case .de: "Fällig am: \(dueStr)"
                    }
                    Text(dueLabel)
                        .font(.system(size: max(4.5, fontSize * 0.9)))
                        .foregroundStyle(textColor)
                }

                let resolvedTerms = cfg.resolvedTermsNote(for: previewData.language, tokens: previewTokens)
                if !resolvedTerms.isEmpty {
                    Text(resolvedTerms)
                        .font(.system(size: max(4.5, fontSize * 0.88)))
                        .foregroundStyle(textColor)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if cfg.footerMode != .none {
                    Rectangle().fill(ruleColor).frame(height: max(0.5, 0.6 * ptScale))
                }

                switch cfg.footerMode {
                case .swissQRAndBank:
                    HStack(alignment: .top, spacing: 8 * ptScale) {
                        ZStack {
                            Rectangle().fill(textColor.opacity(0.08))
                            Image(systemName: "qrcode").font(.system(size: 16 * ptScale)).foregroundStyle(textColor)
                        }
                        .frame(width: 24 * pxPerMm * 0.8, height: 24 * pxPerMm * 0.8)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Payable sous 30 jours").font(.system(size: fontSize * 0.9))
                            Text("IBAN : CH93 0076 2011 6238 5295 7").font(.system(size: fontSize * 0.85)).opacity(0.8)
                        }
                        .foregroundStyle(textColor)
                    }
                case .bankOnly:
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Payable sous 30 jours").font(.system(size: fontSize * 0.9))
                        Text("IBAN : CH93 0076 2011 6238 5295 7").font(.system(size: fontSize * 0.85)).opacity(0.8)
                    }
                    .foregroundStyle(textColor)
                case .estimateSignature:
                    VStack(alignment: .leading, spacing: 6 * ptScale) {
                        Text(cfg.signatureApprovalText(for: previewData.language, number: "00081"))
                            .font(.system(size: fontSize * 0.85))
                            .lineLimit(2)
                        HStack(spacing: 12 * ptScale) {
                            VStack(alignment: .leading) {
                                Text("Lieu et date").font(.system(size: fontSize * 0.8))
                                Rectangle().fill(ruleColor).frame(height: 0.6).padding(.top, 10 * ptScale)
                            }
                            VStack(alignment: .leading) {
                                Text("Signature client").font(.system(size: fontSize * 0.8))
                                Rectangle().fill(ruleColor).frame(height: 0.6).padding(.top, 10 * ptScale)
                            }
                        }
                    }
                    .foregroundStyle(textColor)
                case .none, .fullSwissQRBill:
                    EmptyView()
                }
                Spacer(minLength: 0)
            }
        }
    }

    @ViewBuilder
    private var voucherBrandPreview: some View {
        let cfg = block.voucherBrandConfig ?? VoucherBrandBlockConfig()
        let title = cfg.brandTitle.isEmpty ? previewData.profile.displayName : cfg.brandTitle
        VStack(alignment: horizontalAlignment, spacing: 2) {
            styledText(title.isEmpty ? "Studio Name" : title)
            if !cfg.brandSubtitle.isEmpty {
                Text(cfg.brandSubtitle.uppercased())
                    .font(.system(size: max(5, 7.5 * ptScale)))
                    .tracking(1.4 * ptScale)
                    .foregroundStyle(Color.fromHex(canvas.defaultTextColorHex).opacity(0.82))
            }
        }
    }

    @ViewBuilder
    private var voucherHeroPreview: some View {
        let cfg = block.voucherHeroConfig ?? VoucherHeroBlockConfig()
        let eyebrow = cfg.eyebrow(for: previewData.language)
        VStack(alignment: horizontalAlignment, spacing: 3 * ptScale) {
            if !eyebrow.isEmpty {
                Text(eyebrow.uppercased())
                    .font(.system(size: max(5, 10 * ptScale)))
                    .tracking(2 * ptScale)
                    .foregroundStyle(Color.fromHex(canvas.defaultMutedColorHex))
            }
            if previewData.voucherSampleType == .service {
                styledText("Massage sur-mesure (60 min)", overrideSizePt: min(block.typography.fontSizePt ?? 26, 22))
                if cfg.showValueAmountOnService {
                    Text("CHF 120.00")
                        .font(.system(size: max(6, 11 * ptScale)))
                        .foregroundStyle(Color.fromHex(canvas.defaultMutedColorHex))
                }
            } else {
                styledText("CHF 200.00")
            }
        }
        .frame(maxWidth: .infinity, alignment: frameAlignment)
    }

    @ViewBuilder
    private var voucherRecipientPreview: some View {
        let cfg = block.voucherRecipientConfig ?? VoucherRecipientBlockConfig()
        var lines: [String] = []
        let _ = {
            if cfg.showRecipient { lines.append("Pour : Paul") }
            if cfg.showBuyer { lines.append("Offert par : Marie Dupont") }
        }()
        styledText(lines.isEmpty ? "Pour : Paul" : lines.joined(separator: "\n"))
    }

    @ViewBuilder
    private var voucherCodePreview: some View {
        let cfg = block.voucherCodeConfig ?? VoucherCodeBlockConfig()
        var lines: [String] = []
        let _ = {
            if cfg.showVoucherCode { lines.append("BC-2026-0001") }
            if cfg.showValidityDate { lines.append("Valable jusqu'au 08.12.2027") }
        }()
        styledText(lines.joined(separator: "\n"))
    }

    @ViewBuilder
    private var voucherInstructionsPreview: some View {
        let cfg = block.voucherInstructionsConfig ?? VoucherInstructionsBlockConfig()
        let note = cfg.footerNote(for: previewData.language)
        let contact = cfg.footerContactOverride.isEmpty
            ? [previewData.profile.address, previewData.profile.city, previewData.profile.email].filter { !$0.isEmpty }.joined(separator: " • ")
            : cfg.footerContactOverride
        let text = [note, contact].filter { !$0.isEmpty }.joined(separator: "\n")
        styledText(text.isEmpty ? "Sur rendez-vous • hello@studio.ch" : text)
    }

    // MARK: - Typography Helpers

    private var horizontalAlignment: HorizontalAlignment {
        switch block.typography.alignment {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }

    private var textAlignment: TextAlignment {
        switch block.typography.alignment {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }

    private var frameAlignment: Alignment {
        switch block.typography.alignment {
        case .leading: .topLeading
        case .center: .top
        case .trailing: .topTrailing
        }
    }

    private func styledText(_ raw: String, overrideSizePt: Double? = nil) -> some View {
        let t = block.typography
        let transformed: String = switch t.textTransform {
        case .none: raw
        case .uppercase: raw.uppercased()
        case .lowercase: raw.lowercased()
        }
        let family = t.fontFamily ?? canvas.defaultFontFamily
        let sizePt = CGFloat(overrideSizePt ?? t.fontSizePt ?? canvas.defaultFontSizePt) * ptScale
        let weight: Font.Weight = switch t.fontWeight ?? .regular {
        case .light: .light
        case .regular: .regular
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        }
        let font: Font = (family == "SF Pro" || family == "System" || family.isEmpty)
            ? .system(size: max(4.5, sizePt), weight: weight)
            : .custom(family, size: max(4.5, sizePt)).weight(weight)

        let color = Color.fromHex(t.textColorHex ?? canvas.defaultTextColorHex)

        return Text(transformed)
            .font(t.isItalic ? font.italic() : font)
            .tracking(CGFloat(t.letterSpacingPt) * ptScale)
            .lineSpacing(CGFloat((t.lineHeightMultiple - 1.0) * (t.fontSizePt ?? canvas.defaultFontSizePt) * 0.85) * ptScale)
            .multilineTextAlignment(textAlignment)
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, alignment: frameAlignment)
    }

    private var senderPreviewText: String {
        let cfg = block.senderConfig ?? SenderBlockConfig()
        var lines = [
            previewData.profile.displayName.isEmpty ? "Votre Studio" : previewData.profile.displayName,
            previewData.profile.address.isEmpty ? "Rue de Lausanne 12" : previewData.profile.address,
            [previewData.profile.zip, previewData.profile.city].filter { !$0.isEmpty }.joined(separator: " "),
            previewData.profile.countryDisplayName
        ].filter { !$0.isEmpty }
        if cfg.showEmail && !previewData.profile.email.isEmpty { lines.append(previewData.profile.email) }
        if cfg.showPhone && !previewData.profile.phone.isEmpty { lines.append(previewData.profile.phone) }
        if cfg.showWebsite && !previewData.profile.website.isEmpty { lines.append(previewData.profile.website) }
        return lines.joined(separator: "\n")
    }

    private var datePreviewText: String {
        let cfg = block.dateConfig ?? DateBlockConfig()
        let city = previewData.profile.city.isEmpty ? "Fribourg" : previewData.profile.city
        let d = SwissFormat.date(Date())
        var lines = [cfg.showCity ? "\(city), le \(d)" : d]
        if cfg.showDueDate {
            let due = Calendar.current.date(byAdding: .day, value: 30, to: Date()) ?? Date()
            lines.append(SwissFormat.date(due))
        }
        return lines.joined(separator: "\n")
    }

    private var documentTitlePreviewText: String {
        let cfg = block.titleConfig ?? DocumentTitleBlockConfig()
        let isEst = previewData.mode == .document(.estimate)
        var lines: [String] = []
        if isEst {
            lines.append("Offre 00081")
        } else if cfg.stackedNumber {
            lines.append("Facture")
            lines.append("00348")
        } else {
            lines.append("Facture 00348")
        }
        if cfg.showProjectLead {
            lines.append("")
            lines.append(isEst ? "atelier-helvetia.ch - Refonte du site web" : "atelier-helvetia.ch - Maintenance 2026")
        }
        return lines.joined(separator: "\n")
    }

    @ViewBuilder
    private func richTextPreview(config cfg: CustomTextBlockConfig) -> some View {
        let runs = cfg.resolvedRuns(for: previewData.language)
        let resolved = RichTextTagResolver.resolve(
            runs: runs,
            tokens: previewTokens,
            collapseEmptyTagLines: cfg.collapseEmptyTagLines
        )
        let t = block.typography
        let baseFamily = t.fontFamily ?? canvas.defaultFontFamily
        let baseSize = t.fontSizePt ?? canvas.defaultFontSizePt
        let baseWeight = t.fontWeight ?? .regular
        let baseColorHex = t.textColorHex ?? canvas.defaultTextColorHex

        // Exact font-independent line pitch (baseSize * lineHeightMultiple), matching CoreText minimum/maximumLineHeight
        // so Proxima Nova, Helvetica Neue, Avenir Next, etc. have identical line height at the same value.
        let lines = splitRunsByNewline(resolved)
        let exactLineHeight = CGFloat(max(0.4, t.lineHeightMultiple) * baseSize) * ptScale

        let lineBoxAlignment: Alignment = switch t.alignment {
        case .leading: .bottomLeading
        case .center: .bottom
        case .trailing: .bottomTrailing
        }

        VStack(alignment: horizontalAlignment, spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, lineRuns in
                let lineText: Text = lineRuns.reduce(Text("")) { acc, run in
                    let transformed: String = switch t.textTransform {
                    case .none: run.text
                    case .uppercase: run.text.uppercased()
                    case .lowercase: run.text.lowercased()
                    }
                    let size = CGFloat(run.fontSizePt ?? baseSize) * ptScale
                    let weight: Font.Weight = run.isBold ? .bold : swiftUIWeight(baseWeight)
                    let isItalic = run.isItalic || t.isItalic
                    let baseFont: Font = (baseFamily == "SF Pro" || baseFamily == "System" || baseFamily.isEmpty)
                        ? .system(size: size, weight: weight)
                        : .custom(baseFamily, size: size).weight(weight)
                    var piece = Text(transformed)
                        .font(isItalic ? baseFont.italic() : baseFont)
                        .foregroundColor(Color.fromHex(run.colorHex ?? baseColorHex))
                    if run.isUnderline {
                        piece = piece.underline()
                    }
                    if abs(t.letterSpacingPt) > 0.01 {
                        piece = piece.tracking(CGFloat(t.letterSpacingPt) * ptScale)
                    }
                    return acc + piece
                }

                lineText
                    .multilineTextAlignment(textAlignment)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: exactLineHeight, alignment: lineBoxAlignment)
            }
        }
        .frame(maxWidth: .infinity, alignment: frameAlignment)
    }

    private func splitRunsByNewline(_ runs: [RichTextRun]) -> [[RichTextRun]] {
        var lines: [[RichTextRun]] = [[]]
        for run in runs {
            let parts = run.text.components(separatedBy: "\n")
            for (idx, part) in parts.enumerated() {
                if idx > 0 { lines.append([]) }
                if !part.isEmpty {
                    var copy = run
                    copy.text = part
                    lines[lines.count - 1].append(copy)
                }
            }
        }
        return lines
    }

    private func swiftUIWeight(_ w: CanvasTextWeight) -> Font.Weight {
        switch w {
        case .light: .light
        case .regular: .regular
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        }
    }

    private var previewTokens: [String: String] {
        let isEst = previewData.mode == .document(.estimate)
        let city = previewData.profile.city.isEmpty ? "Fribourg" : previewData.profile.city
        let dateStr = SwissFormat.date(Date())
        let dueStr = SwissFormat.date(Calendar.current.date(byAdding: .day, value: 30, to: Date()) ?? Date())
        let kindStr: String = switch previewData.language {
        case .fr: isEst ? "Offre" : "Facture"
        case .en: isEst ? "Estimate" : "Invoice"
        case .de: isEst ? "Offerte" : "Rechnung"
        }
        let cityDate: String = switch previewData.language {
        case .fr: "\(city), le \(dateStr)"
        case .en: "\(city), \(dateStr)"
        case .de: "\(city), den \(dateStr)"
        }
        let eyebrow: String = switch previewData.language {
        case .fr: "BON CADEAU"
        case .en: "GIFT VOUCHER"
        case .de: "GESCHENKGUTSCHEIN"
        }
        let lead = isEst ? "atelier-helvetia.ch - Refonte du site web" : "atelier-helvetia.ch - Maintenance 2026"
        let senderContact = [
            previewData.profile.address,
            [previewData.profile.zip, previewData.profile.city].filter { !$0.isEmpty }.joined(separator: " "),
            previewData.profile.email
        ].filter { !$0.isEmpty }.joined(separator: " • ")
        return [
            "document.number": isEst ? "00081" : "00348",
            "document.title": isEst ? "Refonte du site web" : "Maintenance & Hébergement 2026",
            "document.date": dateStr,
            "document.cityDate": cityDate,
            "document.dueDate": dueStr,
            "document.paymentDays": "30",
            "document.kind": kindStr,
            "client.organization": "Atelier Helvetia Sàrl",
            "client.contact": "",
            "client.name": "Atelier Helvetia Sàrl",
            "client.street": "Rue du Lac 14",
            "client.zip": "1000",
            "client.city": "Lausanne",
            "client.country": previewData.language == .en ? "Switzerland" : (previewData.language == .de ? "Schweiz" : "Suisse"),
            "client.address": "Rue du Lac 14, 1000 Lausanne",
            "client.fullAddress": "Atelier Helvetia Sàrl\nRue du Lac 14\n1000 Lausanne\nSuisse",
            "sender.name": previewData.profile.displayName.isEmpty ? "Votre Studio" : previewData.profile.displayName,
            "sender.street": previewData.profile.address.isEmpty ? "Rue de Lausanne 12" : previewData.profile.address,
            "sender.zip": previewData.profile.zip.isEmpty ? "1700" : previewData.profile.zip,
            "sender.city": city,
            "sender.country": previewData.profile.countryDisplayName,
            "sender.email": previewData.profile.email,
            "sender.phone": previewData.profile.phone,
            "sender.website": previewData.profile.website,
            "project.name": "atelier-helvetia.ch",
            "project.lead": lead,
            "profile.name": previewData.profile.displayName,
            "profile.email": previewData.profile.email,
            "profile.phone": previewData.profile.phone,
            "profile.website": previewData.profile.website,
            "total": "CHF 4'800.00",
            "page": "1",
            "pages": "2",
            "voucher.eyebrow": eyebrow,
            "voucher.headline": previewData.voucherSampleType == .service ? "Massage sur-mesure (60 min)" : "CHF 200.00",
            "voucher.service": "Massage sur-mesure (60 min)",
            "voucher.code": "BC-2026-0001",
            "voucher.recipient": "Paul",
            "voucher.buyer": "Marie Dupont",
            "voucher.amount": "CHF 200.00",
            "voucher.validUntil": "08.12.2027",
            "voucher.contact": senderContact.isEmpty ? "Sur rendez-vous • hello@studio.ch" : senderContact
        ]
    }

    private func resolvePreviewVariables(_ raw: String) -> String {
        var res = raw
        for (k, v) in previewTokens { res = res.replacingOccurrences(of: "{\(k)}", with: v) }
        return res
    }

    static func nsImage(from data: Data) -> NSImage? {
        // Render vector PDFs via CGPDFDocument into a crisp 3x bitmap matching CanvasPDFEngine.drawGraphic
        // (avoids macOS SwiftUI NSPDFImageRep offset/alignment quirks).
        if data.starts(with: Data("%PDF".utf8)),
           let provider = CGDataProvider(data: data as CFData),
           let pdfDoc = CGPDFDocument(provider),
           let page = pdfDoc.page(at: 1) {
            let box = page.getBoxRect(.mediaBox)
            if box.width > 0 && box.height > 0 {
                let targetMax: CGFloat = 480
                let scale = min(targetMax / box.width, targetMax / box.height)
                let pxW = max(1, Int(ceil(box.width * scale)))
                let pxH = max(1, Int(ceil(box.height * scale)))
                if let ctx = CGContext(
                    data: nil,
                    width: pxW,
                    height: pxH,
                    bitsPerComponent: 8,
                    bytesPerRow: 0,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                ) {
                    ctx.interpolationQuality = .high
                    ctx.scaleBy(x: scale, y: scale)
                    ctx.translateBy(x: -box.minX, y: -box.minY)
                    ctx.drawPDFPage(page)
                    if let cg = ctx.makeImage() {
                        return NSImage(cgImage: cg, size: NSSize(width: box.width, height: box.height))
                    }
                }
            }
        }
        return NSImage(data: data)
    }
}

// MARK: - Hex Color Utility

extension Color {
    static func fromHex(_ hex: String) -> Color {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255.0
        let g = Double((int >> 8) & 0xFF) / 255.0
        let b = Double(int & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }

    func toHexString() -> String {
        let ns = NSColor(self).usingColorSpace(.sRGB) ?? NSColor.black
        let r = Int(round(ns.redComponent * 255))
        let g = Int(round(ns.greenComponent * 255))
        let b = Int(round(ns.blueComponent * 255))
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}

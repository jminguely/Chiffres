import Testing
import Foundation
import PDFKit
@testable import ChiffresCore
@testable import ChiffresPDF

@Suite("Unified Layout Canvas & PDF Rendering")
struct LayoutCanvasTests {

    @Test("Legacy LayoutConfig synthesizes a complete canvas and decodes backward-compatibly")
    func legacyDocumentCanvasSynthesis() throws {
        let legacy = LayoutConfig(
            showQuantityColumn: true,
            showUnitPriceColumn: true,
            footerMode: .swissQRAndBank,
            showCGVAnnex: false
        )
        let encoded = try JSONEncoder().encode(legacy)
        let decoded = try JSONDecoder().decode(LayoutConfig.self, from: encoded)
        #expect(decoded.canvas == nil)

        let canvas = decoded.resolvedCanvas(kind: .invoice)
        #expect(abs(canvas.pageWidthMm - 210) < 1)
        #expect(abs(canvas.pageHeightMm - 297) < 1)
        #expect(canvas.blocks.contains(where: { $0.kind == .logo }))
        #expect(canvas.blocks.contains(where: { $0.kind == .lineItemsTable }))
        #expect(canvas.blocks.contains(where: { $0.kind == .paymentFooter }))
    }

    @Test("DocumentCanvasRenderer renders Full SIX 105 mm Swiss QR-Bill and custom blocks with variables")
    func fullSwissQRBillAndCustomBlocks() throws {
        var canvas = LayoutCanvasPresets.documentPresets(for: .invoice).first(where: { $0.id == "six-qr-bill" })!.canvas
        canvas.blocks.append(CanvasBlock(
            kind: .customText,
            name: "Page Footer",
            xMm: 140, yMm: 10, widthMm: 50, heightMm: 8,
            pageVisibility: .allPages,
            typography: BlockTypography(fontSizePt: 8, alignment: .trailing),
            textConfig: CustomTextBlockConfig(textFR: "Page {page} / {pages} — {document.number}", useSingleText: true)
        ))

        let layout = LayoutConfig(footerMode: .fullSwissQRBill, showCGVAnnex: false, canvas: canvas)
        let profile = BusinessProfile(firstName: "Julien", lastName: "Minguely", address: "Rue de Lausanne 12", zip: "1700", city: "Fribourg", countryCode: "CH", iban: "CH9300762011623852957")
        let client = Client(organization: "Atelier Helvetia Sàrl", address: "Rue du Lac 14", zip: "1000", city: "Lausanne", countryCode: "CH")
        let doc = Document(kind: .invoice, number: "00420", title: "Refonte Canvas", issueDate: Date(), paymentDays: 30, currencyCode: "CHF", language: .fr)
        let items = [
            DocumentItem(documentId: doc.id, sortOrder: 0, kind: .cost, title: "Design & Développement", notes: "Nouveau layout designer", quantity: 10, unit: "h", unitPrice: 120)
        ]

        let pdfData = DocumentPDFRenderer.renderPDFData(context: DocumentRenderContext(
            document: doc,
            items: items,
            profile: profile,
            client: client,
            project: nil,
            paymentMethod: nil,
            layout: layout
        ))

        #expect(pdfData.count > 2000)
        let pdf = try #require(PDFDocument(data: pdfData))
        #expect(pdf.pageCount >= 1)
        let text = pdf.string ?? ""
        #expect(text.contains("Récépissé"))
        #expect(text.contains("Section paiement"))
        #expect(text.contains("Page 1 /"))
        #expect(text.contains("00420"))
    }

    @Test("VoucherCanvasRenderer renders custom voucher canvas with blocks")
    func voucherCanvasRendering() throws {
        var canvas = LayoutCanvasPresets.voucherPresets().first!.canvas
        canvas.blocks.append(CanvasBlock(
            kind: .customText,
            name: "Promo Badge",
            xMm: 140, yMm: 12, widthMm: 50, heightMm: 10,
            typography: BlockTypography(fontSizePt: 9, fontWeight: .semibold, alignment: .trailing, textColorHex: "#FFFFFF"),
            boxStyle: BlockBoxStyle(fillColorHex: "#D63B22", fillOpacity: 0.9, cornerRadiusMm: 2, paddingTopMm: 1.5, paddingBottomMm: 1.5, paddingLeftMm: 2, paddingRightMm: 2),
            textConfig: CustomTextBlockConfig(textFR: "CODE {voucher.code}", useSingleText: true)
        ))

        let vConfig = VoucherLayoutConfig(canvas: canvas)
        let profile = BusinessProfile(firstName: "Julien", lastName: "Minguely", address: "Rue de Lausanne 12", zip: "1700", city: "Fribourg")
        let voucher = Voucher(
            code: "BC-2026-9999",
            voucherType: .service,
            buyerName: "Marie",
            recipientName: "Paul",
            serviceName: "Massage sur-mesure (60 min)",
            voucherValueCHF: 120,
            validUntil: Calendar.current.date(byAdding: .year, value: 1, to: Date()),
            language: .fr
        )

        let pdfData = VoucherPDFRenderer.renderPDFData(context: VoucherRenderContext(
            voucher: voucher,
            profile: profile,
            layout: vConfig
        ))

        #expect(pdfData.count > 1000)
        let pdf = try #require(PDFDocument(data: pdfData))
        #expect(pdf.pageCount == 1)
        let text = pdf.string ?? ""
        #expect(text.contains("BC-2026-9999"))
        #expect(text.contains("Massage sur-mesure"))
    }

    @Test("RichTextTagResolver preserves inline styling and collapses empty tag lines")
    func richTextTagResolutionAndEmptyLineCollapse() {
        let runs: [RichTextRun] = [
            RichTextRun(text: "{client.organization}\n", isBold: true),
            RichTextRun(text: "{client.contact}\n", isBold: false),
            RichTextRun(text: "{client.street}\n{client.zip} {client.city}")
        ]
        let tokens: [String: String] = [
            "client.organization": "",
            "client.contact": "Jean Dupont",
            "client.street": "Rue du Lac 14",
            "client.zip": "1000",
            "client.city": "Lausanne"
        ]
        let resolved = RichTextTagResolver.resolve(runs: runs, tokens: tokens, collapseEmptyTagLines: true)
        let plain = RichTextTagResolver.plainText(from: resolved)
        #expect(plain == "Jean Dupont\nRue du Lac 14\n1000 Lausanne")
    }

    @Test("PaymentFooterBlockConfig decodes legacy JSON and renders due date + custom terms note with tags")
    func paymentFooterDueDateAndTermsNote() throws {
        // Backward-compatible decoding from legacy JSON missing showDueDate/termsNote*
        let legacyJSON = #"{"footerMode":"bank_only","showVatExemptionNotice":true,"signatureWidthMm":46,"signatureApprovalTextFR":"FR","signatureApprovalTextEN":"EN","signatureApprovalTextDE":"DE"}"#.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(PaymentFooterBlockConfig.self, from: legacyJSON)
        #expect(decoded.showDueDate == false)
        #expect(decoded.termsNoteFR.isEmpty)
        #expect(decoded.useSingleTermsNote == true)

        // Render PDF with showDueDate + termsNote containing {document.paymentDays} and {document.dueDate}
        var canvas = LayoutCanvasPresets.documentPresets(for: .invoice).first!.canvas
        if let idx = canvas.blocks.firstIndex(where: { $0.kind == .paymentFooter }) {
            var cfg = canvas.blocks[idx].paymentConfig ?? PaymentFooterBlockConfig()
            cfg.showDueDate = true
            cfg.termsNoteFR = "Conditions : net {document.paymentDays} jours, merci de régler avant le {document.dueDate}."
            cfg.useSingleTermsNote = true
            canvas.blocks[idx].paymentConfig = cfg
        }

        let issueDate = Date(timeIntervalSince1970: 1_767_225_600) // 01.01.2026 UTC
        let expectedDue = Calendar.current.date(byAdding: .day, value: 45, to: issueDate)!
        let expectedDueStr = SwissFormat.date(expectedDue)

        let layout = LayoutConfig(footerMode: .swissQRAndBank, showCGVAnnex: false, canvas: canvas)
        let profile = BusinessProfile(firstName: "Julien", lastName: "Minguely", address: "Rue de Lausanne 12", zip: "1700", city: "Fribourg", countryCode: "CH", iban: "CH9300762011623852957")
        let client = Client(organization: "Atelier Helvetia Sàrl", address: "Rue du Lac 14", zip: "1000", city: "Lausanne", countryCode: "CH")
        let doc = Document(kind: .invoice, number: "00421", title: "Test Conditions", issueDate: issueDate, paymentDays: 45, currencyCode: "CHF", language: .fr)
        let items = [
            DocumentItem(documentId: doc.id, sortOrder: 0, kind: .cost, title: "Prestation", notes: "", quantity: 1, unit: "h", unitPrice: 100)
        ]

        let pdfData = DocumentPDFRenderer.renderPDFData(context: DocumentRenderContext(
            document: doc,
            items: items,
            profile: profile,
            client: client,
            project: nil,
            paymentMethod: nil,
            layout: layout
        ))

        let pdf = try #require(PDFDocument(data: pdfData))
        let text = pdf.string ?? ""
        #expect(text.contains("Échéance : \(expectedDueStr)"))
        #expect(text.contains("net 45 jours"))
        #expect(text.contains(expectedDueStr))
    }
}

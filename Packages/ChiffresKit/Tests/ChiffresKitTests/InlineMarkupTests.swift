import Foundation
import PDFKit
import Testing
@testable import ChiffresCore
@testable import ChiffresPDF

@Suite("InlineMarkup — Normalization, DB Migration & PDF Rendering")
struct InlineMarkupTests {

    @Test("Normalizes legacy GrandTotal HTML tags, malformed nesting, and entities idempotently")
    func grandTotalHtmlNormalization() {
        let raw = """
        <b>Page Index<br>
        </b> • Réorganisation des colonnes<br>
        • Tri par défaut &quot;Statut&quot;<br>
        <br>
        <b>Atelier</b><br>
        • Ponctuation &amp; espace&nbsp;fine
        """

        let expected = """
        <b>Page Index</b>
         • Réorganisation des colonnes
        • Tri par défaut "Statut"

        <b>Atelier</b>
        • Ponctuation &amp; espace fine
        """

        let normalized = InlineMarkup.normalize(raw)
        #expect(normalized == expected)
        // Idempotent
        #expect(InlineMarkup.normalize(normalized) == expected)

        let plain = InlineMarkup.plainText(from: raw)
        #expect(!plain.contains("<b"))
        #expect(!plain.contains("<br"))
        #expect(plain.contains("Page Index\n • Réorganisation des colonnes"))
        #expect(plain.contains("Ponctuation & espace fine"))
    }

    @Test("Supports nested bold/italic/underline, strong/em aliases, and preserves plain ampersands and comparisons")
    func formattingAndLiteralCharacters() {
        let html = "<strong><em><u>Important</u></em></strong> &amp; <span style=\"color:red\">clean</span> x &lt; 5"
        let runs = InlineMarkup.parse(html)
        #expect(runs == [
            InlineMarkupRun(text: "Important", isBold: true, isItalic: true, isUnderline: true),
            InlineMarkupRun(text: " & clean x < 5")
        ])

        let serialized = InlineMarkup.serialize(runs)
        #expect(serialized == "<b><i><u>Important</u></i></b> &amp; clean x &lt; 5")
        #expect(InlineMarkup.parse(serialized) == runs)

        // Plain strings with '&' remain unescaped
        #expect(InlineMarkup.normalize("Tournage & montage") == "Tournage & montage")
        // Unclosed/literal '<' not forming a tag survives cleanly
        #expect(InlineMarkup.plainText(from: "Durée < 2h") == "Durée < 2h")
    }

    @Test("Migration v10 normalizes item and catalog notes cleanly including locked documents")
    func databaseNormalizationAndPdfRendering() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("InlineMarkupDB-\(UUID().uuidString).chiffres", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let pkg = try ChiffresPackage(rootURL: tempRoot)
        defer { pkg.releaseLock() }
        let store = ChiffresStore(package: pkg)

        let client = Client(organization: "Test Client")
        try store.saveClient(client, markLocallyModified: false)

        // Create a locked invoice and directly insert legacy raw GrandTotal HTML
        var doc = try store.createDraftDocument(kind: .invoice, clientId: client.id, title: "Facture HTML")
        let item = DocumentItem(
            documentId: doc.id,
            sortOrder: 0,
            kind: .cost,
            title: "Modifications",
            notes: "<b>Page Index<br>\n</b>• Détail <i>italique</i> &amp; <u>souligné</u>",
            quantity: 1,
            unitPrice: 720
        )
        doc = try store.saveDocument(doc, items: [item])
        doc.status = .sent
        doc.isLocked = true
        _ = try store.saveDocument(doc, items: [item])

        let cat = CatalogItem(
            title: "Prestation",
            notes: "<b>Inclus :</b><br>Mise en page &amp; suivi",
            quantity: 1,
            unitPrice: 200
        )
        try store.saveCatalogItem(cat, markLocallyModified: false)

        // Simulate a DB created before v10 by removing v10 from grdb_migrations and re-opening
        try pkg.database.dbQueue.write { db in
            try db.execute(sql: "DELETE FROM grdb_migrations WHERE identifier = 'v10_normalize_item_rich_html'")
        }
        pkg.releaseLock()

        let reopened = try ChiffresPackage(rootURL: tempRoot)
        defer { reopened.releaseLock() }
        let reopenedStore = ChiffresStore(package: reopened)

        let migratedDoc = try #require(try reopenedStore.fetchDocument(id: doc.id))
        #expect(migratedDoc.isLocked == true)
        #expect(migratedDoc.totalDecimal == 720)

        let migratedItems = try reopenedStore.fetchItems(documentId: doc.id)
        #expect(migratedItems.count == 1)
        #expect(migratedItems[0].notes == "<b>Page Index</b>\n• Détail <i>italique</i> &amp; <u>souligné</u>")

        let migratedCat = try #require(try reopenedStore.fetchCatalogItems().first)
        #expect(migratedCat.notes == "<b>Inclus :</b>\nMise en page &amp; suivi")

        // Verify both PDF renderers accept rich inline markup without leaking HTML tags
        let profile = try reopenedStore.fetchProfile()
        let layouts = try reopenedStore.fetchLayouts()
        var layout = layouts.first(where: { $0.id == migratedDoc.layoutId })?.config ?? LayoutConfig()
        let canvas = layout.resolvedCanvas(kind: migratedDoc.kind)
        let input = DocumentRenderContext(
            document: migratedDoc,
            items: migratedItems,
            profile: profile,
            client: client,
            project: nil,
            paymentMethod: nil,
            layout: layout
        )
        let canvasPDFData = DocumentCanvasRenderer.renderPDFData(context: input, canvas: canvas)
        let canvasPDF = try #require(PDFDocument(data: canvasPDFData))
        let canvasText = canvasPDF.string ?? ""
        #expect(canvasText.contains("Page Index"))
        #expect(canvasText.contains("Détail italique & souligné"))
        #expect(!canvasText.contains("<b>"))
        #expect(!canvasText.contains("<i>"))
        #expect(!canvasText.contains("<u>"))

        layout.canvas = nil
        layout.footerMode = .bankOnly
        let legacyInput = DocumentRenderContext(
            document: migratedDoc,
            items: migratedItems,
            profile: profile,
            client: client,
            project: nil,
            paymentMethod: nil,
            layout: layout
        )
        let legacyPDFData = DocumentPDFRenderer.renderPDFData(context: legacyInput)
        let legacyPDF = try #require(PDFDocument(data: legacyPDFData))
        let legacyText = legacyPDF.string ?? ""
        #expect(legacyText.contains("Page Index"))
        #expect(!legacyText.contains("<b>"))
    }

    @Test("Migration v11 normalizes recurring item HTML and generateInvoice preserves groups, discounts, and {YYYY}")
    func recurringMigrationAndStructuredGeneration() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("RecurringHTML-\(UUID().uuidString).chiffres", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let pkg = try ChiffresPackage(rootURL: tempRoot)
        defer { pkg.releaseLock() }
        let store = ChiffresStore(package: pkg)

        let client = Client(organization: "Brassband Flash")
        try store.saveClient(client, markLocallyModified: false)

        let groupDraft = RecurringItemDraft(
            kind: .group,
            title: "Pack Hébergement {YYYY}",
            notes: "<b>Inclus :</b><br>Serveur Apache (HTML, PHP) &amp; SSL",
            quantity: 0,
            unit: "",
            unitPrice: 120
        )
        let childDraft = RecurringItemDraft(
            parentItemId: groupDraft.id,
            kind: .cost,
            title: "Heures support",
            notes: "Maintenance <i>annuelle</i> {YYYY}<br>Monitoring 24/7",
            quantity: 2,
            unit: "h",
            unitPrice: 120
        )
        let discountDraft = RecurringItemDraft(
            kind: .dynamicCost,
            title: "Rabais fidélité (-10%)",
            quantity: 10,
            unit: "%",
            unitPrice: 0,
            percentage: 10,
            percentageMode: .subtract,
            percentageScope: .precedingSection
        )

        let tmpl = RecurringTemplate(
            name: "brass.hiphop",
            invoiceTitle: "brass.hiphop - {YYYY}",
            clientId: client.id,
            items: [groupDraft, childDraft, discountDraft]
        )
        try store.saveRecurringTemplate(tmpl)

        // Simulate a DB created before v11 so migration v11 runs on reopen
        try pkg.database.dbQueue.write { db in
            try db.execute(sql: "DELETE FROM grdb_migrations WHERE identifier = 'v11_normalize_recurring_item_html'")
        }
        pkg.releaseLock()

        let reopened = try ChiffresPackage(rootURL: tempRoot)
        defer { reopened.releaseLock() }
        let reopenedStore = ChiffresStore(package: reopened)

        let migratedTmpl = try #require(try reopenedStore.fetchRecurringTemplates().first(where: { $0.id == tmpl.id }))
        #expect(migratedTmpl.items.count == 3)
        #expect(migratedTmpl.items[0].notes == "<b>Inclus :</b>\nServeur Apache (HTML, PHP) &amp; SSL")
        #expect(migratedTmpl.items[1].notes == "Maintenance <i>annuelle</i> {YYYY}\nMonitoring 24/7")
        #expect(migratedTmpl.estimatedTotal == Decimal(string: "216"))

        // Generate invoice for 2028 and verify hierarchy, discounts, durationSeconds & {YYYY}
        let issueDate = SwissFormat.parseISODay("2028-10-07")!
        let generated = try reopenedStore.generateInvoice(fromRecurringId: migratedTmpl.id, issueDate: issueDate)
        #expect(generated.title == "brass.hiphop - 2028")
        #expect(generated.totalDecimal == Decimal(string: "216"))

        let generatedItems = try reopenedStore.fetchItems(documentId: generated.id)
        #expect(generatedItems.count == 3)
        let genGroup = try #require(generatedItems.first(where: { $0.kind == .group }))
        let genChild = try #require(generatedItems.first(where: { $0.parentItemId == genGroup.id }))
        let genDiscount = try #require(generatedItems.first(where: { $0.kind == .dynamicCost }))
        #expect(genGroup.title == "Pack Hébergement 2028")
        #expect(genChild.durationSeconds == 7200)
        #expect(genChild.notes == "Maintenance <i>annuelle</i> 2028\nMonitoring 24/7")
        #expect(genDiscount.percentageDecimal == 10)
        #expect(genDiscount.percentageMode == .subtract)
    }
}

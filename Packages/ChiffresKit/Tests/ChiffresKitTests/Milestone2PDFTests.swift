import XCTest
import PDFKit
@testable import ChiffresCore
@testable import ChiffresPDF
@testable import ChiffresMigration

final class Milestone2PDFTests: XCTestCase {

    func testSwissQRPayloadSpecCompliance() {
        // Uses official SIX Swiss QR-bill specification sample addresses & test IBAN.
        let payload = SwissQRGenerator.buildPayload(.init(
            iban: "CH44 3199 9123 0008 8901 2",
            creditorName: "Robert Schneider AG",
            creditorAddress: "Rue du Lac 1268",
            creditorZip: "2501",
            creditorCity: "Biel",
            creditorCountry: "CH",
            amount: Decimal(string: "1098.00")!,
            currency: "CHF",
            debtorName: "Pia-Maria Rutschmann-Schnyder",
            debtorAddress: "Grosse Marktgasse 28",
            debtorZip: "9400",
            debtorCity: "Rorschach",
            debtorCountry: "CH",
            unstructuredMessage: "Facture 00338"
        ))

        let lines = payload.components(separatedBy: "\r\n")
        XCTAssertEqual(lines.count, 31)
        XCTAssertEqual(lines[0], "SPC")
        XCTAssertEqual(lines[1], "0200")
        XCTAssertEqual(lines[2], "1")
        XCTAssertEqual(lines[3], "CH4431999123000889012")
        XCTAssertEqual(lines[4], "K")
        XCTAssertEqual(lines[5], "Robert Schneider AG")
        XCTAssertEqual(lines[18], "1098.00")
        XCTAssertEqual(lines[19], "CHF")
        XCTAssertEqual(lines[27], "NON")
        XCTAssertEqual(lines[29], "Facture 00338")
        XCTAssertEqual(lines[30], "EPD")
    }

    func testRenderRealMigratedDevisAndHourlyInvoiceAndGrandLivre() throws {
        guard let gtPath = ProcessInfo.processInfo.environment["CHIFFRES_LIVE_GT_PATH"], !gtPath.isEmpty else {
            throw XCTSkip("Set CHIFFRES_LIVE_GT_PATH to run live GrandTotal PDF integration test")
        }
        let gtURL = URL(fileURLWithPath: gtPath)
        guard FileManager.default.fileExists(atPath: gtURL.path) else {
            throw XCTSkip("GrandTotal database not found at CHIFFRES_LIVE_GT_PATH")
        }

        let tmpPkg = FileManager.default.temporaryDirectory.appendingPathComponent("pdf-verify-\(UUID().uuidString).chiffres")
        defer { try? FileManager.default.removeItem(at: tmpPkg) }

        let pkg = try ChiffresPackage(rootURL: tmpPkg)
        defer { pkg.releaseLock() }
        let store = ChiffresStore(package: pkg)
        _ = try GrandTotalMigrator.apply(from: gtURL, package: pkg, store: store)

        let profile = try store.fetchProfile()
        let logoData = pkg.readAsset(relativePath: profile.logoAssetRelPath)
        let sigData = pkg.readAsset(relativePath: profile.signatureAssetRelPath)

        // 1. Render first migrated Estimate
        if let est = try store.fetchDocuments(kind: .estimate, includeArchived: true).first,
           let estLayout = try store.fetchLayout(id: est.layoutId)?.config {
            let estItems = try store.fetchItems(documentId: est.id)
            let estClient = try store.fetchClient(id: est.clientId)
            let estProject = try est.projectId.flatMap { try store.fetchProject(id: $0) }
            let estPDFData = DocumentPDFRenderer.renderPDFData(context: .init(
                document: est,
                items: estItems,
                profile: profile,
                client: estClient,
                project: estProject,
                paymentMethod: nil,
                layout: estLayout,
                logoData: logoData,
                signatureData: sigData
            ))
            let estPDF = try XCTUnwrap(PDFDocument(data: estPDFData))
            XCTAssertGreaterThanOrEqual(estPDF.pageCount, 1)
        }

        // 2. Render first migrated Invoice
        if let inv = try store.fetchDocuments(kind: .invoice, includeArchived: true).first,
           let invLayout = try store.fetchLayout(id: inv.layoutId)?.config {
            let invItems = try store.fetchItems(documentId: inv.id)
            let invClient = try store.fetchClient(id: inv.clientId)
            let invProject = try inv.projectId.flatMap { try store.fetchProject(id: $0) }
            let pm = try store.fetchPaymentMethods().first { $0.id == inv.paymentMethodId }

            let invPDFData = DocumentPDFRenderer.renderPDFData(context: .init(
                document: inv,
                items: invItems,
                profile: profile,
                client: invClient,
                project: invProject,
                paymentMethod: pm,
                layout: invLayout,
                logoData: logoData,
                signatureData: sigData
            ))
            let invPDF = try XCTUnwrap(PDFDocument(data: invPDFData))
            XCTAssertGreaterThanOrEqual(invPDF.pageCount, 1)
        }

        // 3. Render Grand Livre PDF + Fiscal Year Export
        let year = Calendar.current.component(.year, from: Date())
        let cats = try store.fetchExpenseCategories()
        try store.saveExpense(Expense(expenseDate: Date(), label: "Cloud Hosting", categoryId: cats[1].id, amountCHF: 240))
        try store.saveExpense(Expense(expenseDate: Date(), label: "Public Transit Pass", categoryId: cats[3].id, amountCHF: 190))

        let glReport = try GrandLivreEngine.generateReport(store: store, year: year)
        let glPDFData = GrandLivrePDFRenderer.renderPDFData(report: glReport, profile: profile)
        let glPDF = try XCTUnwrap(PDFDocument(data: glPDFData))
        XCTAssertGreaterThanOrEqual(glPDF.pageCount, 1)

        // 4. Test Fiscal Year Bookkeeping Folder Export
        let exportTmp = FileManager.default.temporaryDirectory.appendingPathComponent("fiscal-export-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: exportTmp) }
        let exportRes = try FiscalYearExporter.export(year: year, to: exportTmp, store: store, package: pkg)
        XCTAssertTrue(FileManager.default.fileExists(atPath: exportRes.grandLivrePDFURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: exportRes.grandLivreCSVURL.path))
    }
}

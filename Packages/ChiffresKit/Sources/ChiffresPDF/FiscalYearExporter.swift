import Foundation
import ChiffresCore

public struct FiscalYearExportResult: Sendable {
    public let destinationURL: URL
    public let exportedInvoicePDFCount: Int
    public let exportedReceiptCount: Int
    public let grandLivrePDFURL: URL
    public let grandLivreCSVURL: URL
}

/// Exports a full Swiss fiscal-year bookkeeping folder: PDFs (using frozen snapshots for sent/migrated invoices) + CSVs + Grand Livre PDF.
public enum FiscalYearExporter {
    public static func export(
        year: Int,
        to destinationFolder: URL,
        store: ChiffresStore,
        package: ChiffresPackage?
    ) throws -> FiscalYearExportResult {
        let fm = FileManager.default
        let yearDir = destinationFolder.appendingPathComponent("\(year)", isDirectory: true)
        let invoicesDir = yearDir.appendingPathComponent("Invoices", isDirectory: true)
        try fm.createDirectory(at: invoicesDir, withIntermediateDirectories: true)

        let profile = try store.fetchProfile()
        let clients = Dictionary(uniqueKeysWithValues: try store.fetchClients(includeArchived: true).map { ($0.id, $0) })
        let projects = Dictionary(uniqueKeysWithValues: try store.fetchProjects(includeArchived: true).map { ($0.id, $0) })
        let layouts = Dictionary(uniqueKeysWithValues: try store.fetchLayouts(includeArchived: true).map { ($0.id, $0) })
        let paymentMethods = Dictionary(uniqueKeysWithValues: try store.fetchPaymentMethods().map { ($0.id, $0) })

        let cal = Calendar.current
        let invoices = try store.fetchDocuments(kind: .invoice, includeArchived: false)
            .filter { cal.component(.year, from: $0.issueDate) == year && $0.status != .draft && $0.status != .cancelled }
            .sorted { $0.issueDate < $1.issueDate }

        let logoData = package?.readAsset(relativePath: profile.logoAssetRelPath)
        let sigData = package?.readAsset(relativePath: profile.signatureAssetRelPath)

        var usedNames = Set<String>()
        var exportedCount = 0

        for inv in invoices {
            let client = inv.clientId.flatMap { clients[$0] }
            let project = inv.projectId.flatMap { projects[$0] }
            var filename = GrandLivreEngine.exportFilename(
                document: inv,
                projectName: project?.name,
                clientName: client?.displayName,
                pattern: profile.pdfExportPattern
            )
            if usedNames.contains(filename) {
                let stem = filename.replacingOccurrences(of: ".pdf", with: "")
                filename = "\(stem)_\(inv.number).pdf"
            }
            usedNames.insert(filename)

            let pdfData: Data
            if let frozen = inv.frozenPdfRelPath, let frozenBytes = package?.readAsset(relativePath: frozen) {
                pdfData = frozenBytes
            } else {
                let items = try store.fetchItems(documentId: inv.id)
                let layoutCfg = inv.layoutId.flatMap { layouts[$0]?.config } ?? LayoutConfig()
                let pm = inv.paymentMethodId.flatMap { paymentMethods[$0] }
                let ctx = DocumentRenderContext(
                    document: inv,
                    items: items,
                    profile: profile,
                    client: client,
                    project: project,
                    paymentMethod: pm,
                    layout: layoutCfg,
                    logoData: logoData,
                    signatureData: sigData
                )
                pdfData = DocumentPDFRenderer.renderPDFData(context: ctx)
            }

            try pdfData.write(to: invoicesDir.appendingPathComponent(filename), options: .atomic)
            exportedCount += 1
        }

        // Export expense receipts into <YYYY>/Receipts/
        let yearExpenses = try store.fetchExpenses(year: year)
            .filter(\.countsInAccounting)
            .sorted { $0.expenseDate < $1.expenseDate }
        let allAttachments = (try? store.fetchAllExpenseAttachmentsSafely()) ?? []
        let attachmentsByExpense = Dictionary(grouping: allAttachments, by: \.expenseId)

        var receiptFilenamesByExpenseId: [String: [String]] = [:]
        var exportedReceiptCount = 0
        var usedReceiptNames = Set<String>()
        let receiptsDir = yearDir.appendingPathComponent("Receipts", isDirectory: true)

        for exp in yearExpenses {
            let atts = attachmentsByExpense[exp.id] ?? []
            guard !atts.isEmpty else { continue }
            if !fm.fileExists(atPath: receiptsDir.path) {
                try fm.createDirectory(at: receiptsDir, withIntermediateDirectories: true)
            }
            for (idx, att) in atts.enumerated() {
                guard let data = package?.readAsset(relativePath: att.relativePath) else { continue }
                let day = SwissFormat.isoDay(exp.expenseDate)
                let slug = ChiffresPackage.sanitizeFilenameComponent(exp.label, maxLength: 36)
                let amtStr = exp.amountDecimal.rounded(scale: 2).exactString
                let ext = URL(fileURLWithPath: att.relativePath).pathExtension
                let finalExt = ext.isEmpty ? "pdf" : ext.lowercased()
                let suffix = atts.count > 1 ? "_\(idx + 1)" : ""
                var name = "\(day)_\(slug)_\(amtStr)CHF\(suffix).\(finalExt)"
                var counter = 2
                while usedReceiptNames.contains(name) {
                    name = "\(day)_\(slug)_\(amtStr)CHF\(suffix)_\(counter).\(finalExt)"
                    counter += 1
                }
                usedReceiptNames.insert(name)
                try data.write(to: receiptsDir.appendingPathComponent(name), options: .atomic)
                receiptFilenamesByExpenseId[exp.id, default: []].append(name)
                exportedReceiptCount += 1
            }
        }

        // Write CSVs
        let report = try GrandLivreEngine.generateReport(store: store, year: year)
        let glCSV = GrandLivreEngine.grandLivreCSV(report: report)
        let glCSVURL = yearDir.appendingPathComponent("grand_livre_\(year).csv")
        try glCSV.write(to: glCSVURL, atomically: true, encoding: .utf8)

        let invCSV = try GrandLivreEngine.invoicesCSV(store: store, year: year)
        try invCSV.write(to: yearDir.appendingPathComponent("invoices_\(year).csv"), atomically: true, encoding: .utf8)

        let payCSV = try GrandLivreEngine.paymentsCSV(store: store, year: year)
        try payCSV.write(to: yearDir.appendingPathComponent("payments_\(year).csv"), atomically: true, encoding: .utf8)

        let expCSV = try GrandLivreEngine.expensesCSV(
            store: store,
            year: year,
            receiptFilenamesByExpenseId: receiptFilenamesByExpenseId
        )
        try expCSV.write(to: yearDir.appendingPathComponent("expenses_\(year).csv"), atomically: true, encoding: .utf8)

        // Write Grand Livre PDF
        let glPDFData = GrandLivrePDFRenderer.renderPDFData(report: report, profile: profile)
        let glPDFURL = yearDir.appendingPathComponent("grand_livre_\(year).pdf")
        try glPDFData.write(to: glPDFURL, options: .atomic)

        return FiscalYearExportResult(
            destinationURL: yearDir,
            exportedInvoicePDFCount: exportedCount,
            exportedReceiptCount: exportedReceiptCount,
            grandLivrePDFURL: glPDFURL,
            grandLivreCSVURL: glCSVURL
        )
    }
}

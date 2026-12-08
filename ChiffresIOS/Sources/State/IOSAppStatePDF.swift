import Foundation
import ChiffresCore
import ChiffresPDF

extension IOSAppState {
    func readAttachmentData(_ attachment: ExpenseAttachment) -> Data? {
        guard let packageURL else { return nil }
        return IOSPackageCoordinator.readFileData(relativePath: attachment.relativePath, in: packageURL)
    }

    func resolvedPDFData(for document: BillingDocument, preferFrozen: Bool = true) -> Data? {
        guard let packageURL else { return nil }
        if preferFrozen, document.isLocked, let rel = document.frozenPdfRelPath {
            if let frozen = IOSPackageCoordinator.readFileData(relativePath: rel, in: packageURL) {
                return frozen
            }
        }
        guard let store else { return nil }
        let items = (try? store.fetchItems(documentId: document.id)) ?? []
        let client = clients.first(where: { $0.id == document.clientId })
        let project = projects.first(where: { $0.id == document.projectId })
        let pm = paymentMethods.first(where: { $0.id == document.paymentMethodId })
        let layoutCfg = layouts.first(where: { $0.id == document.layoutId })?.config
            ?? layouts.first(where: { $0.documentKind == document.kind && $0.isDefault })?.config
            ?? LayoutConfig()

        let logoData = IOSPackageCoordinator.readFileData(
            relativePath: layoutCfg.logoAssetRelPath ?? profile.logoAssetRelPath,
            in: packageURL
        )
        let sigData = IOSPackageCoordinator.readFileData(
            relativePath: layoutCfg.signatureAssetRelPath ?? profile.signatureAssetRelPath,
            in: packageURL
        )

        let pkgURL = packageURL
        let ctx = DocumentRenderContext(
            document: document, items: items, profile: profile,
            client: client, project: project, paymentMethod: pm,
            layout: layoutCfg, logoData: logoData, signatureData: sigData,
            assetLoader: { rel in IOSPackageCoordinator.readFileData(relativePath: rel, in: pkgURL) }
        )
        return DocumentPDFRenderer.renderPDFData(context: ctx)
    }

    func exportFilename(for document: BillingDocument) -> String {
        let client = clients.first(where: { $0.id == document.clientId })
        let project = projects.first(where: { $0.id == document.projectId })
        return GrandLivreEngine.exportFilename(
            document: document,
            projectName: project?.name,
            clientName: client?.displayName,
            pattern: profile.pdfExportPattern
        )
    }

    func temporaryExportFileURL(for document: BillingDocument) -> URL? {
        guard let data = resolvedPDFData(for: document, preferFrozen: true) else { return nil }
        let filename = exportFilename(for: document)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ChiffresShare", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(filename)
        try? data.write(to: url, options: .atomic)
        return url
    }
}

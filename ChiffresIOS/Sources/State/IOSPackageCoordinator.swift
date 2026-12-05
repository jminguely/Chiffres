import Foundation
import ChiffresCore

/// Manages security-scoped bookmarks for a `.chiffres` package in iCloud Drive / Files
/// and snapshots `chiffres.sqlite` locally via `NSFileCoordinator` for zero-lock read-only access.
enum IOSPackageCoordinator {
    private static let bookmarkKey = "ChiffresIOS.PackageBookmarkData"
    private static let localDemoFolderName = "LocalDemo.chiffres"

    static func saveBookmark(for url: URL) throws {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let data = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        UserDefaults.standard.set(data, forKey: bookmarkKey)
    }

    static func clearBookmark() {
        UserDefaults.standard.removeObject(forKey: bookmarkKey)
    }

    static func resolveSavedPackageURL() -> URL? {
        guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else { return nil }
        var isStale = false
        guard let url = try? URL(
            resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &isStale
        ) else { return nil }
        if isStale { try? saveBookmark(for: url) }
        return url
    }

    static func withAccess<T>(to packageURL: URL, _ work: (URL) throws -> T) throws -> T {
        let accessed = packageURL.startAccessingSecurityScopedResource()
        defer { if accessed { packageURL.stopAccessingSecurityScopedResource() } }
        return try work(packageURL)
    }

    static func requestDownloadIfNeeded(at url: URL) {
        try? FileManager.default.startDownloadingUbiquitousItem(at: url)
    }

    /// Copies `chiffres.sqlite` via `NSFileCoordinator` into a local cache file and opens it read-only.
    static func openReadOnlySnapshot(of packageURL: URL) throws -> (database: ChiffresDatabase, store: ChiffresStore) {
        let sqliteURL = packageURL.appendingPathComponent("chiffres.sqlite")
        requestDownloadIfNeeded(at: sqliteURL)

        let cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
            .appendingPathComponent("ChiffresSnapshot", isDirectory: true)
        if !FileManager.default.fileExists(atPath: cacheDir.path) {
            try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        }
        let localSnapshotURL = cacheDir.appendingPathComponent("chiffres-readonly.sqlite")

        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordError: NSError?
        var copyError: Error?
        coordinator.coordinate(readingItemAt: sqliteURL, options: .withoutChanges, error: &coordError) { readURL in
            do {
                guard FileManager.default.fileExists(atPath: readURL.path) else {
                    throw NSError(domain: "ChiffresIOS", code: 404, userInfo: [
                        NSLocalizedDescriptionKey: "chiffres.sqlite not found in \(packageURL.lastPathComponent). Wait for iCloud Drive download and pull to refresh."
                    ])
                }
                try Data(contentsOf: readURL).write(to: localSnapshotURL, options: .atomic)
            } catch {
                copyError = error
            }
        }
        if let coordError { throw coordError }
        if let copyError { throw copyError }

        let db = try ChiffresDatabase(path: localSnapshotURL.path, readOnly: true)
        return (db, ChiffresStore(database: db))
    }

    static func readFileData(relativePath: String?, in packageURL: URL) -> Data? {
        guard let relativePath, !relativePath.isEmpty else { return nil }
        let fileURL = packageURL.appendingPathComponent(relativePath)
        requestDownloadIfNeeded(at: fileURL)
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordError: NSError?
        var data: Data?
        coordinator.coordinate(readingItemAt: fileURL, options: .withoutChanges, error: &coordError) { readURL in
            data = try? Data(contentsOf: readURL)
        }
        return data
    }

    static func createLocalSandboxPackage() throws -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let url = docs.appendingPathComponent(localDemoFolderName, isDirectory: true)
        let pkg = try ChiffresPackage(rootURL: url, createIfNeeded: true, readOnly: false)
        let store = ChiffresStore(package: pkg)

        if (try? store.fetchDocuments().isEmpty) == true {
            var profile = try store.fetchProfile()
            profile.organization = "Studio Demo Sàrl"
            profile.firstName = "Julien"
            profile.lastName = "Minguely"
            profile.city = "Fribourg"
            profile.zip = "1700"
            profile.iban = "CH9300762011623852957"
            try store.saveProfile(profile)

            let client = Client(organization: "Atelier Helvetia SA", city: "Lausanne", email: "compta@helvetia.example")
            try store.saveClient(client)

            var inv = try store.createDraftDocument(kind: .invoice, clientId: client.id)
            inv.title = "Refonte site web"
            let item = DocumentItem(documentId: inv.id, sortOrder: 0, kind: .cost, title: "Design & Développement", quantity: 12, unit: "h", unitPrice: 120)
            _ = try store.saveDocument(inv, items: [item])
            _ = try store.markDocumentSent(documentId: inv.id)
        }
        pkg.releaseLock()
        try saveBookmark(for: url)
        return url
    }
}

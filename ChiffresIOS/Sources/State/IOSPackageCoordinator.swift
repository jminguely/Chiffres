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

    private static var snapshotDirectoryURL: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
            .appendingPathComponent("ChiffresSnapshot", isDirectory: true)
    }

    /// Coordinates a read on `packageURL`, `companion-snapshot.sqlite`, and `chiffres.sqlite`
    /// so iOS FileProvider downloads the latest remote revision, then picks whichever SQLite file
    /// has the newer modification date and captures it into a unique immutable local snapshot
    /// alongside `inbox/*.json` in one consistent pass.
    static func openReadOnlySnapshot(
        of packageURL: URL,
        filePresenter: NSFilePresenter? = nil
    ) async throws -> (
        database: ChiffresDatabase,
        store: ChiffresStore,
        snapshotURL: URL,
        inboxEvents: [CompanionInboxEvent],
        sqliteModifiedAt: Date?
    ) {
        let rawSnapURL = packageURL.appendingPathComponent("companion-snapshot.sqlite")
        let rawSqliteURL = packageURL.appendingPathComponent("chiffres.sqlite")
        requestDownloadIfNeeded(at: packageURL)
        requestDownloadIfNeeded(at: rawSnapURL)
        requestDownloadIfNeeded(at: rawSqliteURL)

        let cacheDir = snapshotDirectoryURL
        if !FileManager.default.fileExists(atPath: cacheDir.path) {
            try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        }
        let localSnapshotURL = cacheDir.appendingPathComponent("chiffres-ro-\(UUID().uuidString).sqlite")

        let pkgIntent = NSFileAccessIntent.readingIntent(with: packageURL, options: [])
        let snapIntent = NSFileAccessIntent.readingIntent(with: rawSnapURL, options: [])
        let dbIntent = NSFileAccessIntent.readingIntent(with: rawSqliteURL, options: [])
        let coordinator = NSFileCoordinator(filePresenter: filePresenter)
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1

        let result: (events: [CompanionInboxEvent], modifiedAt: Date?) = try await withCheckedThrowingContinuation { continuation in
            coordinator.coordinate(with: [pkgIntent, snapIntent, dbIntent], queue: queue) { err in
                if let err {
                    continuation.resume(throwing: err)
                    return
                }
                do {
                    let fm = FileManager.default
                    let coordinatedRoot = pkgIntent.url
                    let snapURL = snapIntent.url
                    let sqliteURL = dbIntent.url
                    requestDownloadIfNeeded(at: snapURL)
                    requestDownloadIfNeeded(at: sqliteURL)

                    let hasSnap = fm.fileExists(atPath: snapURL.path)
                    let hasPrimary = fm.fileExists(atPath: sqliteURL.path)
                    guard hasSnap || hasPrimary else {
                        throw NSError(domain: "ChiffresIOS", code: 404, userInfo: [
                            NSLocalizedDescriptionKey: "chiffres.sqlite not found in \(packageURL.lastPathComponent). Wait for iCloud Drive download and pull to refresh."
                        ])
                    }

                    let snapMod = hasSnap ? (try? snapURL.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate : nil
                    let primaryMod = hasPrimary ? (try? sqliteURL.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate : nil

                    let chosenURL: URL
                    let chosenMod: Date?
                    if hasSnap && (!hasPrimary || (snapMod ?? .distantPast) >= (primaryMod ?? .distantPast)) {
                        chosenURL = snapURL
                        chosenMod = snapMod
                    } else {
                        chosenURL = sqliteURL
                        chosenMod = primaryMod
                    }

                    let dbBytes = try Data(contentsOf: chosenURL, options: .uncached)
                    try dbBytes.write(to: localSnapshotURL, options: .atomic)
                    let events = CompanionInbox.readAllEvents(inCoordinatedPackageRoot: coordinatedRoot)
                    continuation.resume(returning: (events, chosenMod))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }

        let db = try ChiffresDatabase(path: localSnapshotURL.path, readOnly: true, immutable: true)
        return (db, ChiffresStore(database: db), localSnapshotURL, result.events, result.modifiedAt)
    }

    /// Removes previous snapshot files in `Caches/ChiffresSnapshot` except the currently active one.
    static func cleanupStaleSnapshots(keeping activeSnapshotURL: URL?) {
        let fm = FileManager.default
        let cacheDir = snapshotDirectoryURL
        guard let files = try? fm.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: nil) else { return }
        let keepName = activeSnapshotURL?.lastPathComponent
        for url in files {
            let name = url.lastPathComponent
            if let keepName, name == keepName { continue }
            try? fm.removeItem(at: url)
        }
    }

    static func iCloudStatusSummary(for packageURL: URL) -> String {
        let keys: Set<URLResourceKey> = [
            .isUbiquitousItemKey,
            .ubiquitousItemIsUploadedKey,
            .ubiquitousItemIsUploadingKey,
            .ubiquitousItemUploadingErrorKey
        ]
        guard let vals = try? packageURL.resourceValues(forKeys: keys) else {
            return "Unknown"
        }
        if vals.isUbiquitousItem != true {
            // FileProvider URLs on iOS often reside in "File Provider Storage" / "Mobile Documents"
            let path = packageURL.path
            if path.contains("Mobile Documents") || path.contains("CloudDocs") || path.contains("File Provider Storage") {
                if vals.ubiquitousItemIsUploading == true { return "Uploading to iCloud…" }
                return "iCloud Drive"
            }
            return "Local on Device (not iCloud)"
        }
        if let err = vals.ubiquitousItemUploadingError {
            return "Upload Error: \(err.localizedDescription)"
        }
        if vals.ubiquitousItemIsUploading == true {
            return "Uploading to iCloud…"
        }
        if vals.ubiquitousItemIsUploaded == true {
            return "iCloud Synced ✓"
        }
        return "Pending iCloud Sync…"
    }

    static func readFileData(relativePath: String?, in packageURL: URL) -> Data? {
        guard let relativePath, !relativePath.isEmpty else { return nil }
        requestDownloadIfNeeded(at: packageURL)
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordError: NSError?
        var data: Data?
        coordinator.coordinate(readingItemAt: packageURL, options: [], error: &coordError) { coordinatedRoot in
            let fileURL = coordinatedRoot.appendingPathComponent(relativePath)
            requestDownloadIfNeeded(at: fileURL)
            data = try? Data(contentsOf: fileURL)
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

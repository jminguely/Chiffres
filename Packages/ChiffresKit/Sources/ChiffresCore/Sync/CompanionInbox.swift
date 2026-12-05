import Foundation

public enum CompanionInbox {
    static let encoder: JSONEncoder = {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        return enc
    }()

    static let decoder: JSONDecoder = {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dec
    }()

    /// Performs an atomic coordinated package modification on `packageRootURL` with `.forMerging`.
    /// Required for `com.apple.package` bundles in iCloud Drive (`FileProvider`) so iOS/macOS
    /// immediately schedules an iCloud upload of the modified package contents.
    public static func mutatePackage(
        at packageRootURL: URL,
        filePresenter: NSFilePresenter? = nil,
        mutation: (URL) throws -> Void
    ) throws {
        try? FileManager.default.startDownloadingUbiquitousItem(at: packageRootURL)
        let coordinator = NSFileCoordinator(filePresenter: filePresenter)
        var coordError: NSError?
        var writeError: Error?
        coordinator.coordinate(writingItemAt: packageRootURL, options: .forMerging, error: &coordError) { coordinatedRoot in
            do {
                try mutation(coordinatedRoot)
                try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: coordinatedRoot.path)
            } catch {
                writeError = error
            }
        }
        if let coordError { throw coordError }
        if let writeError { throw writeError }
    }

    /// Writes zero or more relative files (e.g. receipt PDFs) AND an `inbox/` event JSON
    /// inside a single `.forMerging` coordinated transaction on `packageRootURL`.
    @discardableResult
    public static func writeEventWithFiles(
        _ event: CompanionInboxEvent,
        files: [(data: Data, relativePath: String)] = [],
        toPackageAt packageRootURL: URL,
        filePresenter: NSFilePresenter? = nil
    ) throws -> URL {
        let eventData = try encoder.encode(event)
        let stamp = formatEventTimestamp(event.createdAt)
        let shortId = String(event.eventId.replacingOccurrences(of: "-", with: "").prefix(8)).lowercased()
        let eventRelPath = "inbox/\(stamp)_\(shortId).json"

        var writtenEventURL = packageRootURL.appendingPathComponent(eventRelPath)
        try mutatePackage(at: packageRootURL, filePresenter: filePresenter) { coordinatedRoot in
            let fm = FileManager.default
            for file in files {
                let dest = coordinatedRoot.appendingPathComponent(file.relativePath)
                let dir = dest.deletingLastPathComponent()
                if !fm.fileExists(atPath: dir.path) {
                    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                }
                try file.data.write(to: dest, options: .atomic)
            }

            let evDest = coordinatedRoot.appendingPathComponent(eventRelPath)
            let inboxDir = evDest.deletingLastPathComponent()
            if !fm.fileExists(atPath: inboxDir.path) {
                try fm.createDirectory(at: inboxDir, withIntermediateDirectories: true)
            }
            try eventData.write(to: evDest, options: .atomic)
            writtenEventURL = evDest
        }
        return writtenEventURL
    }

    /// Writes an immutable event JSON file into `<package>/inbox/` via package-level `NSFileCoordinator`.
    @discardableResult
    public static func appendEvent(
        _ event: CompanionInboxEvent,
        toPackageAt packageRootURL: URL,
        filePresenter: NSFilePresenter? = nil
    ) throws -> URL {
        try writeEventWithFiles(event, files: [], toPackageAt: packageRootURL, filePresenter: filePresenter)
    }

    /// Writes a binary file (e.g. receipt PDF or frozen sent PDF) at a relative path inside `.chiffres`.
    @discardableResult
    public static func writePackageFile(
        data: Data,
        relativePath: String,
        inPackageAt packageRootURL: URL
    ) throws -> URL {
        var dest = packageRootURL.appendingPathComponent(relativePath)
        try mutatePackage(at: packageRootURL) { coordinatedRoot in
            let target = coordinatedRoot.appendingPathComponent(relativePath)
            let dir = target.deletingLastPathComponent()
            if !FileManager.default.fileExists(atPath: dir.path) {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            }
            try data.write(to: target, options: .atomic)
            dest = target
        }
        return dest
    }

    /// Lists all event `.json` file URLs inside `inboxDir`, including evicted `.icloud` placeholders.
    public static func listEventFileURLs(in inboxDir: URL) -> [URL] {
        let fm = FileManager.default
        try? fm.startDownloadingUbiquitousItem(at: inboxDir)
        guard fm.fileExists(atPath: inboxDir.path) else { return [] }

        var result: [URL] = []
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordError: NSError?
        coordinator.coordinate(readingItemAt: inboxDir, options: [], error: &coordError) { dirURL in
            result = listEventFileURLsUncoordinated(in: dirURL)
        }
        return result
    }

    /// Enumerates `inboxDir` directly — MUST only be called from inside an already-coordinated
    /// `NSFileCoordinator` block on the package root to avoid forbidden nested coordination.
    static func listEventFileURLsUncoordinated(in inboxDir: URL) -> [URL] {
        let fm = FileManager.default
        try? fm.startDownloadingUbiquitousItem(at: inboxDir)
        guard fm.fileExists(atPath: inboxDir.path) else { return [] }

        let rawURLs = (try? fm.contentsOfDirectory(at: inboxDir, includingPropertiesForKeys: nil, options: [])) ?? []
        var seenPaths = Set<String>()
        var result: [URL] = []
        for url in rawURLs {
            let name = url.lastPathComponent
            if name == ".DS_Store" { continue }
            let resolvedURL: URL
            if name.hasPrefix(".") && name.hasSuffix(".json.icloud") {
                let stripped = String(name.dropFirst(1).dropLast(".icloud".count))
                resolvedURL = inboxDir.appendingPathComponent(stripped)
                try? fm.startDownloadingUbiquitousItem(at: resolvedURL)
            } else if !name.hasPrefix(".") && url.pathExtension.lowercased() == "json" {
                resolvedURL = url
                try? fm.startDownloadingUbiquitousItem(at: resolvedURL)
            } else {
                continue
            }
            if seenPaths.insert(resolvedURL.path).inserted { result.append(resolvedURL) }
        }
        return result
    }

    /// Decodes all `.json` events inside an already-coordinated `.chiffres` package root URL.
    public static func readAllEvents(inCoordinatedPackageRoot coordinatedRoot: URL) -> [CompanionInboxEvent] {
        let inboxDir = coordinatedRoot.appendingPathComponent("inbox", isDirectory: true)
        var events: [CompanionInboxEvent] = []
        for url in listEventFileURLsUncoordinated(in: inboxDir) {
            try? FileManager.default.startDownloadingUbiquitousItem(at: url)
            if let data = try? Data(contentsOf: url),
               let ev = try? decoder.decode(CompanionInboxEvent.self, from: data) {
                events.append(ev)
            }
        }
        return events.sorted {
            $0.createdAt != $1.createdAt ? $0.createdAt < $1.createdAt : $0.eventId < $1.eventId
        }
    }

    /// Coordinates reading on `packageRootURL` so FileProvider pulls the latest `.chiffres` bundle from iCloud,
    /// then decodes all `.json` events inside `<package>/inbox/`.
    public static func readAllEvents(inPackageAt packageRootURL: URL, filePresenter: NSFilePresenter? = nil) -> [CompanionInboxEvent] {
        try? FileManager.default.startDownloadingUbiquitousItem(at: packageRootURL)
        let coordinator = NSFileCoordinator(filePresenter: filePresenter)
        var coordError: NSError?
        var events: [CompanionInboxEvent] = []

        coordinator.coordinate(readingItemAt: packageRootURL, options: [], error: &coordError) { coordinatedRoot in
            events = readAllEvents(inCoordinatedPackageRoot: coordinatedRoot)
        }
        return events
    }

    /// Notifies FileProvider via `.forMerging` on `packageRootURL` that package contents changed.
    public static func notifyPackageModified(at packageRootURL: URL, filePresenter: NSFilePresenter? = nil) {
        try? mutatePackage(at: packageRootURL, filePresenter: filePresenter) { _ in }
    }

    /// Creates a transactionally consistent SQLite backup and writes it atomically to
    /// `<package>/companion-snapshot.sqlite` inside a coordinated `.forMerging` package write.
    /// Because `chiffres.sqlite` is held open and modified in-place by macOS SQLite (often keeping the
    /// exact same inode and byte size), writing a fresh atomic snapshot file reliably triggers
    /// macOS iCloud Drive (`bird` / FileProvider) to upload desktop edits to iOS immediately.
    public static func publishCompanionSnapshot(
        from package: ChiffresPackage,
        filePresenter: NSFilePresenter? = nil
    ) {
        guard !package.isReadOnly else { return }
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("chiffres-companion-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        do {
            try package.database.backup(to: tempURL)
            let data = try Data(contentsOf: tempURL)
            try mutatePackage(at: package.rootURL, filePresenter: filePresenter) { coordinatedRoot in
                let dest = coordinatedRoot.appendingPathComponent("companion-snapshot.sqlite")
                try data.write(to: dest, options: .atomic)
            }
        } catch {
            notifyPackageModified(at: package.rootURL, filePresenter: filePresenter)
        }
    }

    // MARK: - File Coordination Helpers

    private static func formatEventTimestamp(_ date: Date) -> String {
        let df = DateFormatter()
        df.calendar = Calendar(identifier: .gregorian)
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(secondsFromGMT: 0)
        df.dateFormat = "yyyyMMdd-HHmmssSSS"
        return df.string(from: date)
    }

    static func coordinatedWrite(to url: URL, writer: (URL) throws -> Void) throws {
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordError: NSError?
        var writeError: Error?
        coordinator.coordinate(writingItemAt: url, options: .forReplacing, error: &coordError) { targetURL in
            do { try writer(targetURL) } catch { writeError = error }
        }
        if let coordError { throw coordError }
        if let writeError { throw writeError }
    }

    static func coordinatedReadData(at url: URL) -> Data? {
        try? FileManager.default.startDownloadingUbiquitousItem(at: url)
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordError: NSError?
        var result: Data?
        coordinator.coordinate(readingItemAt: url, options: [], error: &coordError) { targetURL in
            result = try? Data(contentsOf: targetURL)
        }
        return result
    }

    static func coordinatedDelete(at url: URL) throws {
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordError: NSError?
        var removeError: Error?
        coordinator.coordinate(writingItemAt: url, options: .forDeleting, error: &coordError) { targetURL in
            do {
                if FileManager.default.fileExists(atPath: targetURL.path) {
                    try FileManager.default.removeItem(at: targetURL)
                }
            } catch { removeError = error }
        }
        if let coordError { throw coordError }
        if let removeError { throw removeError }
    }
}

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

    /// Writes an immutable event JSON file into `<package>/inbox/` via `NSFileCoordinator`.
    @discardableResult
    public static func appendEvent(
        _ event: CompanionInboxEvent,
        toPackageAt packageRootURL: URL
    ) throws -> URL {
        let inboxDir = packageRootURL.appendingPathComponent("inbox", isDirectory: true)
        let data = try encoder.encode(event)
        let stamp = formatEventTimestamp(event.createdAt)
        let shortId = String(event.eventId.replacingOccurrences(of: "-", with: "").prefix(8)).lowercased()
        let fileURL = inboxDir.appendingPathComponent("\(stamp)_\(shortId).json")

        try coordinatedWrite(to: fileURL) { targetURL in
            let dir = targetURL.deletingLastPathComponent()
            if !FileManager.default.fileExists(atPath: dir.path) {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            }
            try data.write(to: targetURL, options: .atomic)
        }
        return fileURL
    }

    /// Writes a binary file (e.g. receipt PDF or frozen sent PDF) at a relative path inside `.chiffres`.
    @discardableResult
    public static func writePackageFile(
        data: Data,
        relativePath: String,
        inPackageAt packageRootURL: URL
    ) throws -> URL {
        let dest = packageRootURL.appendingPathComponent(relativePath)
        try coordinatedWrite(to: dest) { targetURL in
            let dir = targetURL.deletingLastPathComponent()
            if !FileManager.default.fileExists(atPath: dir.path) {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            }
            try data.write(to: targetURL, options: .atomic)
        }
        return dest
    }

    /// Reads all valid `.json` events currently sitting in `<package>/inbox/`, sorted chronologically.
    public static func readAllEvents(inPackageAt packageRootURL: URL) -> [CompanionInboxEvent] {
        let inboxDir = packageRootURL.appendingPathComponent("inbox", isDirectory: true)
        let fm = FileManager.default
        guard fm.fileExists(atPath: inboxDir.path) else { return [] }

        var urls: [URL] = []
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordError: NSError?
        coordinator.coordinate(readingItemAt: inboxDir, options: .withoutChanges, error: &coordError) { dirURL in
            urls = (try? fm.contentsOfDirectory(
                at: dirURL,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )) ?? []
        }

        var events: [CompanionInboxEvent] = []
        for url in urls where url.pathExtension.lowercased() == "json" {
            if let data = coordinatedReadData(at: url),
               let ev = try? decoder.decode(CompanionInboxEvent.self, from: data) {
                events.append(ev)
            }
        }
        return events.sorted {
            if $0.createdAt != $1.createdAt { return $0.createdAt < $1.createdAt }
            return $0.eventId < $1.eventId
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
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordError: NSError?
        var result: Data?
        coordinator.coordinate(readingItemAt: url, options: .withoutChanges, error: &coordError) { targetURL in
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

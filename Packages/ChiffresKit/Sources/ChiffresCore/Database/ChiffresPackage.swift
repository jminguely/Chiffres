import Foundation

public struct PackageManifest: Codable, Sendable {
    public var packageId: String
    public var schemaVersion: Int
    public var createdAt: Date
    public var appName: String

    public init(
        packageId: String = UUID().uuidString,
        schemaVersion: Int = 1,
        createdAt: Date = Date(),
        appName: String = "Chiffres"
    ) {
        self.packageId = packageId
        self.schemaVersion = schemaVersion
        self.createdAt = createdAt
        self.appName = appName
    }
}

public struct PackageLockInfo: Codable, Sendable {
    public var hostName: String
    public var pid: Int32
    public var openedAt: Date

    public init(hostName: String = Host.current().localizedName ?? "Mac", pid: Int32 = ProcessInfo.processInfo.processIdentifier, openedAt: Date = Date()) {
        self.hostName = hostName
        self.pid = pid
        self.openedAt = openedAt
    }
}

/// Manages a portable `.chiffres` package folder that can safely live anywhere (e.g. ~/Documents/Work or iCloud Drive).
public final class ChiffresPackage: Sendable {
    public let rootURL: URL
    public let databaseURL: URL
    public let assetsURL: URL
    public let migratedPDFsURL: URL
    public let sentPDFsURL: URL
    public let backupsURL: URL
    public let manifestURL: URL
    public let lockURL: URL
    public let database: ChiffresDatabase
    public let foreignLockWarning: PackageLockInfo?

    public init(rootURL: URL, createIfNeeded: Bool = true) throws {
        let fm = FileManager.default
        self.rootURL = rootURL
        self.databaseURL = rootURL.appendingPathComponent("chiffres.sqlite")
        self.assetsURL = rootURL.appendingPathComponent("assets", isDirectory: true)
        self.migratedPDFsURL = rootURL.appendingPathComponent("pdfs/migrated", isDirectory: true)
        self.sentPDFsURL = rootURL.appendingPathComponent("pdfs/sent", isDirectory: true)
        self.backupsURL = rootURL.appendingPathComponent("backups", isDirectory: true)
        self.manifestURL = rootURL.appendingPathComponent("manifest.json")
        self.lockURL = rootURL.appendingPathComponent(".chiffres-lock.json")

        if createIfNeeded {
            for dir in [rootURL, assetsURL, migratedPDFsURL, sentPDFsURL, backupsURL] {
                if !fm.fileExists(atPath: dir.path) {
                    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                }
            }
            if !fm.fileExists(atPath: manifestURL.path) {
                let data = try JSONEncoder.prettyISO.encode(PackageManifest())
                try data.write(to: manifestURL, options: .atomic)
            }
        }

        // Check for active lock from another machine
        var detectedWarning: PackageLockInfo? = nil
        if let lockData = try? Data(contentsOf: lockURL),
           let existingLock = try? JSONDecoder.iso.decode(PackageLockInfo.self, from: lockData) {
            let currentHost = Host.current().localizedName ?? "Mac"
            let currentPid = ProcessInfo.processInfo.processIdentifier
            if existingLock.hostName != currentHost || existingLock.pid != currentPid {
                // Only warn if recent (< 24h)
                if Date().timeIntervalSince(existingLock.openedAt) < 86_400 {
                    detectedWarning = existingLock
                }
            }
        }
        self.foreignLockWarning = detectedWarning

        // Write our own lock marker
        if let lockData = try? JSONEncoder.prettyISO.encode(PackageLockInfo()) {
            try? lockData.write(to: lockURL, options: .atomic)
        }

        self.database = try ChiffresDatabase(path: databaseURL.path)
        performDailyBackupIfNeeded()
    }

    /// Resolves a package-relative path (e.g. `assets/logo.pdf` or `pdfs/sent/00348.pdf`) to an absolute URL.
    public func resolve(relativePath: String) -> URL {
        rootURL.appendingPathComponent(relativePath)
    }

    /// Saves binary data to a relative path inside the package atomically.
    @discardableResult
    public func writeAsset(data: Data, relativePath: String) throws -> String {
        let dest = resolve(relativePath: relativePath)
        let dir = dest.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: dir.path) {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        try data.write(to: dest, options: .atomic)
        return relativePath
    }

    public func readAsset(relativePath: String?) -> Data? {
        guard let relativePath, !relativePath.isEmpty else { return nil }
        return try? Data(contentsOf: resolve(relativePath: relativePath))
    }

    /// Releases the lock file cleanly on app termination.
    public func releaseLock() {
        try? FileManager.default.removeItem(at: lockURL)
    }

    /// Creates at most one rolling backup per calendar day and retains the last 14 snapshots.
    public func performDailyBackupIfNeeded(maxBackups: Int = 14) {
        let dayStr = SwissFormat.isoDay(Date())
        let backupFile = backupsURL.appendingPathComponent("chiffres-\(dayStr).sqlite")
        let fm = FileManager.default
        guard !fm.fileExists(atPath: backupFile.path) else { return }

        do {
            try database.backup(to: backupFile)
            // Prune old daily backups (leave pre-update snapshots untouched)
            let existing = (try? fm.contentsOfDirectory(at: backupsURL, includingPropertiesForKeys: nil)) ?? []
            let sorted = existing
                .filter { $0.pathExtension == "sqlite" && !$0.lastPathComponent.hasPrefix("chiffres-pre-update-") }
                .sorted { $0.lastPathComponent > $1.lastPathComponent }
            if sorted.count > maxBackups {
                for stale in sorted.dropFirst(maxBackups) {
                    try? fm.removeItem(at: stale)
                }
            }
        } catch {
            // Backup failure shouldn't block opening the app
        }
    }

    /// Creates an immediate timestamped snapshot right before applying an in-app update.
    /// Retains the most recent `maxPreUpdateBackups` snapshots.
    @discardableResult
    public func performPreUpdateBackup(maxPreUpdateBackups: Int = 5) -> URL? {
        let fm = FileManager.default
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        let stamp = formatter.string(from: Date())
        let backupFile = backupsURL.appendingPathComponent("chiffres-pre-update-\(stamp).sqlite")

        do {
            try database.backup(to: backupFile)
            let existing = (try? fm.contentsOfDirectory(at: backupsURL, includingPropertiesForKeys: nil)) ?? []
            let sorted = existing
                .filter { $0.pathExtension == "sqlite" && $0.lastPathComponent.hasPrefix("chiffres-pre-update-") }
                .sorted { $0.lastPathComponent > $1.lastPathComponent }
            if sorted.count > maxPreUpdateBackups {
                for stale in sorted.dropFirst(maxPreUpdateBackups) {
                    try? fm.removeItem(at: stale)
                }
            }
            return backupFile
        } catch {
            return nil
        }
    }
}

private extension JSONEncoder {
    static var prettyISO: JSONEncoder {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        return enc
    }
}

private extension JSONDecoder {
    static var iso: JSONDecoder {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dec
    }
}

import Foundation
import GRDB

public extension CompanionInbox {
    /// Default retention window (7 days) before pruning already-applied `.json` event files.
    /// Keeping applied files briefly ensures iOS never loses visibility of an item if iCloud Drive
    /// propagates file deletions faster than the updated `chiffres.sqlite`.
    static let defaultPruneRetentionSeconds: TimeInterval = 7 * 86_400

    /// Ingests all unapplied `inbox/` events into `chiffres.sqlite` (run by macOS on open, activation, and live watch).
    @discardableResult
    static func ingestPendingEvents(
        from package: ChiffresPackage,
        store: ChiffresStore,
        filePresenter: NSFilePresenter? = nil,
        pruneAppliedOlderThan retentionSeconds: TimeInterval = defaultPruneRetentionSeconds
    ) throws -> CompanionInboxIngestionReport {
        guard !package.isReadOnly else { return .empty }

        // Harvest any iCloud Drive conflict versions of the `.chiffres` bundle first so zero companion items are ever lost
        harvestConflictVersionsIfNeeded(for: package, filePresenter: filePresenter)

        // Coordinate a read on `package.rootURL` so FileProvider materializes any newly uploaded package revision
        try? FileManager.default.startDownloadingUbiquitousItem(at: package.rootURL)
        var decoded: [(url: URL, event: CompanionInboxEvent)] = []
        var failedCount = 0
        let coordinator = NSFileCoordinator(filePresenter: filePresenter)
        var coordError: NSError?
        coordinator.coordinate(readingItemAt: package.rootURL, options: [], error: &coordError) { coordinatedRoot in
            let inboxDir = coordinatedRoot.appendingPathComponent("inbox", isDirectory: true)
            for url in listEventFileURLsUncoordinated(in: inboxDir) {
                try? FileManager.default.startDownloadingUbiquitousItem(at: url)
                if let data = try? Data(contentsOf: url),
                   let ev = try? decoder.decode(CompanionInboxEvent.self, from: data) {
                    decoded.append((url, ev))
                } else {
                    failedCount += 1
                }
            }
        }
        guard !decoded.isEmpty || failedCount > 0 else { return .empty }

        decoded.sort {
            $0.event.createdAt != $1.event.createdAt ? $0.event.createdAt < $1.event.createdAt : $0.event.eventId < $1.event.eventId
        }

        var applied = 0, skipped = 0, expCount = 0, payCount = 0, sentCount = 0, timeCount = 0
        var staleURLsToPrune: [URL] = []
        let now = Date()

        for pair in decoded {
            let ev = pair.event
            let outcome: (applied: Bool, shouldPrune: Bool, exp: Int, pay: Int, sent: Int, time: Int) = try store.database.dbQueue.write { db in
                if let existing = try AppliedInboxEvent.fetchOne(db, key: ev.eventId) {
                    var shouldPrune = now.timeIntervalSince(existing.appliedAt) >= retentionSeconds
                    if !shouldPrune {
                        switch ev.payload {
                        case .upsertExpense(let exp, _):
                            if try Expense.fetchOne(db, key: exp.id) == nil { shouldPrune = true }
                        case .deleteExpense(let expId):
                            if try Expense.fetchOne(db, key: expId) == nil { shouldPrune = true }
                        case .upsertTimeEntry(let entry):
                            if try TimeEntry.fetchOne(db, key: entry.id) == nil { shouldPrune = true }
                        case .deleteTimeEntry(let entryId):
                            if try TimeEntry.fetchOne(db, key: entryId) == nil { shouldPrune = true }
                        default:
                            break
                        }
                    }
                    return (false, shouldPrune, 0, 0, 0, 0)
                }
                let delta = try applyInboxEvent(ev, in: db)
                try AppliedInboxEvent(eventId: ev.eventId, kind: ev.payload.kindName, deviceName: ev.deviceName, appliedAt: now).insert(db)
                return (true, retentionSeconds <= 0, delta.exp, delta.pay, delta.sent, delta.time)
            }
            if outcome.applied {
                applied += 1; expCount += outcome.exp; payCount += outcome.pay; sentCount += outcome.sent; timeCount += outcome.time
            } else {
                skipped += 1
            }
            if outcome.shouldPrune {
                staleURLsToPrune.append(pair.url)
            }
        }

        if !staleURLsToPrune.isEmpty {
            try? mutatePackage(at: package.rootURL, filePresenter: filePresenter) { coordinatedRoot in
                let inboxDir = coordinatedRoot.appendingPathComponent("inbox", isDirectory: true)
                for url in staleURLsToPrune {
                    let target = inboxDir.appendingPathComponent(url.lastPathComponent)
                    if FileManager.default.fileExists(atPath: target.path) {
                        try? FileManager.default.removeItem(at: target)
                    }
                }
            }
        }

        if applied > 0 {
            publishCompanionSnapshot(from: package, filePresenter: filePresenter)
        }

        return CompanionInboxIngestionReport(
            appliedCount: applied,
            skippedAlreadyAppliedCount: skipped,
            failedCount: failedCount,
            appliedExpensesCount: expCount,
            appliedPaymentsCount: payCount,
            appliedSentDocsCount: sentCount,
            appliedTimeEntriesCount: timeCount
        )
    }

    /// If iCloud Drive ever produced a package conflict version (`NSFileVersion`) when Mac and iPhone
    /// modified `.chiffres` simultaneously, salvage any missing `inbox/*.json`, `receipts/**`, and `pdfs/sent/**`
    /// files into the live package and mark the conflict resolved.
    private static func harvestConflictVersionsIfNeeded(
        for package: ChiffresPackage,
        filePresenter: NSFilePresenter? = nil
    ) {
        guard let versions = NSFileVersion.otherVersionsOfItem(at: package.rootURL), !versions.isEmpty else { return }
        let fm = FileManager.default
        var salvagedFiles: [(src: URL, relPath: String)] = []
        for version in versions {
            let vRoot = version.url
            for subdir in ["inbox", "receipts", "pdfs/sent"] {
                let srcBase = vRoot.appendingPathComponent(subdir, isDirectory: true)
                guard fm.fileExists(atPath: srcBase.path),
                      let enumerator = fm.enumerator(at: srcBase, includingPropertiesForKeys: [.isRegularFileKey]) else { continue }
                for case let srcFile as URL in enumerator {
                    guard (try? srcFile.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
                    let relFromSubdir = srcFile.path.replacingOccurrences(of: srcBase.path + "/", with: "")
                    let relPath = "\(subdir)/\(relFromSubdir)"
                    let destFile = package.rootURL.appendingPathComponent(relPath)
                    if !fm.fileExists(atPath: destFile.path) {
                        salvagedFiles.append((srcFile, relPath))
                    }
                }
            }
        }
        if !salvagedFiles.isEmpty {
            try? mutatePackage(at: package.rootURL, filePresenter: filePresenter) { coordinatedRoot in
                for item in salvagedFiles {
                    let destFile = coordinatedRoot.appendingPathComponent(item.relPath)
                    if !fm.fileExists(atPath: destFile.path) {
                        try? fm.createDirectory(at: destFile.deletingLastPathComponent(), withIntermediateDirectories: true)
                        try? fm.copyItem(at: item.src, to: destFile)
                    }
                }
            }
        }
        for version in versions {
            version.isResolved = true
        }
        try? NSFileVersion.removeOtherVersionsOfItem(at: package.rootURL)
    }
}

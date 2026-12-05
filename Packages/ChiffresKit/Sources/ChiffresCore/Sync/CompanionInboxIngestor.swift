import Foundation
import GRDB

public extension CompanionInbox {
    /// Ingests all unapplied `inbox/` events into `chiffres.sqlite` (run by macOS on open and activation).
    @discardableResult
    static func ingestPendingEvents(
        from package: ChiffresPackage,
        store: ChiffresStore
    ) throws -> CompanionInboxIngestionReport {
        guard !package.isReadOnly else { return .empty }
        let fm = FileManager.default
        let inboxDir = package.inboxURL
        guard fm.fileExists(atPath: inboxDir.path) else { return .empty }

        var fileURLs: [URL] = []
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordError: NSError?
        coordinator.coordinate(readingItemAt: inboxDir, options: .withoutChanges, error: &coordError) { dirURL in
            fileURLs = (try? fm.contentsOfDirectory(at: dirURL, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        }

        var decoded: [(url: URL, event: CompanionInboxEvent)] = []
        var failedCount = 0
        for url in fileURLs where url.pathExtension.lowercased() == "json" {
            if let data = coordinatedReadData(at: url),
               let ev = try? decoder.decode(CompanionInboxEvent.self, from: data) {
                decoded.append((url, ev))
            } else {
                failedCount += 1
            }
        }
        decoded.sort {
            $0.event.createdAt != $1.event.createdAt ? $0.event.createdAt < $1.event.createdAt : $0.event.eventId < $1.event.eventId
        }

        var applied = 0, skipped = 0, expCount = 0, payCount = 0, sentCount = 0
        var processedURLs: [URL] = []

        for pair in decoded {
            let ev = pair.event
            let counts: (Bool, Int, Int, Int) = try store.database.dbQueue.write { db in
                if try AppliedInboxEvent.fetchOne(db, key: ev.eventId) != nil { return (false, 0, 0, 0) }
                let delta = try applyInboxEvent(ev, in: db)
                try AppliedInboxEvent(eventId: ev.eventId, kind: ev.payload.kindName, deviceName: ev.deviceName).insert(db)
                return (true, delta.0, delta.1, delta.2)
            }
            if counts.0 {
                applied += 1; expCount += counts.1; payCount += counts.2; sentCount += counts.3
            } else {
                skipped += 1
            }
            processedURLs.append(pair.url)
        }

        for url in processedURLs { try? coordinatedDelete(at: url) }

        return CompanionInboxIngestionReport(
            appliedCount: applied,
            skippedAlreadyAppliedCount: skipped,
            failedCount: failedCount,
            appliedExpensesCount: expCount,
            appliedPaymentsCount: payCount,
            appliedSentDocsCount: sentCount
        )
    }
}

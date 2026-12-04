import Foundation
import Testing
@testable import ChiffresCore

@Suite("Time Log Management & Editing")
struct TimeLogManagementTests {

    @Test("SwissFormat parses flexible duration strings and formats editable H:MM inputs")
    func durationParsingAndFormatting() {
        #expect(SwissFormat.parseDurationSeconds("1:30") == 5400)
        #expect(SwissFormat.parseDurationSeconds("01:30") == 5400)
        #expect(SwissFormat.parseDurationSeconds("0:45") == 2700)
        #expect(SwissFormat.parseDurationSeconds(":30") == 1800)
        #expect(SwissFormat.parseDurationSeconds("10:05") == 36300)

        #expect(SwissFormat.parseDurationSeconds("1h30") == 5400)
        #expect(SwissFormat.parseDurationSeconds("1h 30m") == 5400)
        #expect(SwissFormat.parseDurationSeconds("1h30min") == 5400)
        #expect(SwissFormat.parseDurationSeconds("2h") == 7200)
        #expect(SwissFormat.parseDurationSeconds("1.5h") == 5400)
        #expect(SwissFormat.parseDurationSeconds("1,5h") == 5400)

        #expect(SwissFormat.parseDurationSeconds("45m") == 2700)
        #expect(SwissFormat.parseDurationSeconds("45 min") == 2700)
        #expect(SwissFormat.parseDurationSeconds("90mins") == 5400)

        #expect(SwissFormat.parseDurationSeconds("1.5") == 5400)
        #expect(SwissFormat.parseDurationSeconds("1,5") == 5400)
        #expect(SwissFormat.parseDurationSeconds("2") == 7200)
        #expect(SwissFormat.parseDurationSeconds("0.25") == 900)

        // Invalid / zero / negative inputs
        #expect(SwissFormat.parseDurationSeconds("") == nil)
        #expect(SwissFormat.parseDurationSeconds("   ") == nil)
        #expect(SwissFormat.parseDurationSeconds("0") == nil)
        #expect(SwissFormat.parseDurationSeconds("0:00") == nil)
        #expect(SwissFormat.parseDurationSeconds("-1:30") == nil)
        #expect(SwissFormat.parseDurationSeconds("-1.5") == nil)
        #expect(SwissFormat.parseDurationSeconds("abc") == nil)
        #expect(SwissFormat.parseDurationSeconds("1:abc") == nil)
        #expect(SwissFormat.parseDurationSeconds("1:2:3") == nil)
        #expect(SwissFormat.parseDurationSeconds("1h30x") == nil)

        // Editable input formatting
        #expect(SwissFormat.durationInput(5400) == "1:30")
        #expect(SwissFormat.durationInput(2700) == "0:45")
        #expect(SwissFormat.durationInput(36000) == "10:00")
        #expect(SwissFormat.durationInput(0) == "0:00")
    }

    @Test("Editing unbilled time entries validates inputs and clears mismatched projects on client change")
    func editUnbilledTimeEntry() throws {
        let db = try ChiffresDatabase.inMemory()
        let store = ChiffresStore(database: db)

        let clientA = Client(organization: "Atelier Alpha")
        let clientB = Client(organization: "Studio Beta")
        try store.saveClient(clientA)
        try store.saveClient(clientB)

        let projA = Project(clientId: clientA.id, name: "Site Web")
        try store.saveProject(projA)

        let d1 = SwissFormat.parseISODay("2026-07-01")!
        let d2 = SwissFormat.parseISODay("2026-07-04")!
        let entry = TimeEntry(
            clientId: clientA.id,
            projectId: projA.id,
            workDate: d1,
            durationSeconds: 3600,
            hourlyRate: 120,
            description: "Initial setup"
        )
        try store.saveTimeEntry(entry)

        // Valid update (including moving to Client B — should clear Client A's project)
        var edited = entry
        edited.clientId = clientB.id
        edited.workDate = d2
        edited.durationSeconds = 5400
        edited.hourlyRate = "140"
        edited.description = "  Refactored layout  "

        let saved = try store.updateTimeEntry(edited)
        #expect(saved.clientId == clientB.id)
        #expect(saved.projectId == nil)
        #expect(saved.workDate == d2)
        #expect(saved.durationSeconds == 5400)
        #expect(saved.hourlyRateDecimal == 140)
        #expect(saved.description == "Refactored layout")
        #expect(saved.estimatedAmount == 210)

        let reloaded = try #require(try store.fetchTimeEntry(id: entry.id))
        #expect(reloaded.description == "Refactored layout")
        #expect(reloaded.projectId == nil)

        // Validation guards
        var badDesc = saved
        badDesc.description = "   "
        #expect(throws: ChiffresError.self) {
            _ = try store.updateTimeEntry(badDesc)
        }

        var badDur = saved
        badDur.durationSeconds = 0
        #expect(throws: ChiffresError.self) {
            _ = try store.updateTimeEntry(badDur)
        }

        var badRate = saved
        badRate.hourlyRate = "-10"
        #expect(throws: ChiffresError.self) {
            _ = try store.updateTimeEntry(badRate)
        }
    }

    @Test("Draft-billed entries sync edits to the draft invoice, unbill cleanly, and locked-billed entries stay protected")
    func billedEntrySyncUnbillAndLockProtection() throws {
        let db = try ChiffresDatabase.inMemory()
        let store = ChiffresStore(database: db)

        let clientA = Client(organization: "ScreenForm Sàrl")
        let clientB = Client(organization: "Other Client")
        try store.saveClient(clientA)
        try store.saveClient(clientB)

        let d1 = SwissFormat.parseISODay("2026-08-10")!
        let d2 = SwissFormat.parseISODay("2026-08-12")!
        let d3 = SwissFormat.parseISODay("2026-08-15")!

        let e1 = TimeEntry(clientId: clientA.id, workDate: d1, durationSeconds: 5400, hourlyRate: 120, description: "Header fix")
        let e2 = TimeEntry(clientId: clientA.id, workDate: d2, durationSeconds: 3600, hourlyRate: 120, description: "SEO tags")
        try store.saveTimeEntry(e1)
        try store.saveTimeEntry(e2)

        // Bill both entries to a new draft invoice (1.5h + 1h = 2.5h @ 120 = 300 CHF)
        let draftInv = try store.billTimeEntries(entryIds: [e1.id, e2.id], groupTitle: "Développement web")
        #expect(draftInv.totalDecimal == 300)

        // Deleting a billed entry must fail
        #expect(throws: ChiffresError.self) {
            try store.deleteTimeEntry(id: e1.id)
        }

        // Moving a draft-billed entry to another client must fail
        var wrongClient = try #require(try store.fetchTimeEntry(id: e1.id))
        wrongClient.clientId = clientB.id
        #expect(throws: ChiffresError.self) {
            _ = try store.updateTimeEntry(wrongClient)
        }

        // Editing duration, rate, date & description on draft-billed entry syncs invoice line and recalculates totals
        var editedE1 = try #require(try store.fetchTimeEntry(id: e1.id))
        editedE1.workDate = d3
        editedE1.durationSeconds = 7200 // 2h
        editedE1.hourlyRate = "150"
        editedE1.description = "Header & responsive nav"
        _ = try store.updateTimeEntry(editedE1, syncLinkedDraftInvoice: true)

        let syncedInv = try #require(try store.fetchDocument(id: draftInv.id))
        #expect(syncedInv.totalDecimal == 420) // 2h * 150 + 1h * 120 = 420

        let itemsAfterEdit = try store.fetchItems(documentId: draftInv.id)
        let child1 = try #require(itemsAfterEdit.first(where: { $0.id == editedE1.billedDocumentItemId }))
        #expect(child1.durationSeconds == 7200)
        #expect(child1.unitPriceDecimal == 150)
        #expect(child1.notes == "- 15.08.26 - Header & responsive nav")

        // Unbill e1 -> removes e1 child item, keeps group + e2, recalculates invoice to 120 CHF
        let unbilledCount1 = try store.unbillTimeEntries(ids: [e1.id], removeFromInvoice: true)
        #expect(unbilledCount1 == 1)

        let e1AfterUnbill = try #require(try store.fetchTimeEntry(id: e1.id))
        #expect(!e1AfterUnbill.isBilled)
        #expect(e1AfterUnbill.billedDocumentId == nil)
        #expect(e1AfterUnbill.billedDocumentItemId == nil)

        let invAfterFirstUnbill = try #require(try store.fetchDocument(id: draftInv.id))
        #expect(invAfterFirstUnbill.totalDecimal == 120)
        #expect(try store.fetchItems(documentId: draftInv.id).count == 2) // 1 group + 1 child

        // Unbill e2 -> removes last child AND cleans up empty parent group
        let unbilledCount2 = try store.unbillTimeEntries(ids: [e2.id], removeFromInvoice: true)
        #expect(unbilledCount2 == 1)

        let invAfterSecondUnbill = try #require(try store.fetchDocument(id: draftInv.id))
        #expect(invAfterSecondUnbill.totalDecimal == 0)
        #expect(try store.fetchItems(documentId: draftInv.id).isEmpty)

        // Re-bill e1 and lock the invoice
        let lockedInv = try store.billTimeEntries(entryIds: [e1.id], groupTitle: "Développement web")
        _ = try store.markDocumentSent(documentId: lockedInv.id)

        // Editing or unbilling on a locked invoice must fail
        var lockedEntry = try #require(try store.fetchTimeEntry(id: e1.id))
        lockedEntry.description = "Sneaky edit"
        #expect(throws: ChiffresError.self) {
            _ = try store.updateTimeEntry(lockedEntry)
        }
        #expect(throws: ChiffresError.self) {
            _ = try store.unbillTimeEntries(ids: [e1.id])
        }

        // Duplicating a locked-billed entry creates a fresh unbilled copy
        let duplicated = try store.duplicateTimeEntry(id: e1.id, workDate: d2)
        #expect(duplicated.id != e1.id)
        #expect(!duplicated.isBilled)
        #expect(duplicated.workDate == d2)
        #expect(duplicated.description == "Header & responsive nav")
        #expect(duplicated.durationSeconds == 7200)
    }

    @Test("Bulk edit, bulk delete, and multi-client billing guard work atomically")
    func bulkManageAndMultiClientBillingGuard() throws {
        let db = try ChiffresDatabase.inMemory()
        let store = ChiffresStore(database: db)

        let clientA = Client(organization: "Client A")
        let clientB = Client(organization: "Client B")
        try store.saveClient(clientA)
        try store.saveClient(clientB)

        let projA = Project(clientId: clientA.id, name: "Project A")
        let projB = Project(clientId: clientB.id, name: "Project B")
        try store.saveProject(projA)
        try store.saveProject(projB)

        let d1 = SwissFormat.parseISODay("2026-09-01")!
        let d2 = SwissFormat.parseISODay("2026-09-05")!

        let e1 = TimeEntry(clientId: clientA.id, projectId: projA.id, workDate: d1, durationSeconds: 3600, hourlyRate: 120, description: "Task 1")
        let e2 = TimeEntry(clientId: clientB.id, projectId: projB.id, workDate: d1, durationSeconds: 1800, hourlyRate: 110, description: "Task 2")
        try store.saveTimeEntry(e1)
        try store.saveTimeEntry(e2)

        // Billing entries from multiple clients together must throw
        #expect(throws: ChiffresError.self) {
            _ = try store.billTimeEntries(entryIds: [e1.id, e2.id], groupTitle: "Dev")
        }

        // Bulk reassign both entries to Client B + Project B + 135 CHF/h + new date
        let updated = try store.bulkUpdateTimeEntries(
            ids: [e1.id, e2.id],
            clientId: clientB.id,
            projectId: .some(projB.id),
            hourlyRate: 135,
            workDate: d2
        )
        #expect(updated == 2)

        let fetched1 = try #require(try store.fetchTimeEntry(id: e1.id))
        let fetched2 = try #require(try store.fetchTimeEntry(id: e2.id))
        #expect(fetched1.clientId == clientB.id)
        #expect(fetched1.projectId == projB.id)
        #expect(fetched1.hourlyRateDecimal == 135)
        #expect(fetched1.workDate == d2)
        #expect(fetched2.hourlyRateDecimal == 135)

        // Explicit project clear (.some(nil))
        _ = try store.bulkUpdateTimeEntries(ids: [e1.id], projectId: .some(nil))
        let cleared = try #require(try store.fetchTimeEntry(id: e1.id))
        #expect(cleared.projectId == nil)

        // Bulk delete both entries
        let deleted = try store.deleteTimeEntries(ids: [e1.id, e2.id])
        #expect(deleted == 2)
        #expect(try store.fetchTimeEntries().isEmpty)
    }
}

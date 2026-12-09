import Foundation
import Testing
@testable import ChiffresCore

@Suite("Document List Grouping")
struct DocumentGroupingTests {

    @Test("Section ordering and default collapse state for invoices and estimates")
    func sectionOrderAndDefaultCollapse() {
        let invoiceOrder = DocumentListSection.orderedSections(for: .invoice)
        #expect(invoiceOrder == [.overdue, .draft, .open, .paid, .cancelled])
        #expect(DocumentListSection.defaultCollapsedSections(for: .invoice) == [.cancelled])

        let estimateOrder = DocumentListSection.orderedSections(for: .estimate)
        #expect(estimateOrder == [.draft, .open, .validated, .declined, .expired])
        #expect(DocumentListSection.defaultCollapsedSections(for: .estimate) == [.declined, .expired])
    }

    @Test("Every DocumentStatus maps to a valid section for both kinds without drops")
    func totalPartitionAcrossAllStatuses() {
        let now = Date()
        let futureDue = Calendar.current.date(byAdding: .day, value: 14, to: now)!

        for status in DocumentStatus.allCases {
            let invoice = Document(kind: .invoice, number: "001", status: status, dueDate: futureDue, cachedTotal: 100, cachedBalance: 100)
            let invoiceSection = invoice.listSection(asOf: now)
            #expect(DocumentListSection.orderedSections(for: .invoice).contains(invoiceSection))

            let estimate = Document(kind: .estimate, number: "001", status: status, dueDate: futureDue, cachedTotal: 100, cachedBalance: 100)
            let estimateSection = estimate.listSection(asOf: now)
            #expect(DocumentListSection.orderedSections(for: .estimate).contains(estimateSection))
        }
    }

    @Test("Overdue invoices override sent/partiallyPaid and sort most-overdue first")
    func overdueGroupingAndSorting() {
        let cal = Calendar.current
        let now = cal.startOfDay(for: Date()).addingTimeInterval(3600 * 12)
        let due5DaysAgo = cal.date(byAdding: .day, value: -5, to: now)!
        let due20DaysAgo = cal.date(byAdding: .day, value: -20, to: now)!
        let dueIn10Days = cal.date(byAdding: .day, value: 10, to: now)!

        let overdue5 = Document(
            id: "ov5",
            kind: .invoice,
            number: "00102",
            status: .sent,
            issueDate: cal.date(byAdding: .day, value: -35, to: now)!,
            dueDate: due5DaysAgo,
            cachedTotal: 500,
            cachedBalance: 500
        )
        let overdue20 = Document(
            id: "ov20",
            kind: .invoice,
            number: "00101",
            status: .partiallyPaid,
            issueDate: cal.date(byAdding: .day, value: -50, to: now)!,
            dueDate: due20DaysAgo,
            cachedTotal: 1000,
            cachedPaid: 400,
            cachedBalance: 600
        )
        let openInvoice = Document(
            id: "open1",
            kind: .invoice,
            number: "00103",
            status: .sent,
            issueDate: now,
            dueDate: dueIn10Days,
            cachedTotal: 300,
            cachedBalance: 300
        )
        let zeroBalancePastDue = Document(
            id: "paid0",
            kind: .invoice,
            number: "00100",
            status: .sent,
            issueDate: cal.date(byAdding: .day, value: -40, to: now)!,
            dueDate: due20DaysAgo,
            cachedTotal: 200,
            cachedBalance: 0
        )

        let groups = Document.grouped([overdue5, overdue20, openInvoice, zeroBalancePastDue], kind: .invoice, asOf: now)
        #expect(groups.map(\.section) == [.overdue, .open])

        let overdueGroup = groups[0]
        #expect(overdueGroup.documents.map(\.id) == ["ov20", "ov5"])
        #expect(overdueGroup.totalCHF == 1500)

        let openGroup = groups[1]
        #expect(openGroup.documents.map(\.id) == ["open1", "paid0"])
        #expect(openGroup.totalCHF == 500)
    }

    @Test("Multi-currency subtotals convert to CHF and empty sections are omitted")
    func multiCurrencySubtotalAndEmptyOmission() {
        let now = Date()
        let draftCHF = Document(
            id: "d1",
            kind: .estimate,
            number: "0001",
            status: .draft,
            issueDate: now,
            currencyCode: "CHF",
            exchangeRateToCHF: 1,
            cachedTotal: 1000
        )
        let draftEUR = Document(
            id: "d2",
            kind: .estimate,
            number: "0002",
            status: .draft,
            issueDate: now,
            currencyCode: "EUR",
            exchangeRateToCHF: Decimal(string: "0.95")!,
            cachedTotal: 200
        )
        let declined = Document(
            id: "dec1",
            kind: .estimate,
            number: "0003",
            status: .declined,
            issueDate: now,
            currencyCode: "CHF",
            cachedTotal: 450
        )

        let groups = Document.grouped([draftCHF, draftEUR, declined], kind: .estimate, asOf: now)
        #expect(groups.map(\.section) == [.draft, .declined])
        #expect(groups[0].totalCHF == Decimal(string: "1190.00"))
        #expect(groups[1].totalCHF == Decimal(string: "450.00"))
    }
}

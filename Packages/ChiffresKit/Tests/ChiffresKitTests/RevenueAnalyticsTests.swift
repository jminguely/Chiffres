import Foundation
import Testing
@testable import ChiffresCore

@Suite("Revenue analytics")
struct RevenueAnalyticsTests {
    @Test("Allocates taxable payments into net and VAT at the historical CHF rate")
    func taxablePaymentAllocation() throws {
        let store = ChiffresStore(database: try ChiffresDatabase.inMemory())
        let client = Client(organization: "Euro Studio", defaultCurrencyCode: "EUR")
        try store.saveClient(client)

        var invoice = try store.createDraftDocument(
            kind: .invoice,
            clientId: client.id,
            title: "Taxable project"
        )
        invoice.issueDate = SwissFormat.parseISODay("2026-03-01")!
        invoice.currencyCode = "EUR"
        invoice.exchangeRateToCHF = "0.95"
        invoice.vatEnabled = true
        invoice.vatRate = "8.1"
        let item = DocumentItem(
            documentId: invoice.id,
            sortOrder: 0,
            kind: .cost,
            title: "Design",
            quantity: 1,
            unitPrice: 1_000
        )
        invoice = try store.saveDocument(invoice, items: [item])
        _ = try store.updateDocumentStatus(documentId: invoice.id, status: .sent)
        _ = try store.logPayment(
            documentId: invoice.id,
            amount: 500,
            paymentDate: SwissFormat.parseISODay("2026-03-15")!
        )

        let snapshot = try RevenueAnalytics.compute(
            store: store,
            query: query(year: 2026, clientId: client.id)
        )

        #expect(snapshot.metrics.collectedGrossCHF == Decimal(string: "475.00"))
        #expect(snapshot.metrics.collectedNetCHF == Decimal(string: "439.41"))
        #expect(snapshot.metrics.collectedVatCHF == Decimal(string: "35.59"))
        #expect(snapshot.metrics.invoicedNetCHF == Decimal(string: "950.00"))
        #expect(snapshot.metrics.invoicedVatCHF == Decimal(string: "76.95"))
        #expect(snapshot.metrics.outstandingCHF == Decimal(string: "551.95"))
        #expect(snapshot.clients.first?.paymentCount == 1)
        #expect(snapshot.payments.first?.exchangeRateToCHF == Decimal(string: "0.95"))
    }

    @Test("Excludes drafts from invoiced totals while preserving net payment movements")
    func documentStatusesAndNegativePayments() throws {
        let store = ChiffresStore(database: try ChiffresDatabase.inMemory())
        let client = Client(organization: "Local Client")
        try store.saveClient(client)

        let draft = Document(
            id: "draft",
            kind: .invoice,
            number: "DRAFT",
            status: .draft,
            clientId: client.id,
            issueDate: SwissFormat.parseISODay("2026-02-01")!,
            cachedTotal: 900,
            cachedBalance: 900
        )
        let sent = Document(
            id: "sent",
            kind: .invoice,
            number: "INV-1",
            status: .sent,
            clientId: client.id,
            issueDate: SwissFormat.parseISODay("2026-02-05")!,
            cachedSubtotal: 200,
            cachedTotal: 200,
            cachedBalance: 20
        )
        let estimate = Document(
            id: "estimate",
            kind: .estimate,
            number: "EST-1",
            status: .validated,
            clientId: client.id,
            issueDate: SwissFormat.parseISODay("2026-02-06")!,
            cachedSubtotal: 1_000,
            cachedTotal: 1_000
        )
        for document in [draft, sent, estimate] {
            try store.database.dbQueue.write { try document.save($0) }
        }

        let positive = Payment(
            id: "positive",
            documentId: sent.id,
            paymentDate: SwissFormat.parseISODay("2026-02-10")!,
            amount: 200
        )
        let refund = Payment(
            id: "refund",
            documentId: sent.id,
            paymentDate: SwissFormat.parseISODay("2026-02-20")!,
            amount: -20
        )
        try store.database.dbQueue.write {
            try positive.save($0)
            try refund.save($0)
        }

        let snapshot = try RevenueAnalytics.compute(
            store: store,
            query: query(year: 2026, clientId: client.id)
        )
        #expect(snapshot.metrics.collectedGrossCHF == 180)
        #expect(snapshot.metrics.collectedNetCHF == 180)
        #expect(snapshot.metrics.invoicedNetCHF == 200)
        #expect(snapshot.metrics.invoiceCount == 1)
        #expect(snapshot.metrics.paymentCount == 2)
    }

    @Test("Filters clients and exports the same payment rows as CSV")
    func clientFilterAndCSV() throws {
        let store = ChiffresStore(database: try ChiffresDatabase.inMemory())
        let alpha = Client(organization: "Alpha; GmbH")
        let beta = Client(organization: "Beta")
        try store.saveClient(alpha)
        try store.saveClient(beta)

        for (id, client, amount) in [("a", alpha, Decimal(100)), ("b", beta, Decimal(250))] {
            let invoice = Document(
                id: "invoice-\(id)",
                kind: .invoice,
                number: "INV-\(id.uppercased())",
                status: .paid,
                clientId: client.id,
                issueDate: SwissFormat.parseISODay("2026-04-01")!,
                cachedSubtotal: amount,
                cachedTotal: amount
            )
            try store.database.dbQueue.write { try invoice.save($0) }
            let payment = Payment(
                id: "payment-\(id)",
                documentId: invoice.id,
                paymentDate: SwissFormat.parseISODay("2026-04-15")!,
                amount: amount,
                notes: "Paid \"online\""
            )
            try store.database.dbQueue.write { try payment.save($0) }
        }

        let snapshot = try RevenueAnalytics.compute(
            store: store,
            query: query(year: 2026, clientId: alpha.id)
        )
        #expect(snapshot.metrics.collectedNetCHF == 100)
        #expect(snapshot.payments.count == 1)
        let csv = RevenueCSV.export(rows: snapshot.payments)
        #expect(csv.contains("\"Alpha; GmbH\""))
        #expect(csv.contains("\"Paid \"\"online\"\"\""))
        #expect(!csv.contains("Beta"))
    }

    private func query(year: Int, clientId: String? = nil) -> RevenueQuery {
        RevenueQuery(
            start: SwissFormat.parseISODay("\(year)-01-01")!,
            end: SwissFormat.parseISODay("\(year)-12-31")!,
            comparisonStart: SwissFormat.parseISODay("\(year - 1)-01-01")!,
            comparisonEnd: SwissFormat.parseISODay("\(year - 1)-12-31")!,
            clientId: clientId,
            granularity: .month
        )
    }
}

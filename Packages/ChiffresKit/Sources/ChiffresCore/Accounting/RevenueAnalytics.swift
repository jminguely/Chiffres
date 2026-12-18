import Foundation
import GRDB

public enum RevenueGranularity: String, CaseIterable, Hashable, Sendable {
    case day
    case week
    case month
    case year

    public var displayName: String {
        switch self {
        case .day: "Day"
        case .week: "Week"
        case .month: "Month"
        case .year: "Year"
        }
    }

    public static func automatic(from start: Date, through end: Date, calendar: Calendar = .current) -> Self {
        let days = max(1, (calendar.dateComponents([.day], from: start, to: end).day ?? 0) + 1)
        if days <= 45 { return .day }
        if days <= 180 { return .week }
        if days <= 1_825 { return .month }
        return .year
    }
}

public struct RevenueQuery: Sendable {
    public let start: Date
    public let end: Date
    public let comparisonStart: Date
    public let comparisonEnd: Date
    public let clientId: String?
    public let granularity: RevenueGranularity

    public init(
        start: Date,
        end: Date,
        comparisonStart: Date,
        comparisonEnd: Date,
        clientId: String? = nil,
        granularity: RevenueGranularity
    ) {
        self.start = start
        self.end = end
        self.comparisonStart = comparisonStart
        self.comparisonEnd = comparisonEnd
        self.clientId = clientId
        self.granularity = granularity
    }
}

public struct RevenueMetrics: Sendable, Hashable {
    public var collectedNetCHF: Decimal = 0
    public var collectedVatCHF: Decimal = 0
    public var collectedGrossCHF: Decimal = 0
    public var invoicedNetCHF: Decimal = 0
    public var invoicedVatCHF: Decimal = 0
    public var invoicedGrossCHF: Decimal = 0
    public var outstandingCHF: Decimal = 0
    public var paymentCount = 0
    public var invoiceCount = 0
}

public struct RevenuePoint: Sendable, Hashable, Identifiable {
    public var id: Date { periodStart }
    public let periodStart: Date
    public var collectedNetCHF: Decimal
    public var invoicedNetCHF: Decimal
}

public struct RevenueClientSummary: Sendable, Hashable, Identifiable {
    public var id: String { clientId }
    public let clientId: String
    public let clientName: String
    public let collectedNetCHF: Decimal
    public let collectedGrossCHF: Decimal
    public let paymentCount: Int
    public let invoiceCount: Int
    public let sharePercent: Double
}

public struct RevenuePaymentRow: Sendable, Hashable, Identifiable {
    public let id: String
    public let paymentDate: Date
    public let clientId: String?
    public let clientName: String
    public let documentId: String
    public let invoiceNumber: String
    public let paymentMethodName: String
    public let currencyCode: String
    public let originalAmount: Decimal
    public let exchangeRateToCHF: Decimal
    public let grossCHF: Decimal
    public let netCHF: Decimal
    public let vatCHF: Decimal
    public let reference: String
    public let notes: String
}

public struct RevenueSnapshot: Sendable {
    public let query: RevenueQuery
    public let metrics: RevenueMetrics
    public let comparison: RevenueMetrics
    public let series: [RevenuePoint]
    public let clients: [RevenueClientSummary]
    public let payments: [RevenuePaymentRow]

    public var availableClientIds: Set<String> {
        Set(payments.compactMap(\.clientId))
    }
}

public enum RevenueAnalytics {
    private static let invoicedStatuses: Set<DocumentStatus> = [.sent, .partiallyPaid, .paid]
    private static let outstandingStatuses: Set<DocumentStatus> = [.sent, .partiallyPaid]

    public static func compute(store: ChiffresStore, query: RevenueQuery) throws -> RevenueSnapshot {
        try store.database.dbQueue.read { db in
            let documents = try Document.fetchAll(db)
            let clients = try Client.fetchAll(db)
            let payments = try Payment.fetchAll(db)
            return compute(
                documents: documents,
                clients: clients,
                payments: payments,
                query: query
            )
        }
    }

    static func compute(
        documents: [Document],
        clients: [Client],
        payments: [Payment],
        query: RevenueQuery
    ) -> RevenueSnapshot {
        let calendar = Calendar.current
        let documentsById = Dictionary(uniqueKeysWithValues: documents.map { ($0.id, $0) })
        let clientsById = Dictionary(uniqueKeysWithValues: clients.map { ($0.id, $0) })
        let rows = paymentRows(
            payments: payments,
            documentsById: documentsById,
            clientsById: clientsById,
            query: query
        )
        let metrics = computeMetrics(
            documents: documents,
            paymentRows: rows,
            clientsById: clientsById,
            start: query.start,
            end: query.end,
            clientId: query.clientId
        )
        let comparisonRows = paymentRows(
            payments: payments,
            documentsById: documentsById,
            clientsById: clientsById,
            query: RevenueQuery(
                start: query.comparisonStart,
                end: query.comparisonEnd,
                comparisonStart: query.comparisonStart,
                comparisonEnd: query.comparisonEnd,
                clientId: query.clientId,
                granularity: query.granularity
            )
        )
        let comparison = computeMetrics(
            documents: documents,
            paymentRows: comparisonRows,
            clientsById: clientsById,
            start: query.comparisonStart,
            end: query.comparisonEnd,
            clientId: query.clientId
        )

        let series = computeSeries(
            documents: documents,
            rows: rows,
            query: query,
            calendar: calendar
        )
        let clients = computeClients(rows: rows, clientsById: clientsById)

        return RevenueSnapshot(
            query: query,
            metrics: metrics,
            comparison: comparison,
            series: series,
            clients: clients,
            payments: rows.sorted {
                if $0.paymentDate == $1.paymentDate { return $0.id > $1.id }
                return $0.paymentDate > $1.paymentDate
            }
        )
    }

    private static func paymentRows(
        payments: [Payment],
        documentsById: [String: Document],
        clientsById: [String: Client],
        query: RevenueQuery
    ) -> [RevenuePaymentRow] {
        payments.compactMap { payment in
            guard isWithin(payment.paymentDate, start: query.start, end: query.end),
                  let document = documentsById[payment.documentId],
                  document.kind == .invoice,
                  query.clientId == nil || document.clientId == query.clientId
            else { return nil }

            let grossCHF = payment.amountInCHF.rounded(scale: 2)
            let allocation = allocatePayment(grossCHF: grossCHF, document: document)
            return RevenuePaymentRow(
                id: payment.id,
                paymentDate: payment.paymentDate,
                clientId: document.clientId,
                clientName: document.clientId.flatMap { clientsById[$0]?.displayName } ?? "Unknown client",
                documentId: document.id,
                invoiceNumber: document.number.isEmpty ? "Invoice" : document.number,
                paymentMethodName: payment.paymentMethodName,
                currencyCode: payment.currencyCode.uppercased(),
                originalAmount: payment.amountDecimal.rounded(scale: 2),
                exchangeRateToCHF: payment.exchangeRateDecimal,
                grossCHF: grossCHF,
                netCHF: allocation.net,
                vatCHF: allocation.vat,
                reference: payment.reference,
                notes: payment.notes
            )
        }
    }

    private static func computeMetrics(
        documents: [Document],
        paymentRows: [RevenuePaymentRow],
        clientsById: [String: Client],
        start: Date,
        end: Date,
        clientId: String?
    ) -> RevenueMetrics {
        var metrics = RevenueMetrics()
        metrics.paymentCount = paymentRows.count
        metrics.collectedNetCHF = paymentRows.reduce(0) { $0 + $1.netCHF }.rounded(scale: 2)
        metrics.collectedVatCHF = paymentRows.reduce(0) { $0 + $1.vatCHF }.rounded(scale: 2)
        metrics.collectedGrossCHF = paymentRows.reduce(0) { $0 + $1.grossCHF }.rounded(scale: 2)

        let qualifyingInvoices = documents.filter {
            $0.kind == .invoice
                && isWithin($0.issueDate, start: start, end: end)
                && (clientId == nil || $0.clientId == clientId)
                && invoicedStatuses.contains($0.status)
        }
        metrics.invoiceCount = qualifyingInvoices.count
        for invoice in qualifyingInvoices {
            let net = convertToCHF(invoice.subtotalDecimal + invoice.discountDecimal, using: invoice)
            let vat = convertToCHF(invoice.taxDecimal, using: invoice)
            metrics.invoicedNetCHF += net
            metrics.invoicedVatCHF += vat
            metrics.invoicedGrossCHF += convertToCHF(invoice.totalDecimal, using: invoice)
            if outstandingStatuses.contains(invoice.status), invoice.balanceDecimal > 0 {
                metrics.outstandingCHF += invoice.balanceInCHF
            }
        }
        metrics.invoicedNetCHF = metrics.invoicedNetCHF.rounded(scale: 2)
        metrics.invoicedVatCHF = metrics.invoicedVatCHF.rounded(scale: 2)
        metrics.invoicedGrossCHF = metrics.invoicedGrossCHF.rounded(scale: 2)
        metrics.outstandingCHF = metrics.outstandingCHF.rounded(scale: 2)
        return metrics
    }

    private static func computeSeries(
        documents: [Document],
        rows: [RevenuePaymentRow],
        query: RevenueQuery,
        calendar: Calendar
    ) -> [RevenuePoint] {
        var pointsByDate: [Date: RevenuePoint] = [:]
        var cursor = bucketStart(query.start, granularity: query.granularity, calendar: calendar)
        while cursor <= query.end {
            pointsByDate[cursor] = RevenuePoint(periodStart: cursor, collectedNetCHF: 0, invoicedNetCHF: 0)
            guard let next = calendar.date(
                byAdding: calendarComponent(query.granularity),
                value: 1,
                to: cursor
            ) else { break }
            cursor = next
        }

        for row in rows {
            let date = bucketStart(row.paymentDate, granularity: query.granularity, calendar: calendar)
            guard var point = pointsByDate[date] else { continue }
            point.collectedNetCHF += row.netCHF
            pointsByDate[date] = point
        }

        for invoice in documents
            where invoice.kind == .invoice
                && invoicedStatuses.contains(invoice.status)
                && isWithin(invoice.issueDate, start: query.start, end: query.end)
                && (query.clientId == nil || invoice.clientId == query.clientId)
        {
            let date = bucketStart(invoice.issueDate, granularity: query.granularity, calendar: calendar)
            guard var point = pointsByDate[date] else { continue }
            point.invoicedNetCHF += convertToCHF(invoice.subtotalDecimal + invoice.discountDecimal, using: invoice)
            pointsByDate[date] = point
        }

        return pointsByDate.values
            .map {
                RevenuePoint(
                    periodStart: $0.periodStart,
                    collectedNetCHF: $0.collectedNetCHF.rounded(scale: 2),
                    invoicedNetCHF: $0.invoicedNetCHF.rounded(scale: 2)
                )
            }
            .sorted { $0.periodStart < $1.periodStart }
    }

    private static func computeClients(
        rows: [RevenuePaymentRow],
        clientsById: [String: Client]
    ) -> [RevenueClientSummary] {
        let grouped = Dictionary(grouping: rows) { $0.clientId ?? "unknown" }
        let total = rows.reduce(Decimal.zero) { $0 + $1.netCHF }
        return grouped.map { clientId, clientRows in
            let net = clientRows.reduce(Decimal.zero) { $0 + $1.netCHF }.rounded(scale: 2)
            let gross = clientRows.reduce(Decimal.zero) { $0 + $1.grossCHF }.rounded(scale: 2)
            let share = total > 0
                ? (NSDecimalNumber(decimal: net).doubleValue / NSDecimalNumber(decimal: total).doubleValue) * 100
                : 0
            return RevenueClientSummary(
                clientId: clientId,
                clientName: clientsById[clientId]?.displayName ?? clientRows.first?.clientName ?? "Unknown client",
                collectedNetCHF: net,
                collectedGrossCHF: gross,
                paymentCount: clientRows.count,
                invoiceCount: Set(clientRows.map(\.documentId)).count,
                sharePercent: share
            )
        }
        .sorted {
            if $0.collectedNetCHF == $1.collectedNetCHF { return $0.clientName < $1.clientName }
            return $0.collectedNetCHF > $1.collectedNetCHF
        }
    }

    private static func allocatePayment(grossCHF: Decimal, document: Document) -> (net: Decimal, vat: Decimal) {
        guard document.totalDecimal != 0 else {
            return (grossCHF, 0)
        }
        let vatRatio = document.taxDecimal / document.totalDecimal
        let vat = (grossCHF * vatRatio).rounded(scale: 2)
        return ((grossCHF - vat).rounded(scale: 2), vat)
    }

    private static func convertToCHF(_ value: Decimal, using document: Document) -> Decimal {
        if document.currencyCode.uppercased() == "CHF" { return value.rounded(scale: 2) }
        return (value * document.exchangeRateDecimal).rounded(scale: 2)
    }

    private static func isWithin(_ date: Date, start: Date, end: Date) -> Bool {
        date >= start && date <= end
    }

    private static func bucketStart(
        _ date: Date,
        granularity: RevenueGranularity,
        calendar: Calendar
    ) -> Date {
        switch granularity {
        case .day:
            return calendar.startOfDay(for: date)
        case .week:
            return calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
        case .month:
            let components = calendar.dateComponents([.year, .month], from: date)
            return calendar.date(from: components) ?? calendar.startOfDay(for: date)
        case .year:
            let components = calendar.dateComponents([.year], from: date)
            return calendar.date(from: components) ?? calendar.startOfDay(for: date)
        }
    }

    private static func calendarComponent(_ granularity: RevenueGranularity) -> Calendar.Component {
        switch granularity {
        case .day: .day
        case .week: .weekOfYear
        case .month: .month
        case .year: .year
        }
    }
}

public enum RevenueCSV {
    public static func export(rows: [RevenuePaymentRow]) -> String {
        var lines = [
            "PaymentDate;Client;Invoice;PaymentMethod;Currency;OriginalAmount;ExchangeRateToCHF;Net_CHF;VAT_CHF;Gross_CHF;Reference;Notes"
        ]
        for row in rows.sorted(by: { $0.paymentDate < $1.paymentDate }) {
            lines.append([
                SwissFormat.isoDay(row.paymentDate),
                csvEscape(row.clientName),
                csvEscape(row.invoiceNumber),
                csvEscape(row.paymentMethodName),
                row.currencyCode,
                row.originalAmount.exactString,
                row.exchangeRateToCHF.exactString,
                row.netCHF.exactString,
                row.vatCHF.exactString,
                row.grossCHF.exactString,
                csvEscape(row.reference),
                csvEscape(row.notes)
            ].joined(separator: ";"))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func csvEscape(_ value: String) -> String {
        if value.contains(";") || value.contains("\"") || value.contains("\n") {
            return "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
        }
        return value
    }
}

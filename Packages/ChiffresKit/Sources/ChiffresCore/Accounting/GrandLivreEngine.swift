import Foundation
import GRDB

// MARK: - Grand Livre Models

public enum LedgerEntryKind: String, Codable, Sendable {
    case income
    case expense
}

public struct GrandLivreEntry: Sendable, Hashable, Identifiable {
    public let id: String
    public let date: Date
    public let kind: LedgerEntryKind
    public let reference: String
    public let description: String
    public let categoryName: String
    public let incomeCHF: Decimal
    public let expenseCHF: Decimal
    public let runningBalanceCHF: Decimal
    public let sourceDocumentId: String?
    public let sourceExpenseId: String?
}

public struct CategoryExpenseSummary: Sendable, Hashable, Identifiable {
    public var id: String { categoryId }
    public let categoryId: String
    public let categoryName: String
    public let colorHex: String
    public let totalCHF: Decimal
    public let count: Int
    public let sharePercent: Double
}

public struct GrandLivreReport: Sendable {
    public let year: Int
    public let generatedAt: Date
    public let entries: [GrandLivreEntry]
    public let categorySummaries: [CategoryExpenseSummary]
    public let totalIncomeCHF: Decimal
    public let totalExpensesCHF: Decimal
    public let netProfitCHF: Decimal
    public let incomeCount: Int
    public let expenseCount: Int
}

// MARK: - Grand Livre & Export Engine

public enum GrandLivreEngine {
    /// Generates the Swiss cash-basis "Grand Livre" (Recettes by payment date, Dépenses by expense date) for a fiscal year.
    public static func generateReport(store: ChiffresStore, year: Int) throws -> GrandLivreReport {
        try store.database.dbQueue.read { db in
            let cal = Calendar.current
            let profile = try BusinessProfile.fetchOne(db) ?? BusinessProfile()
            let clients = Dictionary(uniqueKeysWithValues: try Client.fetchAll(db).map { ($0.id, $0) })
            let docs = Dictionary(uniqueKeysWithValues: try Document.fetchAll(db).map { ($0.id, $0) })
            let categories = Dictionary(uniqueKeysWithValues: try ExpenseCategory.fetchAll(db).map { ($0.id, $0) })

            let payments = try Payment.fetchAll(db)
                .filter { cal.component(.year, from: $0.paymentDate) == year }
            let expenses = try Expense.fetchAll(db)
                .filter { $0.countsInAccounting && cal.component(.year, from: $0.expenseDate) == year }
            let paidVouchers: [Voucher] = profile.includeVouchersInAccounting
                ? try Voucher.fetchAll(db).filter { $0.countsAsAccountingRevenue && cal.component(.year, from: $0.purchaseDate) == year }
                : []

            struct RawRow {
                let id: String
                let date: Date
                let kind: LedgerEntryKind
                let ref: String
                let desc: String
                let catName: String
                let income: Decimal
                let expense: Decimal
                let docId: String?
                let expId: String?
            }

            var rawRows: [RawRow] = []

            for p in payments {
                let doc = docs[p.documentId]
                let clientName = doc?.clientId.flatMap { clients[$0]?.displayName } ?? ""
                let invNum = doc?.number ?? p.reference
                let titlePart = (doc?.title ?? "").isEmpty ? "" : " — \(doc!.title)"
                let currencyNote = p.currencyCode.uppercased() == "CHF" ? "" : " (\(SwissFormat.amount(p.amountDecimal, currency: p.currencyCode)))"
                let desc = [clientName, titlePart, currencyNote].joined().trimmingCharacters(in: .whitespaces)

                rawRows.append(RawRow(
                    id: "inc-\(p.id)",
                    date: p.paymentDate,
                    kind: .income,
                    ref: invNum.isEmpty ? "REC" : "F-\(invNum)",
                    desc: desc.isEmpty ? "Facture \(invNum)" : desc,
                    catName: "Prestations (Recettes)",
                    income: p.amountInCHF,
                    expense: 0,
                    docId: p.documentId,
                    expId: nil
                ))
            }

            for v in paidVouchers {
                let buyer = v.buyerName.isEmpty ? v.buyerEmail : v.buyerName
                let detail = v.voucherType == .service && !v.serviceName.isEmpty ? v.serviceName : "Bon cadeau"
                let desc = [detail, buyer.isEmpty ? nil : "— \(buyer)"].compactMap { $0 }.joined(separator: " ")
                rawRows.append(RawRow(
                    id: "vch-\(v.id)",
                    date: v.purchaseDate,
                    kind: .income,
                    ref: v.code.isEmpty ? "BC" : v.code,
                    desc: desc,
                    catName: "Bons cadeaux (Recettes)",
                    income: v.amountPaidDecimal.rounded(scale: 2),
                    expense: 0,
                    docId: nil,
                    expId: nil
                ))
            }

            var catBuckets: [String: (Decimal, Int)] = [:]
            for e in expenses {
                let catName = categories[e.categoryId]?.name ?? "Other"
                let amt = e.amountDecimal.rounded(scale: 2)
                var bucket = catBuckets[e.categoryId] ?? (.zero, 0)
                bucket.0 += amt
                bucket.1 += 1
                catBuckets[e.categoryId] = bucket

                rawRows.append(RawRow(
                    id: "exp-\(e.id)",
                    date: e.expenseDate,
                    kind: .expense,
                    ref: "DEP",
                    desc: e.label,
                    catName: catName,
                    income: 0,
                    expense: amt,
                    docId: nil,
                    expId: e.id
                ))
            }

            rawRows.sort {
                if $0.date != $1.date { return $0.date < $1.date }
                if $0.kind != $1.kind { return $0.kind == .income }
                return $0.ref < $1.ref
            }

            var running: Decimal = 0
            var entries: [GrandLivreEntry] = []
            entries.reserveCapacity(rawRows.count)

            for r in rawRows {
                running = (running + r.income - r.expense).rounded(scale: 2)
                entries.append(GrandLivreEntry(
                    id: r.id,
                    date: r.date,
                    kind: r.kind,
                    reference: r.ref,
                    description: r.desc,
                    categoryName: r.catName,
                    incomeCHF: r.income,
                    expenseCHF: r.expense,
                    runningBalanceCHF: running,
                    sourceDocumentId: r.docId,
                    sourceExpenseId: r.expId
                ))
            }

            let invoiceIncome = payments.reduce(Decimal.zero) { $0 + $1.amountInCHF }
            let voucherIncome = paidVouchers.reduce(Decimal.zero) { $0 + $1.amountPaidDecimal }
            let totalIncome = (invoiceIncome + voucherIncome).rounded(scale: 2)
            let totalExpenses = expenses.reduce(Decimal.zero) { $0 + $1.amountDecimal }.rounded(scale: 2)
            let denom = totalExpenses > 0 ? totalExpenses.doubleValue : 1.0

            let catSummaries: [CategoryExpenseSummary] = catBuckets.map { cid, pair in
                let cat = categories[cid]
                return CategoryExpenseSummary(
                    categoryId: cid,
                    categoryName: cat?.name ?? "Other",
                    colorHex: cat?.colorHex ?? "#94A3B8",
                    totalCHF: pair.0.rounded(scale: 2),
                    count: pair.1,
                    sharePercent: (pair.0.doubleValue / denom) * 100.0
                )
            }.sorted { $0.totalCHF > $1.totalCHF }

            return GrandLivreReport(
                year: year,
                generatedAt: Date(),
                entries: entries,
                categorySummaries: catSummaries,
                totalIncomeCHF: totalIncome,
                totalExpensesCHF: totalExpenses,
                netProfitCHF: (totalIncome - totalExpenses).rounded(scale: 2),
                incomeCount: payments.count + paidVouchers.count,
                expenseCount: expenses.count
            )
        }
    }

    // MARK: - CSV Exports

    public static func grandLivreCSV(report: GrandLivreReport) -> String {
        var lines: [String] = []
        lines.append("Date;Ref;Type;Category;Description;Income_CHF;Expense_CHF;Balance_CHF")
        for e in report.entries {
            let cols = [
                SwissFormat.isoDay(e.date),
                csvEscape(e.reference),
                e.kind == .income ? "Recette" : "Dépense",
                csvEscape(e.categoryName),
                csvEscape(e.description),
                e.incomeCHF > 0 ? e.incomeCHF.rounded(scale: 2).exactString : "",
                e.expenseCHF > 0 ? e.expenseCHF.rounded(scale: 2).exactString : "",
                e.runningBalanceCHF.rounded(scale: 2).exactString
            ]
            lines.append(cols.joined(separator: ";"))
        }
        lines.append("")
        lines.append("TOTAL;;;;;\(report.totalIncomeCHF.exactString);\(report.totalExpensesCHF.exactString);\(report.netProfitCHF.exactString)")
        return lines.joined(separator: "\n") + "\n"
    }

    public static func invoicesCSV(store: ChiffresStore, year: Int) throws -> String {
        let cal = Calendar.current
        let clients = Dictionary(uniqueKeysWithValues: try store.fetchClients(includeArchived: true).map { ($0.id, $0) })
        let projects = Dictionary(uniqueKeysWithValues: try store.fetchProjects(includeArchived: true).map { ($0.id, $0) })
        let invoices = try store.fetchDocuments(kind: .invoice, includeArchived: true)
            .filter { cal.component(.year, from: $0.issueDate) == year }
            .sorted { $0.issueDate < $1.issueDate }

        var lines = ["Number;IssueDate;DueDate;Status;Client;Project;Title;Currency;Total;Total_CHF;Paid;Balance"]
        for inv in invoices {
            let clientName = inv.clientId.flatMap { clients[$0]?.displayName } ?? ""
            let projectName = inv.projectId.flatMap { projects[$0]?.name } ?? ""
            lines.append([
                csvEscape(inv.number),
                SwissFormat.isoDay(inv.issueDate),
                inv.dueDate.map { SwissFormat.isoDay($0) } ?? "",
                inv.status.rawValue,
                csvEscape(clientName),
                csvEscape(projectName),
                csvEscape(inv.title),
                inv.currencyCode,
                inv.totalDecimal.rounded(scale: 2).exactString,
                inv.totalInCHF.rounded(scale: 2).exactString,
                inv.paidDecimal.rounded(scale: 2).exactString,
                inv.balanceDecimal.rounded(scale: 2).exactString
            ].joined(separator: ";"))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    public static func paymentsCSV(store: ChiffresStore, year: Int) throws -> String {
        let clients = Dictionary(uniqueKeysWithValues: try store.fetchClients(includeArchived: true).map { ($0.id, $0) })
        let docs = Dictionary(uniqueKeysWithValues: try store.fetchDocuments(kind: .invoice, includeArchived: true).map { ($0.id, $0) })
        let payments = try store.fetchAllPayments(year: year)

        var lines = ["PaymentDate;InvoiceNumber;Client;Method;Currency;Amount;Amount_CHF;Notes"]
        for p in payments {
            let doc = docs[p.documentId]
            let clientName = doc?.clientId.flatMap { clients[$0]?.displayName } ?? ""
            lines.append([
                SwissFormat.isoDay(p.paymentDate),
                csvEscape(doc?.number ?? p.reference),
                csvEscape(clientName),
                csvEscape(p.paymentMethodName),
                p.currencyCode,
                p.amountDecimal.rounded(scale: 2).exactString,
                p.amountInCHF.rounded(scale: 2).exactString,
                csvEscape(p.notes)
            ].joined(separator: ";"))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    public static func expensesCSV(
        store: ChiffresStore,
        year: Int,
        receiptFilenamesByExpenseId: [String: [String]] = [:]
    ) throws -> String {
        let cats = Dictionary(uniqueKeysWithValues: try store.fetchExpenseCategories(includeArchived: true).map { ($0.id, $0.name) })
        let expenses = try store.fetchExpenses(year: year)
            .filter(\.countsInAccounting)
            .sorted { $0.expenseDate < $1.expenseDate }

        var lines = ["Date;Label;Category;Amount_CHF;Original_Amount;Original_Currency;Notes;Receipt_Files"]
        for e in expenses {
            let receipts = (receiptFilenamesByExpenseId[e.id] ?? []).joined(separator: " | ")
            lines.append([
                SwissFormat.isoDay(e.expenseDate),
                csvEscape(e.label),
                csvEscape(cats[e.categoryId] ?? "Other"),
                e.amountDecimal.rounded(scale: 2).exactString,
                e.originalAmountDecimal.map { $0.rounded(scale: 2).exactString } ?? "",
                csvEscape(e.originalCurrency ?? ""),
                csvEscape(e.notes),
                csvEscape(receipts)
            ].joined(separator: ";"))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Parses a simple CSV file of expenses (`Date,Label,Category,Amount[,Notes]` with `,` or `;` delimiter).
    public static func parseExpensesCSV(
        _ csvContent: String,
        existingCategories: [ExpenseCategory],
        defaultCategoryId: String
    ) -> [Expense] {
        let rawLines = csvContent.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !rawLines.isEmpty else { return [] }

        let delimiter: Character = rawLines[0].contains(";") ? ";" : ","
        let catByLower = Dictionary(uniqueKeysWithValues: existingCategories.map { ($0.name.lowercased(), $0.id) })

        let df1 = DateFormatter(); df1.locale = Locale(identifier: "en_US_POSIX"); df1.dateFormat = "yyyy-MM-dd"
        let df2 = DateFormatter(); df2.locale = Locale(identifier: "en_US_POSIX"); df2.dateFormat = "dd.MM.yyyy"
        let df3 = DateFormatter(); df3.locale = Locale(identifier: "en_US_POSIX"); df3.dateFormat = "dd/MM/yyyy"

        var results: [Expense] = []
        for (idx, line) in rawLines.enumerated() {
            let cols = splitCSVLine(line, delimiter: delimiter)
            guard cols.count >= 3 else { continue }
            // Skip header row
            if idx == 0 && cols[0].lowercased().contains("date") { continue }

            let dateStr = cols[0].trimmingCharacters(in: .whitespaces)
            guard let date = df1.date(from: dateStr) ?? df2.date(from: dateStr) ?? df3.date(from: dateStr) else {
                continue
            }

            let label: String
            let catName: String
            let amountStr: String
            let notes: String

            if cols.count >= 4 {
                label = cols[1]
                catName = cols[2]
                amountStr = cols[3]
                notes = cols.count >= 5 ? cols[4] : ""
            } else {
                label = cols[1]
                catName = ""
                amountStr = cols[2]
                notes = ""
            }

            let amount = abs(Decimal.parse(amountStr))
            guard amount > 0 else { continue }
            let catId = catByLower[catName.lowercased()] ?? defaultCategoryId

            results.append(Expense(
                expenseDate: date,
                label: label.isEmpty ? "Expense" : label,
                categoryId: catId,
                amountCHF: amount,
                notes: notes
            ))
        }
        return results
    }

    /// Generates standard export filename like `2026_10_atelier-helvetia.ch.pdf`.
    public static func exportFilename(document: Document, projectName: String?, clientName: String?, pattern: String = "{YYYY}_{MM}_{ProjectOrClient}.pdf") -> String {
        let cal = Calendar.current
        let year = String(format: "%04d", cal.component(.year, from: document.issueDate))
        let month = String(format: "%02d", cal.component(.month, from: document.issueDate))
        let nameSource = (projectName?.isEmpty == false ? projectName! : (clientName?.isEmpty == false ? clientName! : document.title))
        let raw = pattern
            .replacingOccurrences(of: "{YYYY}", with: year)
            .replacingOccurrences(of: "{MM}", with: month)
            .replacingOccurrences(of: "{Number}", with: document.number)
            .replacingOccurrences(of: "{ProjectOrClient}", with: nameSource)
            .replacingOccurrences(of: "{Client}", with: clientName ?? "")
            .replacingOccurrences(of: "{Project}", with: projectName ?? "")
        let sanitized = raw.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        return sanitized.hasSuffix(".pdf") ? sanitized : "\(sanitized).pdf"
    }

    private static func csvEscape(_ value: String) -> String {
        let cleaned = value.replacingOccurrences(of: "\r\n", with: " ").replacingOccurrences(of: "\n", with: " ")
        if cleaned.contains(";") || cleaned.contains(",") || cleaned.contains("\"") {
            return "\"\(cleaned.replacingOccurrences(of: "\"", with: "\"\""))\""
        }
        return cleaned
    }

    private static func splitCSVLine(_ line: String, delimiter: Character) -> [String] {
        var cols: [String] = []
        var cur = ""
        var inQuotes = false
        var it = line.makeIterator()
        while let ch = it.next() {
            if ch == "\"" {
                inQuotes.toggle()
            } else if ch == delimiter && !inQuotes {
                cols.append(cur.trimmingCharacters(in: .whitespaces))
                cur = ""
            } else {
                cur.append(ch)
            }
        }
        cols.append(cur.trimmingCharacters(in: .whitespaces))
        return cols
    }
}

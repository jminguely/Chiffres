import Foundation

public enum DocumentListSection: String, CaseIterable, Hashable, Sendable, Identifiable {
    case overdue
    case draft
    case open
    case validated
    case paid
    case declined
    case expired
    case cancelled

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .overdue: return "Overdue"
        case .draft: return "Draft"
        case .open: return "Open"
        case .validated: return "Validated"
        case .paid: return "Paid"
        case .declined: return "Declined"
        case .expired: return "Expired"
        case .cancelled: return "Cancelled"
        }
    }

    public var isCollapsedByDefault: Bool {
        switch self {
        case .cancelled, .declined, .expired:
            return true
        case .overdue, .draft, .open, .validated, .paid:
            return false
        }
    }

    public static func orderedSections(for kind: DocumentKind) -> [DocumentListSection] {
        switch kind {
        case .invoice:
            return [.overdue, .draft, .open, .paid, .cancelled]
        case .estimate:
            return [.draft, .open, .validated, .declined, .expired]
        }
    }

    public static func defaultCollapsedSections(for kind: DocumentKind) -> Set<DocumentListSection> {
        Set(orderedSections(for: kind).filter(\.isCollapsedByDefault))
    }
}

public struct DocumentListGroup: Identifiable, Hashable, Sendable {
    public let section: DocumentListSection
    public let documents: [Document]
    public let totalCHF: Decimal

    public var id: DocumentListSection { section }

    public init(section: DocumentListSection, documents: [Document], totalCHF: Decimal) {
        self.section = section
        self.documents = documents
        self.totalCHF = totalCHF
    }
}

public extension Document {
    func listSection(asOf now: Date = Date()) -> DocumentListSection {
        switch kind {
        case .invoice:
            if isOverdue(asOf: now) {
                return .overdue
            } else if status == .draft {
                return .draft
            } else if status == .sent || status == .partiallyPaid {
                return .open
            } else if status == .paid || status == .validated {
                return .paid
            } else {
                return .cancelled
            }
        case .estimate:
            if status == .draft {
                return .draft
            } else if status == .sent {
                return .open
            } else if status == .validated || status == .paid {
                return .validated
            } else if status == .declined {
                return .declined
            } else {
                return .expired
            }
        }
    }

    static func grouped(
        _ documents: [Document],
        kind: DocumentKind,
        asOf now: Date = Date()
    ) -> [DocumentListGroup] {
        var buckets: [DocumentListSection: [Document]] = [:]
        for doc in documents where doc.kind == kind {
            buckets[doc.listSection(asOf: now), default: []].append(doc)
        }

        return DocumentListSection.orderedSections(for: kind).compactMap { section in
            guard var bucket = buckets[section], !bucket.isEmpty else { return nil }
            bucket.sort { lhs, rhs in
                if section == .overdue {
                    let lhsDays = lhs.daysOverdue(asOf: now)
                    let rhsDays = rhs.daysOverdue(asOf: now)
                    if lhsDays != rhsDays {
                        return lhsDays > rhsDays
                    }
                }
                if lhs.issueDate != rhs.issueDate {
                    return lhs.issueDate > rhs.issueDate
                }
                return lhs.number.localizedStandardCompare(rhs.number) == .orderedDescending
            }
            let totalCHF = bucket
                .reduce(Decimal.zero) { $0 + $1.totalInCHF }
                .rounded(scale: 2)
            return DocumentListGroup(section: section, documents: bucket, totalCHF: totalCHF)
        }
    }
}

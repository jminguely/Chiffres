import SwiftUI
import ChiffresCore

struct IOSDocumentsView: View {
    @Environment(IOSAppState.self) private var appState
    @State private var selectedKind: DocumentKind = .invoice
    @State private var searchText: String = ""
    @State private var selectedDocId: String?
    @State private var collapsedByKind: [DocumentKind: Set<DocumentListSection>] = [
        .invoice: DocumentListSection.defaultCollapsedSections(for: .invoice),
        .estimate: DocumentListSection.defaultCollapsedSections(for: .estimate)
    ]

    private var trimmedSearch: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isSearching: Bool {
        !trimmedSearch.isEmpty
    }

    private var matchingDocuments: [BillingDocument] {
        let q = trimmedSearch.lowercased()
        return appState.documents.filter { doc in
            guard !doc.archived, doc.kind == selectedKind else { return false }
            if !q.isEmpty {
                let cName = appState.clientName(for: doc.clientId).lowercased()
                let pName = appState.projectName(for: doc.projectId).lowercased()
                return doc.number.lowercased().contains(q)
                    || doc.title.lowercased().contains(q)
                    || cName.contains(q)
                    || pName.contains(q)
            }
            return true
        }
    }

    private var groupedSections: [DocumentListGroup] {
        BillingDocument.grouped(matchingDocuments, kind: selectedKind)
    }

    private func isSectionExpanded(_ section: DocumentListSection) -> Bool {
        isSearching || !(collapsedByKind[selectedKind]?.contains(section) ?? section.isCollapsedByDefault)
    }

    private func toggleSection(_ section: DocumentListSection) {
        guard !isSearching else { return }
        withAnimation(.easeOut(duration: 0.18)) {
            var set = collapsedByKind[selectedKind] ?? DocumentListSection.defaultCollapsedSections(for: selectedKind)
            if set.contains(section) {
                set.remove(section)
            } else {
                set.insert(section)
            }
            collapsedByKind[selectedKind] = set
        }
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $selectedDocId) {
                Section {
                    Picker("Kind", selection: $selectedKind) {
                        Text("Invoices").tag(DocumentKind.invoice)
                        Text("Estimates").tag(DocumentKind.estimate)
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                }

                if groupedSections.isEmpty {
                    if isSearching {
                        ContentUnavailableView.search(text: searchText)
                            .listRowBackground(Color.clear)
                    } else {
                        ContentUnavailableView(
                            selectedKind == .invoice ? "No Invoices" : "No Estimates",
                            systemImage: selectedKind == .invoice ? "doc.plaintext" : "doc.text"
                        )
                        .listRowBackground(Color.clear)
                    }
                } else {
                    ForEach(groupedSections) { group in
                        let expanded = isSectionExpanded(group.section)
                        Section {
                            if expanded {
                                ForEach(group.documents) { doc in
                                    NavigationLink(value: doc.id) {
                                        IOSDocumentRowView(
                                            document: doc,
                                            section: group.section,
                                            clientName: appState.clientName(for: doc.clientId),
                                            projectName: appState.projectName(for: doc.projectId)
                                        )
                                    }
                                    .listRowBackground(ChiffresTheme.surface)
                                }
                            }
                        } header: {
                            IOSSectionHeaderButton(
                                section: group.section,
                                count: group.documents.count,
                                totalCHF: group.totalCHF,
                                isExpanded: expanded,
                                isSearching: isSearching,
                                onToggle: { toggleSection(group.section) }
                            )
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(ChiffresTheme.canvas)
            .searchable(text: $searchText, prompt: "Search number, client, project")
            .navigationTitle(selectedKind == .invoice ? "Invoices" : "Estimates")
            .refreshable { await appState.reloadAsync() }
        } detail: {
            if let docId = selectedDocId {
                IOSDocumentDetailView(documentId: docId)
            } else {
                ContentUnavailableView(
                    "Select a Document",
                    systemImage: "doc.richtext",
                    description: Text("Choose an invoice or estimate to preview its PDF, share it, or log a payment.")
                )
            }
        }
    }
}

private struct IOSSectionHeaderButton: View {
    let section: DocumentListSection
    let count: Int
    let totalCHF: Decimal
    let isExpanded: Bool
    let isSearching: Bool
    let onToggle: () -> Void

    private var isOverdue: Bool { section == .overdue }

    var body: some View {
        Button {
            onToggle()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(isOverdue ? ChiffresTheme.critical : ChiffresTheme.inkTertiary)
                    .opacity(isSearching ? 0.45 : 1.0)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))

                IOSSectionDot(section: section)

                Text(section.displayName)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(isOverdue ? ChiffresTheme.critical : ChiffresTheme.inkSecondary)

                Text("\(count)")
                    .font(.caption2.weight(.medium).monospacedDigit())
                    .foregroundStyle(isOverdue ? ChiffresTheme.critical : ChiffresTheme.inkTertiary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        isOverdue ? ChiffresTheme.critical.opacity(0.12) : ChiffresTheme.surfaceSubtle,
                        in: Capsule()
                    )

                Spacer(minLength: 6)

                Text(SwissFormat.amount(totalCHF, currency: "CHF"))
                    .font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(isOverdue ? ChiffresTheme.critical : ChiffresTheme.inkSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .textCase(nil)
    }
}

private struct IOSSectionDot: View {
    let section: DocumentListSection

    var body: some View {
        switch section {
        case .draft:
            Circle()
                .strokeBorder(ChiffresTheme.inkTertiary, lineWidth: 1.4)
                .frame(width: 6, height: 6)
        case .overdue:
            Circle()
                .fill(ChiffresTheme.critical)
                .frame(width: 6, height: 6)
        case .open:
            Circle()
                .fill(ChiffresTheme.inkPrimary)
                .frame(width: 6, height: 6)
        case .paid, .validated:
            Circle()
                .fill(ChiffresTheme.positive)
                .frame(width: 6, height: 6)
        case .declined:
            Circle()
                .fill(ChiffresTheme.warning)
                .frame(width: 6, height: 6)
        case .expired, .cancelled:
            Circle()
                .fill(ChiffresTheme.inkTertiary.opacity(0.65))
                .frame(width: 6, height: 6)
        }
    }
}

private struct IOSDocumentRowView: View {
    let document: BillingDocument
    let section: DocumentListSection
    let clientName: String
    let projectName: String

    private var isMuted: Bool {
        section == .cancelled || section == .declined || section == .expired
    }

    private var hasClient: Bool {
        let trimmed = clientName.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed != "—"
    }

    private var subtitle: String {
        [projectName, document.title]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " — ")
    }

    private var displayNumber: String {
        if document.number.isEmpty {
            return document.status == .draft ? "Unnumbered" : "—"
        }
        return document.number
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(hasClient ? clientName : "No Client")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(
                        isMuted
                            ? ChiffresTheme.inkSecondary
                            : (hasClient ? ChiffresTheme.inkPrimary : ChiffresTheme.inkTertiary)
                    )
                    .lineLimit(1)

                Spacer(minLength: 6)

                Text(SwissFormat.amount(document.totalDecimal, currency: document.currencyCode))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(isMuted ? ChiffresTheme.inkSecondary : ChiffresTheme.inkPrimary)
                    .strikethrough(section == .cancelled, color: ChiffresTheme.inkTertiary)
                    .lineLimit(1)
            }

            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(isMuted ? ChiffresTheme.inkTertiary : ChiffresTheme.inkSecondary)
                    .lineLimit(1)
            }

            HStack(spacing: 4) {
                Text(displayNumber)
                    .font(.caption2.weight(.medium).monospacedDigit())
                    .foregroundStyle(ChiffresTheme.inkTertiary)

                if document.isLocked {
                    Image(systemName: "lock.fill")
                        .font(.caption2)
                        .foregroundStyle(ChiffresTheme.inkTertiary.opacity(0.75))
                }

                Text("·")
                    .font(.caption2)
                    .foregroundStyle(ChiffresTheme.inkTertiary.opacity(0.6))

                Text(SwissFormat.date(document.issueDate))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(ChiffresTheme.inkTertiary)

                Spacer(minLength: 6)

                contextualSignal
            }
        }
        .padding(.vertical, 3)
    }

    @ViewBuilder
    private var contextualSignal: some View {
        switch section {
        case .overdue:
            Text("\(document.daysOverdue())d overdue")
                .font(.caption2.weight(.semibold).monospacedDigit())
                .foregroundStyle(ChiffresTheme.critical)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(ChiffresTheme.critical.opacity(0.11), in: Capsule())
        case .open where document.status == .partiallyPaid:
            HStack(spacing: 4) {
                Circle()
                    .fill(ChiffresTheme.warning)
                    .frame(width: 5, height: 5)
                Text("Partial")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(ChiffresTheme.warning)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(ChiffresTheme.warning.opacity(0.11), in: Capsule())
        case .open where document.kind == .invoice:
            if let dueDate = document.dueDate {
                Text("Due \(SwissFormat.shortDate(dueDate))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(ChiffresTheme.inkTertiary)
            }
        default:
            EmptyView()
        }
    }
}

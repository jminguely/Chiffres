import SwiftUI
import ChiffresCore

struct IOSDocumentsView: View {
    @Environment(IOSAppState.self) private var appState
    @State private var selectedKind: DocumentKind = .invoice
    @State private var statusFilter: DocStatusFilter = .all
    @State private var searchText: String = ""
    @State private var selectedDocId: String?

    enum DocStatusFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case open = "Open"
        case overdue = "Overdue"
        case draft = "Draft"
        case paid = "Paid"
        var id: String { rawValue }
    }

    private var filteredDocuments: [BillingDocument] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return appState.documents.filter { doc in
            guard !doc.archived, doc.kind == selectedKind else { return false }
            switch statusFilter {
            case .all: break
            case .open:
                if doc.kind == .invoice {
                    guard (doc.status == .sent || doc.status == .partiallyPaid) && doc.balanceDecimal > 0 else { return false }
                } else {
                    guard doc.status == .draft || doc.status == .sent else { return false }
                }
            case .overdue:
                guard doc.isOverdue() else { return false }
            case .draft:
                guard doc.status == .draft else { return false }
            case .paid:
                guard doc.status == .paid || doc.status == .validated else { return false }
            }
            if !q.isEmpty {
                let cName = appState.clientName(for: doc.clientId).lowercased()
                let pName = appState.projectName(for: doc.projectId).lowercased()
                return doc.number.lowercased().contains(q)
                    || doc.title.lowercased().contains(q)
                    || cName.contains(q) || pName.contains(q)
            }
            return true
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

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(DocStatusFilter.allCases) { f in
                                Button(f.rawValue) { statusFilter = f }
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 12).padding(.vertical, 7)
                                    .background(statusFilter == f ? ChiffresTheme.vermilion : ChiffresTheme.surface, in: Capsule())
                                    .overlay(
                                        Capsule().strokeBorder(
                                            statusFilter == f ? Color.clear : ChiffresTheme.hairline,
                                            lineWidth: 0.5
                                        )
                                    )
                                    .foregroundStyle(statusFilter == f ? .white : .primary)
                            }
                        }
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 4, trailing: 0))
                }

                if filteredDocuments.isEmpty {
                    ContentUnavailableView("No Documents", systemImage: "doc.plaintext")
                        .listRowBackground(Color.clear)
                } else {
                    ForEach(filteredDocuments) { doc in
                        NavigationLink(value: doc.id) {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(appState.clientName(for: doc.clientId))
                                        .font(.subheadline.weight(.semibold)).lineLimit(1)
                                    let subtitleParts = [doc.number, doc.title]
                                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                                        .filter { !$0.isEmpty }
                                    if !subtitleParts.isEmpty {
                                        Text(subtitleParts.joined(separator: " • "))
                                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    Text(SwissFormat.date(doc.issueDate))
                                        .font(.caption2.monospacedDigit()).foregroundStyle(.tertiary)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 4) {
                                    Text(SwissFormat.amount(doc.totalDecimal, currency: doc.currencyCode))
                                        .font(.subheadline.weight(.semibold).monospacedDigit())
                                    DocumentStatusPill(document: doc)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        .listRowBackground(ChiffresTheme.surface)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(ChiffresTheme.canvas)
            .searchable(text: $searchText, prompt: "Search client, project, number")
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

import SwiftUI
import ChiffresCore

struct DocumentsListView: View {
    @Environment(AppState.self) private var appState
    let kind: DocumentKind

    @State private var searchText: String = ""
    @State private var statusFilter: FilterOption = .all
    @State private var selectedDocId: String?
    @State private var docPendingDelete: Document?

    enum FilterOption: String, CaseIterable, Identifiable {
        case all = "All"
        case draft = "Draft"
        case open = "Open / Sent"
        case overdue = "Overdue"
        case completed = "Paid / Validated"
        case closed = "Declined / Cancelled"

        var id: String { rawValue }
    }

    private var filteredDocuments: [Document] {
        appState.documents.filter { doc in
            guard doc.kind == kind, !doc.archived else { return false }
            switch statusFilter {
            case .all: break
            case .draft: guard doc.status == .draft else { return false }
            case .open:
                if kind == .invoice {
                    guard (doc.status == .sent || doc.status == .partiallyPaid) && doc.balanceDecimal > 0 else { return false }
                } else {
                    guard doc.status == .sent else { return false }
                }
            case .overdue:
                guard doc.isOverdue() else { return false }
            case .completed:
                if kind == .invoice { guard doc.status == .paid else { return false } }
                else { guard doc.status == .validated else { return false } }
            case .closed:
                guard doc.status == .declined || doc.status == .cancelled || doc.status == .expired else { return false }
            }

            let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !query.isEmpty {
                let cName = appState.clientName(for: doc.clientId).lowercased()
                let pName = appState.projectName(for: doc.projectId).lowercased()
                let hay = "\(doc.number) \(doc.title) \(cName) \(pName)".lowercased()
                if !hay.contains(query) { return false }
            }
            return true
        }
    }

    var body: some View {
        ResizableSplitView(
            initialLeadingWidth: 300,
            minLeadingWidth: 260,
            maxLeadingWidth: 400,
            minTrailingWidth: 540
        ) {
            // Left: Filterable document list
            VStack(spacing: 0) {
                VStack(spacing: 8) {
                    HStack {
                        Text(kind == .estimate ? "Estimates" : "Invoices")
                            .font(.headline)
                            .foregroundStyle(ChiffresTheme.inkPrimary)
                        Spacer()
                        Button {
                            createNew()
                        } label: {
                            Label("New", systemImage: "plus")
                        }
                        .buttonStyle(.chiffresPrimaryCompact)
                    }

                    TextField("Search number, client, project...", text: $searchText)
                        .textFieldStyle(.roundedBorder)

                    Picker("Filter", selection: $statusFilter) {
                        ForEach(FilterOption.allCases) { opt in
                            if opt == .overdue && kind == .estimate {
                                EmptyView()
                            } else {
                                Text(opt.rawValue).tag(opt)
                            }
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(14)

                Rectangle()
                    .fill(ChiffresTheme.hairline)
                    .frame(height: 1)

                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(filteredDocuments) { doc in
                            let isSelected = selectedDocId == doc.id
                            VStack(alignment: .leading, spacing: 5) {
                                HStack(spacing: 6) {
                                    Text(doc.number.isEmpty ? "Draft" : doc.number)
                                        .font(.system(size: 13.5, weight: .semibold).monospacedDigit())
                                        .foregroundStyle(ChiffresTheme.inkPrimary)
                                    if doc.isLocked {
                                        Image(systemName: "lock.fill")
                                            .font(.caption2)
                                            .foregroundStyle(ChiffresTheme.inkTertiary)
                                    }
                                    Spacer()
                                    Text(SwissFormat.amount(doc.totalDecimal, currency: doc.currencyCode))
                                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                                        .foregroundStyle(ChiffresTheme.inkPrimary)
                                }
                                Text(appState.clientName(for: doc.clientId))
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(ChiffresTheme.inkSecondary)
                                    .lineLimit(1)
                                let subtitle = [appState.projectName(for: doc.projectId), doc.title].filter { !$0.isEmpty }.joined(separator: " — ")
                                if !subtitle.isEmpty {
                                    Text(subtitle)
                                        .font(.caption)
                                        .foregroundStyle(ChiffresTheme.inkTertiary)
                                        .lineLimit(1)
                                }
                                HStack {
                                    Text(SwissFormat.date(doc.issueDate))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(ChiffresTheme.inkTertiary)
                                    Spacer()
                                    DocumentStatusBadge(document: doc)
                                }
                                .padding(.top, 2)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(
                                isSelected ? ChiffresTheme.listSelection : Color.clear,
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                            .contentShape(Rectangle())
                            .onTapGesture {
                                selectedDocId = doc.id
                            }
                            .contextMenu {
                                documentContextMenu(for: doc)
                            }

                            if !isSelected {
                                Rectangle()
                                    .fill(ChiffresTheme.hairline.opacity(0.6))
                                    .frame(height: 0.5)
                                    .padding(.horizontal, 12)
                            }
                        }
                    }
                    .padding(8)
                }
                .background(ChiffresTheme.surface)

                Rectangle()
                    .fill(ChiffresTheme.hairline)
                    .frame(height: 1)

                HStack {
                    Text("\(filteredDocuments.count) items")
                        .font(.caption)
                        .foregroundStyle(ChiffresTheme.inkSecondary)
                    Spacer()
                    let sumCHF = filteredDocuments.reduce(Decimal.zero) { $0 + $1.totalInCHF }
                    Text(SwissFormat.amount(sumCHF, currency: "CHF"))
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(ChiffresTheme.inkPrimary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(ChiffresTheme.surface)
            }
            .background(ChiffresTheme.surface)
        } trailing: {
            // Right: Document Editor + Live Preview
            if let docId = selectedDocId, let doc = appState.documents.first(where: { $0.id == docId }) {
                DocumentEditorView(document: doc)
                    .id(doc.id)
            } else {
                ContentUnavailableView(
                    kind == .estimate ? "No Estimate Selected" : "No Invoice Selected",
                    systemImage: kind == .estimate ? "doc.text" : "doc.plaintext",
                    description: Text("Select a document on the left or create a new one.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            if let target = appState.selectedDocumentId,
               appState.documents.contains(where: { $0.id == target && $0.kind == kind }) {
                selectedDocId = target
            } else if selectedDocId == nil {
                selectedDocId = filteredDocuments.first?.id
            }
        }
        .onChange(of: appState.selectedDocumentId) { _, newId in
            if let newId, appState.documents.contains(where: { $0.id == newId && $0.kind == kind }) {
                selectedDocId = newId
            }
        }
        .alert(
            "Delete \(docPendingDelete?.kind.displayName ?? "Document") \(docPendingDelete?.number ?? "")?",
            isPresented: Binding(
                get: { docPendingDelete != nil },
                set: { if !$0 { docPendingDelete = nil } }
            ),
            presenting: docPendingDelete
        ) { target in
            Button("Cancel", role: .cancel) { docPendingDelete = nil }
            Button("Delete", role: .destructive) { performDelete(target) }
        } message: { target in
            Text("This permanently removes \(target.kind.displayName.lowercased()) \(target.number.isEmpty ? "(Draft)" : target.number) and its line items. Any linked time entries will become unbilled again.")
        }
    }

    // MARK: - Context Menu & Row Actions

    @ViewBuilder
    private func documentContextMenu(for doc: Document) -> some View {
        Button {
            appState.exportDocumentPDF(doc, preferFrozen: true)
        } label: {
            Label("Export PDF...", systemImage: "square.and.arrow.up")
        }

        Button {
            duplicateDocument(doc)
        } label: {
            Label("Duplicate as New Draft", systemImage: "doc.on.doc")
        }

        if doc.kind == .estimate {
            Menu {
                Button("Full Invoice (100%)") {
                    convertEstimate(doc, fraction: nil)
                }
                Button("Deposit Invoice (50%)") {
                    convertEstimate(doc, fraction: Decimal(string: "0.5"))
                }
                Button("Deposit Invoice (30%)") {
                    convertEstimate(doc, fraction: Decimal(string: "0.3"))
                }
            } label: {
                Label("Convert to Invoice", systemImage: "arrow.right.doc.on.clipboard")
            }
        } else if doc.status != .paid && doc.status != .cancelled && doc.balanceDecimal > 0 {
            Button {
                markInvoicePaidInFull(doc)
            } label: {
                Label("Mark Paid (\(SwissFormat.amount(doc.balanceDecimal, currency: doc.currencyCode)))", systemImage: "checkmark.circle")
            }
        }

        Divider()

        Menu {
            if doc.status == .draft {
                Button("Finalize & Lock (Mark Sent)") {
                    finalizeDocument(doc)
                }
            }
            if doc.kind == .estimate {
                Button("Mark Sent") { changeStatus(doc, to: .sent) }
                Button("Mark Validated") { changeStatus(doc, to: .validated) }
                Button("Mark Declined") { changeStatus(doc, to: .declined) }
                Button("Mark Expired") { changeStatus(doc, to: .expired) }
            } else {
                Button("Mark Sent") { changeStatus(doc, to: .sent) }
                Button("Cancel Invoice", role: .destructive) { changeStatus(doc, to: .cancelled) }
            }
            if doc.isLocked {
                Divider()
                Button("Unlock for Editing") { unlockDocument(doc) }
            }
        } label: {
            Label("Status & Lock", systemImage: "tag")
        }

        Divider()

        Button(role: .destructive) {
            docPendingDelete = doc
        } label: {
            Label("Remove \(doc.kind.displayName)...", systemImage: "trash")
        }
    }

    private func duplicateDocument(_ doc: Document) {
        guard let store = appState.store else { return }
        do {
            let copy = try store.duplicateDocument(documentId: doc.id)
            appState.reloadAll()
            selectedDocId = copy.id
            appState.selectedDocumentId = copy.id
            appState.showToast("Duplicated as Draft \(copy.number)")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func convertEstimate(_ doc: Document, fraction: Decimal?) {
        guard let store = appState.store else { return }
        do {
            let invoice = try store.convertEstimateToInvoice(estimateId: doc.id, fraction: fraction)
            appState.reloadAll()
            appState.selectedSection = .invoices
            appState.selectedDocumentId = invoice.id
            appState.showToast("Created Draft Invoice \(invoice.number)")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func markInvoicePaidInFull(_ doc: Document) {
        guard let store = appState.store else { return }
        let method = appState.paymentMethods.first(where: { $0.id == doc.paymentMethodId })?.name ?? "BCF"
        do {
            _ = try store.logPayment(documentId: doc.id, amount: doc.balanceDecimal, paymentDate: Date(), methodName: method)
            appState.reloadAll()
            appState.showToast("Marked Invoice \(doc.number) as Paid")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func finalizeDocument(_ doc: Document) {
        guard let store = appState.store else { return }
        let pdfData = appState.renderLivePDF(for: doc)
        do {
            _ = try store.markDocumentSent(documentId: doc.id, sentDate: Date(), pdfData: pdfData)
            appState.reloadAll()
            appState.showToast("Finalized & locked \(doc.kind.displayName) \(doc.number)")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func changeStatus(_ doc: Document, to newStatus: DocumentStatus) {
        guard let store = appState.store else { return }
        do {
            _ = try store.updateDocumentStatus(documentId: doc.id, status: newStatus)
            appState.reloadAll()
            appState.showToast("Marked \(doc.number) as \(newStatus.displayName)")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func unlockDocument(_ doc: Document) {
        guard let store = appState.store else { return }
        do {
            _ = try store.unlockDocument(documentId: doc.id, reason: "Unlocked from list menu")
            appState.reloadAll()
            appState.showToast("Unlocked \(doc.kind.displayName) \(doc.number)")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func performDelete(_ doc: Document) {
        guard let store = appState.store else { return }
        do {
            try store.deleteDocument(id: doc.id)
            if selectedDocId == doc.id { selectedDocId = nil }
            if appState.selectedDocumentId == doc.id { appState.selectedDocumentId = nil }
            docPendingDelete = nil
            appState.reloadAll()
            if selectedDocId == nil {
                selectedDocId = filteredDocuments.first?.id
            }
            appState.showToast("Removed \(doc.kind.displayName) \(doc.number)")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func createNew() {
        guard let store = appState.store else { return }
        do {
            let created = try store.createDraftDocument(kind: kind)
            appState.reloadAll()
            selectedDocId = created.id
            appState.selectedDocumentId = created.id
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }
}

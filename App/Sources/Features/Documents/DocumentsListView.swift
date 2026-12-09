import SwiftUI
import ChiffresCore

struct DocumentsListView: View {
    @Environment(AppState.self) private var appState
    let kind: DocumentKind

    @State private var searchText: String = ""
    @State private var collapsedSections: Set<DocumentListSection>
    @State private var selectedDocId: String?
    @State private var docPendingDelete: Document?
    @FocusState private var isSearchFocused: Bool

    init(kind: DocumentKind) {
        self.kind = kind
        _collapsedSections = State(initialValue: DocumentListSection.defaultCollapsedSections(for: kind))
    }

    private var trimmedSearch: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isSearching: Bool {
        !trimmedSearch.isEmpty
    }

    private var matchingDocuments: [Document] {
        let query = trimmedSearch.lowercased()
        return appState.documents.filter { doc in
            guard doc.kind == kind, !doc.archived else { return false }
            if !query.isEmpty {
                let cName = appState.clientName(for: doc.clientId).lowercased()
                let pName = appState.projectName(for: doc.projectId).lowercased()
                let hay = "\(doc.number) \(doc.title) \(cName) \(pName)".lowercased()
                if !hay.contains(query) { return false }
            }
            return true
        }
    }

    private var groupedSections: [DocumentListGroup] {
        Document.grouped(matchingDocuments, kind: kind)
    }

    private func isSectionExpanded(_ section: DocumentListSection) -> Bool {
        isSearching || !collapsedSections.contains(section)
    }

    private func toggleSection(_ section: DocumentListSection) {
        guard !isSearching else { return }
        withAnimation(.easeOut(duration: 0.16)) {
            if collapsedSections.contains(section) {
                collapsedSections.remove(section)
            } else {
                collapsedSections.insert(section)
            }
        }
    }

    private func expandSection(containing docId: String) {
        if let doc = appState.documents.first(where: { $0.id == docId && $0.kind == kind }) {
            collapsedSections.remove(doc.listSection())
        }
    }

    var body: some View {
        ResizableSplitView(
            initialLeadingWidth: 300,
            minLeadingWidth: 260,
            maxLeadingWidth: 400,
            minTrailingWidth: 540
        ) {
            // Left: Grouped collapsible document list
            VStack(spacing: 0) {
                VStack(spacing: 10) {
                    HStack {
                        Text(kind == .estimate ? "Estimates" : "Invoices")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(ChiffresTheme.inkPrimary)
                        Spacer()
                        Button {
                            createNew()
                        } label: {
                            Label("New", systemImage: "plus")
                        }
                        .buttonStyle(.chiffresPrimaryCompact)
                    }

                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(ChiffresTheme.inkTertiary)
                        TextField("Search number, client, project…", text: $searchText)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12.5))
                            .foregroundStyle(ChiffresTheme.inkPrimary)
                            .focused($isSearchFocused)
                            .focusEffectDisabled()
                        if !searchText.isEmpty {
                            Button {
                                searchText = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 12))
                                    .foregroundStyle(ChiffresTheme.inkTertiary)
                            }
                            .buttonStyle(.plain)
                            .help("Clear search")
                        }
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(
                        ChiffresTheme.canvas,
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(
                                isSearchFocused ? ChiffresTheme.inkSecondary : ChiffresTheme.hairline,
                                lineWidth: 1
                            )
                    )
                }
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 10)

                Rectangle()
                    .fill(ChiffresTheme.hairline)
                    .frame(height: 1)

                if groupedSections.isEmpty {
                    VStack(spacing: 8) {
                        Spacer()
                        Image(systemName: isSearching ? "magnifyingglass" : (kind == .estimate ? "doc.text" : "doc.plaintext"))
                            .font(.system(size: 24, weight: .light))
                            .foregroundStyle(ChiffresTheme.inkTertiary)
                        Text(isSearching
                             ? "No Matching \(kind == .estimate ? "Estimates" : "Invoices")"
                             : "No \(kind == .estimate ? "Estimates" : "Invoices") Yet")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(ChiffresTheme.inkPrimary)
                        Text(isSearching
                             ? "No results for \"\(trimmedSearch)\"."
                             : "Create your first \(kind.displayName.lowercased()) to get started.")
                            .font(.caption)
                            .foregroundStyle(ChiffresTheme.inkSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 20)
                        if isSearching {
                            Button("Clear Search") {
                                searchText = ""
                            }
                            .buttonStyle(.chiffresSecondaryCompact)
                            .padding(.top, 2)
                        }
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(ChiffresTheme.surface)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                            ForEach(Array(groupedSections.enumerated()), id: \.element.id) { sectionIndex, group in
                                let expanded = isSectionExpanded(group.section)
                                Section {
                                    if expanded {
                                        ForEach(Array(group.documents.enumerated()), id: \.element.id) { docIndex, doc in
                                            let isSelected = selectedDocId == doc.id
                                            let nextIsSelected = docIndex + 1 < group.documents.count && selectedDocId == group.documents[docIndex + 1].id
                                            let isLastInSection = docIndex == group.documents.count - 1

                                            DocumentListRowView(
                                                document: doc,
                                                section: group.section,
                                                clientName: appState.clientName(for: doc.clientId),
                                                projectName: appState.projectName(for: doc.projectId),
                                                isSelected: isSelected,
                                                showDivider: !isLastInSection && !isSelected && !nextIsSelected,
                                                onSelect: {
                                                    selectedDocId = doc.id
                                                }
                                            )
                                            .contextMenu {
                                                documentContextMenu(for: doc)
                                            }
                                        }
                                    }
                                } header: {
                                    DocumentSectionHeaderView(
                                        section: group.section,
                                        count: group.documents.count,
                                        totalCHF: group.totalCHF,
                                        isExpanded: expanded,
                                        isSearching: isSearching,
                                        showTopHairline: sectionIndex > 0,
                                        onToggle: {
                                            toggleSection(group.section)
                                        }
                                    )
                                }
                            }
                        }
                        .padding(.bottom, 8)
                    }
                    .background(ChiffresTheme.surface)
                }

                Rectangle()
                    .fill(ChiffresTheme.hairline)
                    .frame(height: 1)

                HStack {
                    Text(isSearching
                         ? "\(matchingDocuments.count) matching"
                         : "\(matchingDocuments.count) \(matchingDocuments.count == 1 ? "item" : "items")")
                        .font(.system(size: 11.5).monospacedDigit())
                        .foregroundStyle(ChiffresTheme.inkSecondary)
                    Spacer()
                    let sumCHF = matchingDocuments.reduce(Decimal.zero) { $0 + $1.totalInCHF }.rounded(scale: 2)
                    Text(SwissFormat.amount(sumCHF, currency: "CHF"))
                        .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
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
                expandSection(containing: target)
                selectedDocId = target
            } else if selectedDocId == nil {
                selectedDocId = groupedSections.first?.documents.first?.id
            }
        }
        .onChange(of: kind) { _, newKind in
            searchText = ""
            collapsedSections = DocumentListSection.defaultCollapsedSections(for: newKind)
            if let target = appState.selectedDocumentId,
               appState.documents.contains(where: { $0.id == target && $0.kind == newKind }) {
                expandSection(containing: target)
                selectedDocId = target
            } else {
                selectedDocId = groupedSections.first?.documents.first?.id
            }
        }
        .onChange(of: appState.selectedDocumentId) { _, newId in
            if let newId, appState.documents.contains(where: { $0.id == newId && $0.kind == kind }) {
                expandSection(containing: newId)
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
                Button("Mark as Sent") {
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
            collapsedSections.remove(.draft)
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
            appState.showToast("Marked \(doc.kind.displayName) \(doc.number) as sent")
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
                selectedDocId = groupedSections.first?.documents.first?.id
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
            collapsedSections.remove(.draft)
            selectedDocId = created.id
            appState.selectedDocumentId = created.id
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }
}

// MARK: - Pinned Collapsible Section Header

private struct DocumentSectionHeaderView: View {
    let section: DocumentListSection
    let count: Int
    let totalCHF: Decimal
    let isExpanded: Bool
    let isSearching: Bool
    let showTopHairline: Bool
    let onToggle: () -> Void

    @State private var isHovered = false

    private var isOverdue: Bool { section == .overdue }

    var body: some View {
        Button {
            onToggle()
        } label: {
            VStack(spacing: 0) {
                if showTopHairline {
                    Rectangle()
                        .fill(ChiffresTheme.hairline)
                        .frame(height: 0.5)
                }

                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(isOverdue ? ChiffresTheme.critical : ChiffresTheme.inkTertiary)
                        .opacity(isSearching ? 0.45 : 1.0)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .frame(width: 9)

                    DocumentSectionDot(section: section)

                    Text(section.displayName)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(isOverdue ? ChiffresTheme.critical : ChiffresTheme.inkSecondary)

                    Text("\(count)")
                        .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(isOverdue ? ChiffresTheme.critical : ChiffresTheme.inkTertiary)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1)
                        .background(
                            isOverdue ? ChiffresTheme.critical.opacity(0.12) : ChiffresTheme.surfaceSubtle,
                            in: Capsule()
                        )

                    Spacer(minLength: 6)

                    Text(SwissFormat.amount(totalCHF, currency: "CHF"))
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(isOverdue ? ChiffresTheme.critical : ChiffresTheme.inkSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)

                Rectangle()
                    .fill(isOverdue ? ChiffresTheme.critical.opacity(0.22) : ChiffresTheme.hairline)
                    .frame(height: 0.5)
            }
            .background(headerBackground)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }

    @ViewBuilder
    private var headerBackground: some View {
        if isOverdue {
            ZStack {
                ChiffresTheme.surface
                ChiffresTheme.critical.opacity(isHovered ? 0.10 : 0.065)
            }
        } else {
            isHovered ? ChiffresTheme.surfaceSubtle : ChiffresTheme.canvas
        }
    }
}

private struct DocumentSectionDot: View {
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

// MARK: - Swiss Timetable Document Row

private struct DocumentListRowView: View {
    let document: Document
    let section: DocumentListSection
    let clientName: String
    let projectName: String
    let isSelected: Bool
    let showDivider: Bool
    let onSelect: () -> Void

    @State private var isHovered = false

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
        VStack(spacing: 0) {
            ZStack(alignment: .leading) {
                VStack(alignment: .leading, spacing: 3.5) {
                    // Line 1: Client + Amount
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(hasClient ? clientName : "No Client")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(
                                isMuted
                                    ? ChiffresTheme.inkSecondary
                                    : (hasClient ? ChiffresTheme.inkPrimary : ChiffresTheme.inkTertiary)
                            )
                            .lineLimit(1)

                        Spacer(minLength: 6)

                        Text(SwissFormat.amount(document.totalDecimal, currency: document.currencyCode))
                            .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(isMuted ? ChiffresTheme.inkSecondary : ChiffresTheme.inkPrimary)
                            .strikethrough(section == .cancelled, color: ChiffresTheme.inkTertiary)
                            .lineLimit(1)
                    }

                    // Line 2: Project — Title (only if non-empty)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 11.5, weight: .regular))
                            .foregroundStyle(isMuted ? ChiffresTheme.inkTertiary : ChiffresTheme.inkSecondary)
                            .lineLimit(1)
                    }

                    // Line 3: Number · Lock · Date + Contextual Micro-Signal
                    HStack(spacing: 4) {
                        Text(displayNumber)
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(ChiffresTheme.inkTertiary)

                        if document.isLocked {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 8.5))
                                .foregroundStyle(ChiffresTheme.inkTertiary.opacity(0.75))
                        }

                        Text("·")
                            .font(.system(size: 11))
                            .foregroundStyle(ChiffresTheme.inkTertiary.opacity(0.6))

                        Text(SwissFormat.date(document.issueDate))
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(ChiffresTheme.inkTertiary)

                        Spacer(minLength: 6)

                        contextualTrailingSignal
                    }
                    .padding(.top, 1)
                }
                .padding(.leading, section == .overdue ? 12 : 10)
                .padding(.trailing, 10)
                .padding(.vertical, 8)
                .background(
                    isSelected
                        ? ChiffresTheme.listSelection
                        : (isHovered ? ChiffresTheme.surfaceSubtle.opacity(0.55) : Color.clear),
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )

                if section == .overdue {
                    Capsule()
                        .fill(ChiffresTheme.critical)
                        .frame(width: 2)
                        .padding(.vertical, 6)
                        .padding(.leading, 3)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .contentShape(Rectangle())
            .onHover { isHovered = $0 }
            .onTapGesture {
                onSelect()
            }

            if showDivider {
                Rectangle()
                    .fill(ChiffresTheme.hairline.opacity(0.6))
                    .frame(height: 0.5)
                    .padding(.horizontal, 14)
            }
        }
    }

    @ViewBuilder
    private var contextualTrailingSignal: some View {
        switch section {
        case .overdue:
            Text("\(document.daysOverdue())d overdue")
                .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(ChiffresTheme.critical)
                .padding(.horizontal, 6)
                .padding(.vertical, 1.5)
                .background(ChiffresTheme.critical.opacity(0.11), in: Capsule())
        case .open where document.status == .partiallyPaid:
            HStack(spacing: 4) {
                Circle()
                    .fill(ChiffresTheme.warning)
                    .frame(width: 5, height: 5)
                Text("Partial")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(ChiffresTheme.warning)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)
            .background(ChiffresTheme.warning.opacity(0.11), in: Capsule())
            .help("Remaining balance: \(SwissFormat.amount(document.balanceDecimal, currency: document.currencyCode))")
        case .open where document.kind == .invoice:
            if let dueDate = document.dueDate {
                Text("Due \(SwissFormat.shortDate(dueDate))")
                    .font(.system(size: 10.5).monospacedDigit())
                    .foregroundStyle(ChiffresTheme.inkTertiary)
            }
        default:
            EmptyView()
        }
    }
}

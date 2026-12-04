import SwiftUI
import ChiffresCore

struct TimeLogView: View {
    @Environment(AppState.self) private var appState

    // Quick-add state
    @State private var workDate: Date = Date()
    @State private var selectedClientId: String = ""
    @State private var selectedProjectId: String? = nil
    @State private var durationText: String = "1:00"
    @State private var rateText: String = "120"
    @State private var descriptionText: String = ""

    // Filters, search & sorting
    @State private var billingFilter: BillingFilter = .unbilled
    @State private var clientFilterId: String? = nil
    @State private var projectFilterId: String? = nil
    @State private var searchText: String = ""
    @State private var sortOrder: SortOrder = .dateDesc
    @State private var selectedEntryIds: Set<String> = []

    // Edit & management sheets
    @State private var editingEntry: TimeEntry? = nil
    @State private var showBulkEditSheet = false

    // Bill modal
    @State private var showBillSheet = false
    @State private var billEntryIdsOverride: [String]? = nil
    @State private var billGroupTitle = "Développement web"
    @State private var billInvoiceTitle = ""
    @State private var targetDraftInvoiceId: String? = nil

    // Confirmation alerts
    @State private var entryPendingDelete: TimeEntry? = nil
    @State private var showBulkDeleteConfirm = false
    @State private var entryPendingUnbill: TimeEntry? = nil

    enum BillingFilter: String, CaseIterable, Identifiable {
        case unbilled = "Unbilled"
        case all = "All"
        case billed = "Billed"
        var id: String { rawValue }
    }

    enum SortOrder: String, CaseIterable, Identifiable {
        case dateDesc = "Newest First"
        case dateAsc = "Oldest First"
        case durationDesc = "Longest First"
        case amountDesc = "Highest Amount"
        case clientAsc = "Client A–Z"
        var id: String { rawValue }
    }

    // MARK: - Derived Collections

    private var documentsById: [String: Document] {
        Dictionary(uniqueKeysWithValues: appState.documents.map { ($0.id, $0) })
    }

    private var filterClients: [Client] {
        let usedIds = Set(appState.timeEntries.map(\.clientId))
        return appState.clients.filter { !$0.archived || usedIds.contains($0.id) || $0.id == clientFilterId }
    }

    private var filterProjects: [Project] {
        if let cf = clientFilterId {
            let usedIds = Set(appState.timeEntries.filter { $0.clientId == cf }.compactMap(\.projectId))
            return appState.projects.filter { $0.clientId == cf && (!$0.archived || usedIds.contains($0.id) || $0.id == projectFilterId) }
        } else {
            let usedIds = Set(appState.timeEntries.compactMap(\.projectId))
            return appState.projects.filter { usedIds.contains($0.id) || $0.id == projectFilterId }
        }
    }

    private var filteredEntries: [TimeEntry] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = appState.timeEntries.filter { entry in
            switch billingFilter {
            case .unbilled: if entry.isBilled { return false }
            case .billed: if !entry.isBilled { return false }
            case .all: break
            }
            if let cf = clientFilterId, entry.clientId != cf { return false }
            if let pf = projectFilterId, entry.projectId != pf { return false }
            if !query.isEmpty {
                let cName = appState.clientName(for: entry.clientId).lowercased()
                let pName = appState.projectName(for: entry.projectId).lowercased()
                let invNum = entry.billedDocumentId.flatMap { documentsById[$0]?.number.lowercased() } ?? ""
                let hay = "\(entry.description.lowercased()) \(cName) \(pName) \(invNum) \(SwissFormat.date(entry.workDate))"
                if !hay.contains(query) { return false }
            }
            return true
        }

        switch sortOrder {
        case .dateDesc:
            return filtered.sorted {
                if $0.workDate != $1.workDate { return $0.workDate > $1.workDate }
                return $0.createdAt > $1.createdAt
            }
        case .dateAsc:
            return filtered.sorted {
                if $0.workDate != $1.workDate { return $0.workDate < $1.workDate }
                return $0.createdAt < $1.createdAt
            }
        case .durationDesc:
            return filtered.sorted {
                if $0.durationSeconds != $1.durationSeconds { return $0.durationSeconds > $1.durationSeconds }
                return $0.workDate > $1.workDate
            }
        case .amountDesc:
            return filtered.sorted {
                if $0.estimatedAmount != $1.estimatedAmount { return $0.estimatedAmount > $1.estimatedAmount }
                return $0.workDate > $1.workDate
            }
        case .clientAsc:
            return filtered.sorted {
                let c0 = appState.clientName(for: $0.clientId)
                let c1 = appState.clientName(for: $1.clientId)
                if c0 != c1 { return c0.localizedCaseInsensitiveCompare(c1) == .orderedAscending }
                return $0.workDate > $1.workDate
            }
        }
    }

    private var visibleUnbilledEntries: [TimeEntry] {
        filteredEntries.filter { !$0.isBilled }
    }

    private var selectedEntries: [TimeEntry] {
        visibleUnbilledEntries.filter { selectedEntryIds.contains($0.id) }
    }

    private var selectedClientIds: Set<String> {
        Set(selectedEntries.map(\.clientId))
    }

    private var billTargetEntries: [TimeEntry] {
        if let overrideIds = billEntryIdsOverride {
            let set = Set(overrideIds)
            return appState.timeEntries
                .filter { set.contains($0.id) && !$0.isBilled }
                .sorted { $0.workDate < $1.workDate }
        }
        return selectedEntries.sorted { $0.workDate < $1.workDate }
    }

    private var quickAddProjects: [Project] {
        appState.projects.filter { $0.clientId == selectedClientId && !$0.archived }
    }

    private var quickAddParsedSeconds: Int? {
        SwissFormat.parseDurationSeconds(durationText)
    }

    private var quickAddRateDecimal: Decimal {
        let rate = Decimal.parse(rateText)
        return rate > 0 ? rate : appState.profile.defaultHourlyRateDecimal
    }

    private var hasActiveFilters: Bool {
        clientFilterId != nil || projectFilterId != nil || !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: - Body

    var body: some View {
        VStack(spacing: 0) {
            // Top Header & Quick-Log Bar
            VStack(alignment: .leading, spacing: 12) {
                headerBar
                quickAddBox
                filterStrip
            }
            .padding(16)

            // Contextual Bulk Selection Bar
            if !selectedEntries.isEmpty {
                Divider()
                selectionActionBar
            }

            Divider()

            // Entries List
            if filteredEntries.isEmpty {
                ContentUnavailableView(
                    hasActiveFilters ? "No Matching Time Entries" : "No Time Entries",
                    systemImage: "clock",
                    description: Text(hasActiveFilters
                        ? "Try clearing your search or client/project filters."
                        : "Log work sessions above, double-click any row to edit, or select unbilled entries and click 'Bill Selected'.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(filteredEntries) { entry in
                        entryRow(entry)
                    }
                }
                .listStyle(.inset)
            }

            Divider()
            footerBar
        }
        .onAppear {
            if selectedClientId.isEmpty, let first = appState.clients.first(where: { !$0.archived }) {
                selectedClientId = first.id
                rateText = resolvedDefaultRate(clientId: first.id, projectId: nil).exactString
            }
        }
        .onChange(of: selectedClientId) { _, newClientId in
            selectedProjectId = nil
            rateText = resolvedDefaultRate(clientId: newClientId, projectId: nil).exactString
        }
        .onChange(of: selectedProjectId) { _, newProjectId in
            rateText = resolvedDefaultRate(clientId: selectedClientId, projectId: newProjectId).exactString
        }
        .onChange(of: clientFilterId) { _, newClientId in
            if let pf = projectFilterId,
               let proj = appState.projects.first(where: { $0.id == pf }),
               let cf = newClientId,
               proj.clientId != cf {
                projectFilterId = nil
            }
        }
        .onChange(of: appState.timeEntries) { _, newEntries in
            let unbilledIds = Set(newEntries.filter { !$0.isBilled }.map(\.id))
            selectedEntryIds = selectedEntryIds.intersection(unbilledIds)
        }
        .sheet(item: $editingEntry) { entry in
            TimeEntryEditorSheet(
                entry: entry,
                onSaved: { saved in
                    appState.reloadAll()
                    appState.showToast(saved.isBilled ? "Updated entry & synced draft invoice" : "Updated time entry")
                },
                onDeleted: { deletedId in
                    selectedEntryIds.remove(deletedId)
                    appState.reloadAll()
                    appState.showToast("Deleted time entry")
                },
                onUnbilled: { _ in
                    appState.reloadAll()
                    appState.showToast("Unbilled time entry & updated draft invoice")
                },
                onDuplicated: { copy, openInEditor in
                    appState.reloadAll()
                    appState.showToast("Duplicated as unbilled entry")
                    if openInEditor {
                        if billingFilter == .billed { billingFilter = .unbilled }
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(150))
                            editingEntry = copy
                        }
                    }
                },
                onOpenInvoice: { docId in
                    openInvoice(id: docId)
                }
            )
            .environment(appState)
        }
        .sheet(isPresented: $showBulkEditSheet) {
            BulkEditTimeEntriesSheet(entries: selectedEntries) { updatedCount in
                appState.reloadAll()
                appState.showToast("Updated \(updatedCount) time \(updatedCount == 1 ? "entry" : "entries")")
            }
            .environment(appState)
        }
        .sheet(isPresented: $showBillSheet) {
            billTimeSheet
        }
        .alert(
            "Delete Time Entry?",
            isPresented: Binding(
                get: { entryPendingDelete != nil },
                set: { if !$0 { entryPendingDelete = nil } }
            ),
            presenting: entryPendingDelete
        ) { entry in
            Button("Cancel", role: .cancel) { entryPendingDelete = nil }
            Button("Delete", role: .destructive) {
                deleteEntry(entry)
                entryPendingDelete = nil
            }
        } message: { entry in
            Text("Delete \"\(entry.description)\" (\(SwissFormat.date(entry.workDate)), \(SwissFormat.duration(entry.durationSeconds)))? This cannot be undone.")
        }
        .alert("Delete \(selectedEntries.count) Selected Entries?", isPresented: $showBulkDeleteConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Delete \(selectedEntries.count) Entries", role: .destructive) {
                deleteSelectedEntries()
            }
        } message: {
            let secs = selectedEntries.reduce(0) { $0 + $1.durationSeconds }
            let chf = selectedEntries.reduce(Decimal.zero) { $0 + $1.estimatedAmount }
            Text("Permanently delete \(selectedEntries.count) unbilled entries totaling \(SwissFormat.duration(secs)) (\(SwissFormat.amount(chf, currency: "CHF")))? This cannot be undone.")
        }
        .alert(
            "Unbill Time Entry?",
            isPresented: Binding(
                get: { entryPendingUnbill != nil },
                set: { if !$0 { entryPendingUnbill = nil } }
            ),
            presenting: entryPendingUnbill
        ) { entry in
            Button("Cancel", role: .cancel) { entryPendingUnbill = nil }
            Button("Unbill & Remove from Draft", role: .destructive) {
                unbillEntry(entry)
                entryPendingUnbill = nil
            }
        } message: { entry in
            if let docId = entry.billedDocumentId, let inv = documentsById[docId] {
                Text("Remove \"\(entry.description)\" from Draft Invoice \(inv.number), recalculate the invoice total, and return the entry to Unbilled?")
            } else {
                Text("Return \"\(entry.description)\" to Unbilled?")
            }
        }
    }

    // MARK: - Top Header

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Time Log").font(.title2.weight(.semibold))
                Text("Log, edit, and organize work sessions, then convert unbilled hours into grouped hourly invoice lines.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()

            let unbilledAll = appState.timeEntries.filter { !$0.isBilled }
            let totalSecs = unbilledAll.reduce(0) { $0 + $1.durationSeconds }
            let totalCHF = unbilledAll.reduce(Decimal.zero) { $0 + $1.estimatedAmount }
            HStack(spacing: 16) {
                VStack(alignment: .trailing) {
                    Text("Unbilled Total").font(.caption2).foregroundStyle(.secondary)
                    Text("\(SwissFormat.duration(totalSecs)) • \(SwissFormat.amount(totalCHF, currency: "CHF"))")
                        .font(.callout.weight(.semibold).monospacedDigit())
                }
                Button {
                    prepareBillSheet(overrideEntryIds: nil)
                } label: {
                    Label("Bill Selected (\(selectedEntries.count))", systemImage: "doc.badge.plus")
                }
                .buttonStyle(.borderedProminent)
                .disabled(selectedEntries.isEmpty || selectedClientIds.count > 1)
                .help(selectedClientIds.count > 1
                    ? "Selected entries span multiple clients. Filter or select entries for one client to bill together."
                    : "Convert selected unbilled entries into a grouped hourly invoice line")
            }
        }
    }

    // MARK: - Quick-Add Box

    private var quickAddBox: some View {
        GroupBox("Log Work Session") {
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    DatePicker("", selection: $workDate, displayedComponents: .date)
                        .labelsHidden()
                        .frame(width: 115)

                    Picker("Client", selection: $selectedClientId) {
                        ForEach(appState.clients.filter { !$0.archived }) { c in
                            Text(c.displayName).tag(c.id)
                        }
                    }
                    .labelsHidden()
                    .frame(minWidth: 160, maxWidth: 220)

                    Picker("Project", selection: $selectedProjectId) {
                        Text("No Project").tag(String?.none)
                        ForEach(quickAddProjects) { p in
                            Text(p.name).tag(Optional(p.id))
                        }
                    }
                    .labelsHidden()
                    .frame(minWidth: 140, maxWidth: 200)

                    TextField("1:30 / 1.5", text: $durationText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 82)
                        .help("Enter duration as HH:MM (e.g. 1:30), 1h30, 45m, or decimal hours (1.5)")

                    HStack(spacing: 2) {
                        TextField("120", text: $rateText)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 64)
                        Text("CHF/h").font(.caption).foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 4)

                    if let secs = quickAddParsedSeconds {
                        let est = ((Decimal(secs) / Decimal(3600)) * quickAddRateDecimal).rounded(scale: 2)
                        Text("\(SwissFormat.duration(secs)) • \(SwissFormat.amount(est, currency: "CHF"))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    } else if !durationText.trimmingCharacters(in: .whitespaces).isEmpty {
                        Text("Invalid duration")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                HStack(spacing: 10) {
                    TextField("What did you work on? (e.g. Bugs et petites modifications site internet)", text: $descriptionText)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { addSession() }

                    Button("Log Session") { addSession() }
                        .buttonStyle(.borderedProminent)
                        .disabled(selectedClientId.isEmpty
                            || descriptionText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            || quickAddParsedSeconds == nil)
                }
            }
            .padding(6)
        }
    }

    // MARK: - Filter, Search & Sort Strip

    private var filterStrip: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Picker("Status", selection: $billingFilter) {
                    ForEach(BillingFilter.allCases) { f in Text(f.rawValue).tag(f) }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 215)

                Picker("Client", selection: $clientFilterId) {
                    Text("All Clients").tag(String?.none)
                    ForEach(filterClients) { c in
                        Text(c.archived ? "\(c.displayName) (Archived)" : c.displayName).tag(Optional(c.id))
                    }
                }
                .labelsHidden()
                .frame(width: 185)

                if !filterProjects.isEmpty {
                    Picker("Project", selection: $projectFilterId) {
                        Text("All Projects").tag(String?.none)
                        ForEach(filterProjects) { p in
                            Text(p.archived ? "\(p.name) (Archived)" : p.name).tag(Optional(p.id))
                        }
                    }
                    .labelsHidden()
                    .frame(width: 165)
                }

                Spacer()

                Picker("Sort", selection: $sortOrder) {
                    ForEach(SortOrder.allCases) { order in
                        Text(order.rawValue).tag(order)
                    }
                }
                .labelsHidden()
                .frame(width: 140)
            }

            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("Search description, client, project, invoice #...", text: $searchText)
                        .textFieldStyle(.plain)
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.primary.opacity(0.14), lineWidth: 1))
                .frame(maxWidth: 360)

                if hasActiveFilters {
                    Button("Reset Filters") {
                        clientFilterId = nil
                        projectFilterId = nil
                        searchText = ""
                    }
                    .controlSize(.small)
                }

                Spacer()

                if !visibleUnbilledEntries.isEmpty && selectedEntries.count < visibleUnbilledEntries.count {
                    Button("Select All Visible Unbilled (\(visibleUnbilledEntries.count))") {
                        selectedEntryIds.formUnion(visibleUnbilledEntries.map(\.id))
                    }
                    .controlSize(.small)
                }
            }
        }
    }

    // MARK: - Selection Batch Action Bar

    private var selectionActionBar: some View {
        let selSecs = selectedEntries.reduce(0) { $0 + $1.durationSeconds }
        let selCHF = selectedEntries.reduce(Decimal.zero) { $0 + $1.estimatedAmount }
        let multiClient = selectedClientIds.count > 1

        return HStack(spacing: 12) {
            Image(systemName: "checkmark.square.fill")
                .foregroundStyle(Color.accentColor)

            Text("\(selectedEntries.count) selected • \(SwissFormat.duration(selSecs)) • \(SwissFormat.amount(selCHF, currency: "CHF"))")
                .font(.callout.weight(.medium).monospacedDigit())

            if multiClient {
                Label("\(selectedClientIds.count) clients — select 1 client to bill", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            Spacer()

            Button {
                showBulkEditSheet = true
            } label: {
                Label("Bulk Edit...", systemImage: "slider.horizontal.3")
            }
            .controlSize(.small)

            Button {
                prepareBillSheet(overrideEntryIds: nil)
            } label: {
                Label("Bill Selected...", systemImage: "doc.badge.plus")
            }
            .controlSize(.small)
            .disabled(multiClient)

            Button(role: .destructive) {
                showBulkDeleteConfirm = true
            } label: {
                Label("Delete Selected...", systemImage: "trash")
            }
            .controlSize(.small)

            Button("Clear") {
                selectedEntryIds.removeAll()
            }
            .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.accentColor.opacity(0.08))
    }

    // MARK: - Entry Row

    private func entryRow(_ entry: TimeEntry) -> some View {
        let linkedInvoice = entry.billedDocumentId.flatMap { documentsById[$0] }
        let isLockedBilled = linkedInvoice?.isLocked == true

        return HStack(spacing: 12) {
            if !entry.isBilled {
                Toggle("", isOn: Binding(
                    get: { selectedEntryIds.contains(entry.id) },
                    set: { checked in
                        if checked { selectedEntryIds.insert(entry.id) } else { selectedEntryIds.remove(entry.id) }
                    }
                ))
                .toggleStyle(.checkbox)
                .labelsHidden()
            } else if isLockedBilled {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .frame(width: 16)
                    .help("Billed on locked invoice \(linkedInvoice?.number ?? "")")
            } else {
                Image(systemName: "doc.text.fill")
                    .foregroundStyle(.blue)
                    .frame(width: 16)
                    .help("Linked to draft invoice \(linkedInvoice?.number ?? "")")
            }

            Text(SwissFormat.date(entry.workDate))
                .font(.callout.monospacedDigit())
                .frame(width: 82, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.description)
                    .font(.callout.weight(.medium))
                HStack(spacing: 6) {
                    Text(appState.clientName(for: entry.clientId))
                    let pName = appState.projectName(for: entry.projectId)
                    if !pName.isEmpty { Text("• \(pName)") }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer()

            Text(SwissFormat.duration(entry.durationSeconds))
                .font(.callout.weight(.semibold).monospacedDigit())
                .frame(width: 68, alignment: .trailing)

            Text("\(SwissFormat.amount(entry.hourlyRateDecimal))/h")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 72, alignment: .trailing)

            Text(SwissFormat.amount(entry.estimatedAmount, currency: "CHF"))
                .font(.callout.weight(.semibold).monospacedDigit())
                .frame(width: 96, alignment: .trailing)

            // Trailing Actions
            HStack(spacing: 6) {
                if let docId = entry.billedDocumentId {
                    Button {
                        openInvoice(id: docId)
                    } label: {
                        HStack(spacing: 3) {
                            if isLockedBilled {
                                Image(systemName: "lock.fill").font(.caption2)
                            }
                            Text(linkedInvoice.map { $0.isLocked ? $0.number : "Draft \($0.number)" } ?? "Invoice")
                                .font(.caption.monospacedDigit())
                        }
                    }
                    .buttonStyle(.link)
                    .frame(width: 84, alignment: .trailing)
                    .help("Open linked invoice")
                }

                Button {
                    editingEntry = entry
                } label: {
                    Image(systemName: isLockedBilled ? "eye" : "pencil")
                }
                .buttonStyle(.borderless)
                .help(isLockedBilled ? "View details (locked invoice)" : "Edit time entry")

                Menu {
                    entryActionsMenuItems(for: entry, linkedInvoice: linkedInvoice)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("More actions")

                if !entry.isBilled {
                    Button(role: .destructive) {
                        entryPendingDelete = entry
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .help("Delete entry")
                }
            }
            .frame(minWidth: 90, alignment: .trailing)
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            editingEntry = entry
        }
        .contextMenu {
            entryActionsMenuItems(for: entry, linkedInvoice: linkedInvoice)
        }
    }

    @ViewBuilder
    private func entryActionsMenuItems(for entry: TimeEntry, linkedInvoice: Document?) -> some View {
        let isLockedBilled = linkedInvoice?.isLocked == true

        Button {
            editingEntry = entry
        } label: {
            Label(isLockedBilled ? "Inspect Details..." : "Edit Entry...", systemImage: isLockedBilled ? "eye" : "pencil")
        }

        Button {
            duplicateEntry(entry, forToday: false)
        } label: {
            Label("Duplicate", systemImage: "doc.on.doc")
        }

        Button {
            duplicateEntry(entry, forToday: true)
        } label: {
            Label("Duplicate for Today", systemImage: "calendar.badge.plus")
        }

        if !entry.isBilled {
            Menu {
                Button("+15 min") { adjustDuration(entry, bySeconds: 900) }
                Button("+30 min") { adjustDuration(entry, bySeconds: 1800) }
                Button("+1 hour") { adjustDuration(entry, bySeconds: 3600) }
                Divider()
                Button("-15 min") { adjustDuration(entry, bySeconds: -900) }
                    .disabled(entry.durationSeconds <= 900)
            } label: {
                Label("Adjust Duration", systemImage: "clock.arrow.2.circlepath")
            }

            Divider()

            Button {
                prepareBillSheet(overrideEntryIds: [entry.id])
            } label: {
                Label("Bill This Entry...", systemImage: "doc.badge.plus")
            }

            Divider()

            Button(role: .destructive) {
                entryPendingDelete = entry
            } label: {
                Label("Delete Entry...", systemImage: "trash")
            }
        } else {
            Divider()

            if let docId = entry.billedDocumentId {
                Button {
                    openInvoice(id: docId)
                } label: {
                    Label("Open Invoice \(linkedInvoice?.number ?? "")", systemImage: "doc.plaintext")
                }
            }

            if !isLockedBilled {
                Button(role: .destructive) {
                    entryPendingUnbill = entry
                } label: {
                    Label("Unbill & Remove from Draft...", systemImage: "arrow.uturn.backward")
                }
            }
        }
    }

    // MARK: - Footer Summary Bar

    private var footerBar: some View {
        let shownSecs = filteredEntries.reduce(0) { $0 + $1.durationSeconds }
        let shownCHF = filteredEntries.reduce(Decimal.zero) { $0 + $1.estimatedAmount }
        let totalCount = appState.timeEntries.count

        return HStack {
            if filteredEntries.count == totalCount {
                Text("\(filteredEntries.count) \(filteredEntries.count == 1 ? "entry" : "entries")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("Showing \(filteredEntries.count) of \(totalCount) entries")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text("• Double-click a row to edit")
                .font(.caption)
                .foregroundStyle(.tertiary)

            Spacer()

            Text("Shown Total: \(SwissFormat.duration(shownSecs)) • \(SwissFormat.amount(shownCHF, currency: "CHF"))")
                .font(.caption.weight(.semibold).monospacedDigit())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
    }

    // MARK: - Bill Selected Time Modal

    private var billTimeSheet: some View {
        let entries = billTargetEntries
        let totalSecs = entries.reduce(0) { $0 + $1.durationSeconds }
        let totalCHF = entries.reduce(Decimal.zero) { $0 + $1.estimatedAmount }
        let uniqueClients = Set(entries.map(\.clientId))
        let primaryClientId = entries.first?.clientId
        let draftInvoices = appState.documents.filter {
            $0.kind == .invoice && !$0.isLocked && ($0.clientId == primaryClientId || primaryClientId == nil)
        }

        return VStack(alignment: .leading, spacing: 14) {
            Text("Bill \(entries.count) Time \(entries.count == 1 ? "Entry" : "Entries") (\(SwissFormat.duration(totalSecs)) • \(SwissFormat.amount(totalCHF, currency: "CHF")))")
                .font(.headline)

            if uniqueClients.count > 1 {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text("Selected entries belong to \(uniqueClients.count) different clients. Please select entries for a single client before billing.")
                        .font(.caption)
                }
                .padding(10)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }

            Form {
                TextField("Line Group Title", text: $billGroupTitle)
                Picker("Target Invoice", selection: $targetDraftInvoiceId) {
                    Text("Create New Draft 'Facture Horaire'").tag(String?.none)
                    ForEach(draftInvoices) { d in
                        Text("Append to Draft Invoice \(d.number) (\(d.title))").tag(Optional(d.id))
                    }
                }
                if targetDraftInvoiceId == nil {
                    TextField("Invoice Lead Title (optional)", text: $billInvoiceTitle)
                }
            }

            GroupBox("Preview of Grouped Invoice Line") {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(SwissFormat.duration(totalSecs)).font(.callout.monospacedDigit())
                        Text(billGroupTitle).font(.callout.weight(.bold))
                        Spacer()
                        Text(SwissFormat.amount(totalCHF, currency: "CHF")).font(.callout.weight(.semibold).monospacedDigit())
                    }
                    ForEach(entries) { e in
                        Text("• \(SwissFormat.shortDate(e.workDate)) - \(e.description)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(6)
            }

            HStack {
                Spacer()
                Button("Cancel") {
                    billEntryIdsOverride = nil
                    showBillSheet = false
                }
                .keyboardShortcut(.cancelAction)

                Button("Add to Invoice") {
                    guard let store = appState.store else { return }
                    do {
                        let inv = try store.billTimeEntries(
                            entryIds: entries.map(\.id),
                            groupTitle: billGroupTitle.isEmpty ? "Développement web" : billGroupTitle,
                            targetDocumentId: targetDraftInvoiceId,
                            invoiceTitle: billInvoiceTitle
                        )
                        if billEntryIdsOverride == nil {
                            selectedEntryIds.removeAll()
                        } else {
                            selectedEntryIds.subtract(entries.map(\.id))
                        }
                        billEntryIdsOverride = nil
                        showBillSheet = false
                        appState.reloadAll()
                        openInvoice(id: inv.id)
                        appState.showToast("Billed \(SwissFormat.duration(totalSecs)) to Invoice \(inv.number)")
                    } catch {
                        appState.errorAlertMessage = error.localizedDescription
                    }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(entries.isEmpty || uniqueClients.count > 1)
            }
        }
        .padding(20)
        .frame(width: 500)
    }

    // MARK: - Actions & Helpers

    private func resolvedDefaultRate(clientId: String, projectId: String?) -> Decimal {
        if let pid = projectId,
           let proj = appState.projects.first(where: { $0.id == pid }),
           let r = proj.defaultHourlyRateDecimal {
            return r
        }
        if let c = appState.clients.first(where: { $0.id == clientId }),
           let r = c.defaultHourlyRateDecimal {
            return r
        }
        return appState.profile.defaultHourlyRateDecimal
    }

    private func openInvoice(id: String) {
        appState.selectedSection = .invoices
        appState.selectedDocumentId = id
    }

    private func prepareBillSheet(overrideEntryIds: [String]?) {
        billEntryIdsOverride = overrideEntryIds
        targetDraftInvoiceId = nil
        billGroupTitle = "Développement web"
        billInvoiceTitle = ""
        showBillSheet = true
    }

    private func addSession() {
        guard let store = appState.store,
              !selectedClientId.isEmpty,
              let secs = quickAddParsedSeconds else { return }
        let desc = descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !desc.isEmpty else { return }
        let entry = TimeEntry(
            clientId: selectedClientId,
            projectId: selectedProjectId,
            workDate: workDate,
            durationSeconds: secs,
            hourlyRate: quickAddRateDecimal,
            description: desc
        )
        do {
            try store.saveTimeEntry(entry)
            descriptionText = ""
            appState.reloadAll()
            appState.showToast("Logged \(SwissFormat.duration(secs))")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func duplicateEntry(_ entry: TimeEntry, forToday: Bool) {
        guard let store = appState.store else { return }
        do {
            _ = try store.duplicateTimeEntry(id: entry.id, workDate: forToday ? Date() : nil)
            appState.reloadAll()
            appState.showToast(forToday ? "Duplicated entry for today" : "Duplicated time entry")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func adjustDuration(_ entry: TimeEntry, bySeconds delta: Int) {
        guard let store = appState.store else { return }
        let updatedSeconds = entry.durationSeconds + delta
        guard updatedSeconds > 0 else { return }
        var copy = entry
        copy.durationSeconds = updatedSeconds
        do {
            _ = try store.updateTimeEntry(copy, syncLinkedDraftInvoice: true)
            appState.reloadAll()
            appState.showToast("Updated duration to \(SwissFormat.duration(updatedSeconds))")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func deleteEntry(_ entry: TimeEntry) {
        guard let store = appState.store else { return }
        do {
            try store.deleteTimeEntry(id: entry.id)
            selectedEntryIds.remove(entry.id)
            appState.reloadAll()
            appState.showToast("Deleted time entry")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func deleteSelectedEntries() {
        guard let store = appState.store else { return }
        let ids = selectedEntries.map(\.id)
        guard !ids.isEmpty else { return }
        do {
            let deleted = try store.deleteTimeEntries(ids: ids)
            selectedEntryIds.subtract(ids)
            appState.reloadAll()
            appState.showToast("Deleted \(deleted) time \(deleted == 1 ? "entry" : "entries")")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func unbillEntry(_ entry: TimeEntry) {
        guard let store = appState.store else { return }
        do {
            _ = try store.unbillTimeEntries(ids: [entry.id], removeFromInvoice: true)
            appState.reloadAll()
            appState.showToast("Unbilled entry & updated draft invoice")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }
}

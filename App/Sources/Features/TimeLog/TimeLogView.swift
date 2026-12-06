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

    // Calendar mode
    @AppStorage("timeLog.viewMode") private var viewModeRaw: String = "list"
    @State private var visibleMonth: Date = Calendar.current.dateInterval(of: .month, for: Date())?.start ?? Date()
    @State private var selectedDay: Date = Date()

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
            if viewModeRaw == "week" {
                weekContent
            } else if viewModeRaw == "calendar" {
                calendarContent
            } else if filteredEntries.isEmpty {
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
                Picker("View", selection: $viewModeRaw) {
                    Image(systemName: "list.bullet").tag("list").help("List")
                    Image(systemName: "calendar.day.timeline.left").tag("week").help("Week")
                    Image(systemName: "calendar").tag("calendar").help("Month")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 120)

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
                .buttonStyle(.chiffresPrimary)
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
                        .buttonStyle(.chiffresPrimary)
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

                if viewModeRaw == "list" {
                    Picker("Sort", selection: $sortOrder) {
                        ForEach(SortOrder.allCases) { order in
                            Text(order.rawValue).tag(order)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 140)
                }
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
                    .buttonStyle(.chiffresLink)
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

            Text(viewModeRaw == "week" ? "• Drag to create · drag a block to move · drag its bottom edge to resize" : viewModeRaw == "calendar" ? "• Drag an entry onto a day to move it" : "• Double-click a row to edit")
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
                .buttonStyle(.chiffresPrimary)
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

// MARK: - Calendar View

/// Compact "h:mm" used inside calendar cells.
private func shortHM(_ seconds: Int) -> String {
    let m = (seconds + 30) / 60
    return String(format: "%d:%02d", m / 60, m % 60)
}

private var mondayCalendar: Calendar {
    var c = Calendar.current
    c.firstWeekday = 2
    return c
}

struct TimeLogMonthGrid: View {
    let month: Date
    let selectedDay: Date
    let entries: [TimeEntry]
    var onSelect: (Date) -> Void
    var onDropEntry: (String, Date) -> Void

    private var cal: Calendar { mondayCalendar }

    private var byDay: [Date: [TimeEntry]] {
        Dictionary(grouping: entries) { cal.startOfDay(for: $0.workDate) }
    }

    private var weeks: [[Date]] {
        guard let first = cal.dateInterval(of: .month, for: month)?.start,
              let weekStart = cal.dateInterval(of: .weekOfYear, for: first)?.start,
              let days = cal.range(of: .day, in: .month, for: first)?.count else { return [] }
        let offset = cal.dateComponents([.day], from: weekStart, to: first).day ?? 0
        let rows = Int(ceil(Double(offset + days) / 7))
        return (0..<rows).map { r in
            (0..<7).map { c in cal.date(byAdding: .day, value: r * 7 + c, to: weekStart) ?? weekStart }
        }
    }

    private var weekdaySymbols: [String] {
        let s = cal.shortWeekdaySymbols
        return (0..<7).map { s[(cal.firstWeekday - 1 + $0) % 7] }
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                ForEach(weekdaySymbols, id: \.self) { sym in
                    Text(sym)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
                Text("Week")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 52)
            }
            ForEach(weeks, id: \.first) { week in
                HStack(spacing: 6) {
                    ForEach(week, id: \.self) { day in dayCell(day) }
                    weekTotal(week)
                }
                .frame(maxHeight: .infinity)
            }
        }
    }

    private func weekTotal(_ week: [Date]) -> some View {
        let secs = week.reduce(0) { $0 + (byDay[cal.startOfDay(for: $1)] ?? []).reduce(0) { $0 + $1.durationSeconds } }
        return Text(secs > 0 ? shortHM(secs) : "–")
            .font(.caption.monospacedDigit())
            .foregroundStyle(secs > 0 ? .secondary : .tertiary)
            .frame(width: 52)
    }

    private func dayCell(_ day: Date) -> some View {
        let dayEntries = (byDay[cal.startOfDay(for: day)] ?? [])
        let secs = dayEntries.reduce(0) { $0 + $1.durationSeconds }
        let inMonth = cal.isDate(day, equalTo: month, toGranularity: .month)
        let isToday = cal.isDateInToday(day)
        let isSelected = cal.isDate(day, inSameDayAs: selectedDay)
        let intensity = min(1.0, Double(secs) / 3600 / 8)

        return Button { onSelect(day) } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(cal.component(.day, from: day))")
                    .font(.callout.weight(isToday ? .bold : .regular).monospacedDigit())
                    .foregroundStyle(isToday ? Color.white : Color.primary)
                    .frame(minWidth: 22, minHeight: 22)
                    .background(Circle().fill(isToday ? Color.accentColor : .clear))
                Spacer(minLength: 0)
                if secs > 0 {
                    Text(shortHM(secs))
                        .font(.callout.weight(.semibold).monospacedDigit())
                    HStack(spacing: 3) {
                        ForEach(Array(dayEntries.prefix(5).enumerated()), id: \.offset) { _, e in
                            Circle()
                                .fill(e.isBilled ? Color.green : Color.accentColor)
                                .frame(width: 5, height: 5)
                        }
                        if dayEntries.count > 5 {
                            Text("+\(dayEntries.count - 5)").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .frame(minHeight: 70)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(secs > 0 ? Color.accentColor.opacity(0.08 + 0.22 * intensity) : Color.primary.opacity(0.03))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 2)
            )
            .opacity(inMonth ? 1 : 0.4)
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .dropDestination(for: String.self) { ids, _ in
            guard let id = ids.first else { return false }
            onDropEntry(id, day)
            return true
        }
        .accessibilityLabel("\(SwissFormat.date(day)), \(secs > 0 ? shortHM(secs) + " hours logged" : "nothing logged")")
    }
}

extension TimeLogView {
    fileprivate var monthEntries: [TimeEntry] {
        let cal = mondayCalendar
        return filteredEntries.filter { cal.isDate($0.workDate, equalTo: visibleMonth, toGranularity: .month) }
    }

    fileprivate var selectedDayEntries: [TimeEntry] {
        let cal = mondayCalendar
        return filteredEntries
            .filter { cal.isDate($0.workDate, inSameDayAs: selectedDay) }
            .sorted { $0.createdAt < $1.createdAt }
    }

    fileprivate func shiftMonth(_ delta: Int) {
        let cal = mondayCalendar
        if let m = cal.date(byAdding: .month, value: delta, to: visibleMonth) {
            visibleMonth = m
        }
    }

    fileprivate func select(day: Date) {
        selectedDay = day
        workDate = day
        let cal = mondayCalendar
        if !cal.isDate(day, equalTo: visibleMonth, toGranularity: .month) {
            visibleMonth = cal.dateInterval(of: .month, for: day)?.start ?? day
        }
    }

    fileprivate func goToToday() {
        select(day: Date())
        visibleMonth = mondayCalendar.dateInterval(of: .month, for: Date())?.start ?? Date()
    }

    fileprivate func moveEntry(id: String, to day: Date) {
        guard let store = appState.store,
              let entry = appState.timeEntries.first(where: { $0.id == id }),
              !entry.isBilled,
              !mondayCalendar.isDate(entry.workDate, inSameDayAs: day) else { return }
        var copy = entry
        copy.workDate = day
        do {
            _ = try store.updateTimeEntry(copy, syncLinkedDraftInvoice: true)
            appState.reloadAll()
            appState.showToast("Moved to \(SwissFormat.date(day))")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    var calendarContent: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                calendarToolbar
                TimeLogMonthGrid(
                    month: visibleMonth,
                    selectedDay: selectedDay,
                    entries: monthEntries,
                    onSelect: { select(day: $0) },
                    onDropEntry: { moveEntry(id: $0, to: $1) }
                )
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            dayPanel
                .frame(width: 340)
        }
    }

    private var calendarToolbar: some View {
        let secs = monthEntries.reduce(0) { $0 + $1.durationSeconds }
        let chf = monthEntries.reduce(Decimal.zero) { $0 + $1.estimatedAmount }
        let fmt: Date.FormatStyle = .dateTime.month(.wide).year()
        return HStack(spacing: 10) {
            Text(visibleMonth.formatted(fmt))
                .font(.title3.weight(.semibold))
            HStack(spacing: 2) {
                Button { shiftMonth(-1) } label: { Image(systemName: "chevron.left") }
                    .help("Previous month")
                Button("Today") { goToToday() }
                Button { shiftMonth(1) } label: { Image(systemName: "chevron.right") }
                    .help("Next month")
            }
            .controlSize(.small)
            Spacer()
            Text("\(SwissFormat.duration(secs)) · \(SwissFormat.amount(chf, currency: "CHF"))")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }

    private var dayPanel: some View {
        let entries = selectedDayEntries
        let secs = entries.reduce(0) { $0 + $1.durationSeconds }
        let chf = entries.reduce(Decimal.zero) { $0 + $1.estimatedAmount }
        let unbilledIds = entries.filter { !$0.isBilled }.map(\.id)
        let dayFmt: Date.FormatStyle = .dateTime.weekday(.wide).day().month(.wide)

        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(selectedDay.formatted(dayFmt))
                    .font(.headline)
                HStack {
                    Text(entries.isEmpty ? "Nothing logged" : "\(SwissFormat.duration(secs)) · \(SwissFormat.amount(chf, currency: "CHF"))")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer()
                    if !unbilledIds.isEmpty {
                        Button("Select day") { selectedEntryIds.formUnion(unbilledIds) }
                            .controlSize(.small)
                    }
                }
            }
            .padding(16)

            Divider()

            if entries.isEmpty {
                ContentUnavailableView(
                    "No entries",
                    systemImage: "calendar.badge.plus",
                    description: Text("Use the form above to log time on this day, or drag an entry here from another day.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(entries) { entry in
                        compactEntryRow(entry)
                    }
                }
                .listStyle(.inset)
            }
        }
        .dropDestination(for: String.self) { ids, _ in
            guard let id = ids.first else { return false }
            moveEntry(id: id, to: selectedDay)
            return true
        }
    }

    private func compactEntryRow(_ entry: TimeEntry) -> some View {
        let linkedInvoice = entry.billedDocumentId.flatMap { documentsById[$0] }
        let isLockedBilled = linkedInvoice?.isLocked == true
        let pName = appState.projectName(for: entry.projectId)

        return HStack(alignment: .top, spacing: 10) {
            if !entry.isBilled {
                Toggle("", isOn: Binding(
                    get: { selectedEntryIds.contains(entry.id) },
                    set: { checked in
                        if checked { selectedEntryIds.insert(entry.id) } else { selectedEntryIds.remove(entry.id) }
                    }
                ))
                .toggleStyle(.checkbox)
                .labelsHidden()
            } else {
                Image(systemName: isLockedBilled ? "checkmark.circle.fill" : "doc.text.fill")
                    .foregroundStyle(isLockedBilled ? Color.green : Color.blue)
                    .frame(width: 16)
                    .help(isLockedBilled ? "Billed on locked invoice \(linkedInvoice?.number ?? "")" : "Linked to draft invoice \(linkedInvoice?.number ?? "")")
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.description)
                    .font(.callout.weight(.medium))
                    .lineLimit(3)
                Text(pName.isEmpty ? appState.clientName(for: entry.clientId) : "\(appState.clientName(for: entry.clientId)) · \(pName)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            VStack(alignment: .trailing, spacing: 2) {
                Text(SwissFormat.duration(entry.durationSeconds))
                    .font(.callout.weight(.semibold).monospacedDigit())
                Text(SwissFormat.amount(entry.estimatedAmount, currency: "CHF"))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Menu {
                entryActionsMenuItems(for: entry, linkedInvoice: linkedInvoice)
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { editingEntry = entry }
        .contextMenu { entryActionsMenuItems(for: entry, linkedInvoice: linkedInvoice) }
        .draggable(entry.isBilled ? "" : entry.id)
    }
}

// MARK: - Weekly Planner

/// Time-grid week view. Entries with a start time sit on the grid; entries without one wait in the
/// "Unscheduled" strip and can be dragged onto the grid. Drag on empty space to create, drag a block to
/// move it (time and day), drag its bottom edge to resize. Everything snaps to 15 minutes.
struct TimeLogWeekView: View {
    @Environment(AppState.self) private var appState

    let weekStart: Date
    let entries: [TimeEntry]
    @Binding var selectedEntryIds: Set<String>
    var onMove: (TimeEntry, Date, Int) -> Void
    var onResize: (TimeEntry, Int) -> Void
    var onCreate: (Date, Int, Int) -> Void
    var onEdit: (TimeEntry) -> Void
    var onSelectDay: (Date) -> Void
    var menu: (TimeEntry) -> AnyView

    private let hourHeight: CGFloat = 56
    private let gutter: CGFloat = 48
    private let snapMinutes = 15

    private struct DragState { var id: String; var dx: CGFloat; var dy: CGFloat; var resize: Bool }
    private struct Creating { var day: Date; var y0: CGFloat; var y1: CGFloat }
    private struct Placed { let entry: TimeEntry; let lane: Int; let lanes: Int }

    @State private var drag: DragState?
    @State private var creating: Creating?

    private var cal: Calendar { mondayCalendar }
    private var days: [Date] { (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: weekStart) } }

    // MARK: Helpers

    private func entries(on day: Date) -> [TimeEntry] {
        entries.filter { cal.isDate($0.workDate, inSameDayAs: day) }
    }
    private func scheduled(on day: Date) -> [TimeEntry] { entries(on: day).filter { $0.startMinutes != nil } }
    private func unscheduled(on day: Date) -> [TimeEntry] { entries(on: day).filter { $0.startMinutes == nil } }

    private func snap(_ minutes: Int) -> Int {
        Int((Double(minutes) / Double(snapMinutes)).rounded()) * snapMinutes
    }
    private func minutes(forY y: CGFloat) -> Int { Int(y / hourHeight * 60) }
    private func timeString(_ m: Int) -> String { String(format: "%02d:%02d", (m / 60) % 24, m % 60) }

    private func layout(_ es: [TimeEntry]) -> [Placed] {
        let sorted = es.sorted { ($0.startMinutes ?? 0) < ($1.startMinutes ?? 0) }
        var result: [Placed] = []
        var cluster: [(TimeEntry, Int)] = []
        var laneEnds: [Int] = []
        var clusterEnd = -1
        func flush() {
            let n = max(1, laneEnds.count)
            for (e, l) in cluster { result.append(Placed(entry: e, lane: l, lanes: n)) }
            cluster = []; laneEnds = []; clusterEnd = -1
        }
        for e in sorted {
            let s = e.startMinutes ?? 0
            let en = s + max(15, e.durationSeconds / 60)
            if !cluster.isEmpty && s >= clusterEnd { flush() }
            if let l = laneEnds.firstIndex(where: { $0 <= s }) {
                laneEnds[l] = en; cluster.append((e, l))
            } else {
                laneEnds.append(en); cluster.append((e, laneEnds.count - 1))
            }
            clusterEnd = max(clusterEnd, en)
        }
        flush()
        return result
    }

    private func dayTotal(_ day: Date) -> Int {
        entries(on: day).reduce(0) { $0 + $1.durationSeconds }
    }

    private func entryColor(_ e: TimeEntry) -> Color {
        e.isBilled ? .green : .accentColor
    }

    // MARK: Body

    var body: some View {
        GeometryReader { geo in
            let colW = max(60, (geo.size.width - gutter) / 7)
            VStack(spacing: 0) {
                dayHeaders(colW: colW)
                if days.contains(where: { !unscheduled(on: $0).isEmpty }) {
                    unscheduledStrip(colW: colW)
                }
                Divider()
                ScrollViewReader { proxy in
                    ScrollView {
                        ZStack(alignment: .topLeading) {
                            hourRows
                            HStack(spacing: 0) {
                                Color.clear.frame(width: gutter, height: 1)
                                ForEach(Array(days.enumerated()), id: \.element) { idx, day in
                                    dayColumn(day, index: idx, colW: colW)
                                        .zIndex(drag.map { d in scheduled(on: day).contains { $0.id == d.id } ? 1 : 0 } ?? 0)
                                }
                            }
                        }
                    }
                    .onAppear { scrollToWork(proxy) }
                    .onChange(of: weekStart) { _, _ in scrollToWork(proxy) }
                }
            }
        }
    }

    private func scrollToWork(_ proxy: ScrollViewProxy) {
        let earliest = days.flatMap { scheduled(on: $0) }.compactMap(\.startMinutes).min()
        let hour = max(0, min(18, (earliest.map { $0 / 60 - 1 }) ?? 7))
        DispatchQueue.main.async { proxy.scrollTo(hour, anchor: .top) }
    }

    // MARK: Headers

    private func dayHeaders(colW: CGFloat) -> some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: gutter, height: 1)
            ForEach(days, id: \.self) { day in
                let isToday = cal.isDateInToday(day)
                let secs = dayTotal(day)
                Button { onSelectDay(day) } label: {
                    VStack(spacing: 3) {
                        Text(day.formatted(.dateTime.weekday(.abbreviated)))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(isToday ? Color.accentColor : .secondary)
                        Text("\(cal.component(.day, from: day))")
                            .font(.title3.weight(isToday ? .bold : .regular).monospacedDigit())
                            .foregroundStyle(isToday ? Color.white : Color.primary)
                            .frame(minWidth: 30, minHeight: 30)
                            .background(Circle().fill(isToday ? Color.accentColor : .clear))
                        Text(secs > 0 ? shortHM(secs) : " ")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .frame(width: colW)
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func unscheduledStrip(colW: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Text("No time")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .frame(width: gutter, alignment: .trailing)
                .padding(.trailing, 6)
                .padding(.top, 4)
            ForEach(days, id: \.self) { day in
                VStack(spacing: 3) {
                    ForEach(unscheduled(on: day)) { e in chip(e) }
                }
                .frame(width: colW)
                .padding(.horizontal, 2)
            }
        }
        .padding(.bottom, 6)
    }

    private func chip(_ e: TimeEntry) -> some View {
        let selected = selectedEntryIds.contains(e.id)
        return HStack(spacing: 4) {
            Text(e.description).lineLimit(1)
            Spacer(minLength: 2)
            Text(shortHM(e.durationSeconds)).monospacedDigit()
        }
        .font(.caption2)
        .padding(.horizontal, 6).padding(.vertical, 3)
        .frame(maxWidth: .infinity)
        .background(entryColor(e).opacity(selected ? 0.35 : 0.16), in: RoundedRectangle(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(selected ? entryColor(e) : .clear, lineWidth: 1.5))
        .onTapGesture(count: 2) { onEdit(e) }
        .onTapGesture { toggleSelection(e) }
        .contextMenu { menu(e) }
        .draggable(e.isBilled ? "" : e.id)
        .help("\(e.description) · drag onto the grid to schedule")
    }

    private func toggleSelection(_ e: TimeEntry) {
        guard !e.isBilled else { return }
        if selectedEntryIds.contains(e.id) { selectedEntryIds.remove(e.id) } else { selectedEntryIds.insert(e.id) }
    }

    // MARK: Grid

    private var hourRows: some View {
        VStack(spacing: 0) {
            ForEach(0..<24, id: \.self) { h in
                ZStack(alignment: .topLeading) {
                    HStack(spacing: 0) {
                        Color.clear.frame(width: gutter, height: 1)
                        Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
                    }
                    if h > 0 {
                        Text(String(format: "%02d:00", h))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.tertiary)
                            .frame(width: gutter - 8, alignment: .trailing)
                            .offset(y: -7)
                    }
                }
                .frame(height: hourHeight, alignment: .top)
                .id(h)
            }
        }
    }

    private func dayColumn(_ day: Date, index: Int, colW: CGFloat) -> some View {
        let placed = layout(scheduled(on: day))
        let isToday = cal.isDateInToday(day)

        return ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(isToday ? Color.accentColor.opacity(0.05) : Color.clear)
            Rectangle()
                .fill(Color.primary.opacity(0.06))
                .frame(width: 1)

            Color.clear
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 6)
                        .onChanged { v in creating = Creating(day: day, y0: v.startLocation.y, y1: v.location.y) }
                        .onEnded { v in
                            creating = nil
                            let a = snap(minutes(forY: min(v.startLocation.y, v.location.y)))
                            let b = snap(minutes(forY: max(v.startLocation.y, v.location.y)))
                            let start = max(0, min(a, 1440 - snapMinutes))
                            onCreate(day, start, max(snapMinutes, min(b - a, 1440 - start)))
                        }
                )
                .simultaneousGesture(
                    SpatialTapGesture(count: 2).onEnded { v in
                        let start = max(0, min(snap(minutes(forY: v.location.y) - 30), 1440 - 60))
                        onCreate(day, start, 60)
                    }
                )

            if let c = creating, c.day == day {
                let a = snap(minutes(forY: min(c.y0, c.y1)))
                let b = snap(minutes(forY: max(c.y0, c.y1)))
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.accentColor.opacity(0.25))
                    .overlay(alignment: .topLeading) {
                        Text("\(timeString(a))–\(timeString(max(b, a + snapMinutes)))")
                            .font(.caption2.monospacedDigit()).padding(4)
                    }
                    .frame(width: colW - 6, height: CGFloat(max(snapMinutes, b - a)) / 60 * hourHeight)
                    .offset(x: 3, y: CGFloat(a) / 60 * hourHeight)
                    .allowsHitTesting(false)
            }

            ForEach(placed, id: \.entry.id) { p in
                block(p, index: index, colW: colW)
            }

            if isToday {
                TimelineView(.everyMinute) { ctx in
                    let m = cal.component(.hour, from: ctx.date) * 60 + cal.component(.minute, from: ctx.date)
                    Rectangle()
                        .fill(Color.red)
                        .frame(height: 1.5)
                        .overlay(alignment: .leading) { Circle().fill(Color.red).frame(width: 7, height: 7).offset(x: -3) }
                        .offset(y: CGFloat(m) / 60 * hourHeight)
                }
                .allowsHitTesting(false)
            }
        }
        .frame(width: colW, height: hourHeight * 24)
        .dropDestination(for: String.self) { ids, loc in
            guard let id = ids.first,
                  let e = entries.first(where: { $0.id == id }), !e.isBilled else { return false }
            let start = max(0, min(snap(minutes(forY: loc.y)), 1440 - snapMinutes))
            onMove(e, day, start)
            return true
        }
    }

    private func block(_ p: Placed, index: Int, colW: CGFloat) -> some View {
        let e = p.entry
        let start = e.startMinutes ?? 0
        let d = (drag?.id == e.id) ? drag : nil
        let moveDX = (d != nil && d!.resize == false) ? d!.dx : 0
        let moveDY = (d != nil && d!.resize == false) ? d!.dy : 0
        let durMin = max(snapMinutes, e.durationSeconds / 60)
        var heightMin = min(durMin, 1440 - start)
        if let d, d.resize {
            heightMin = max(snapMinutes, min(snap(durMin + minutes(forY: d.dy)), 1440 - start))
        }
        let laneW = (colW - 6) / CGFloat(p.lanes)
        let height = max(18, CGFloat(heightMin) / 60 * hourHeight - 2)
        let selected = selectedEntryIds.contains(e.id)
        let tint = entryColor(e)
        let pName = appState.projectName(for: e.projectId)
        let who = pName.isEmpty ? appState.clientName(for: e.clientId) : "\(appState.clientName(for: e.clientId)) · \(pName)"

        var shownStart = start
        if let d, !d.resize { shownStart = max(0, min(snap(start + minutes(forY: d.dy)), 1440 - snapMinutes)) }

        return ZStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 1) {
                Text(e.description)
                    .font(.caption.weight(.semibold))
                    .lineLimit(height > 52 ? 3 : 1)
                if height > 34 {
                    Text(who).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                if height > 48 {
                    Text("\(timeString(shownStart))–\(timeString(shownStart + heightMin))")
                        .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 6).padding(.vertical, 3)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(tint.opacity(selected ? 0.42 : 0.24), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(tint.opacity(selected ? 1 : 0.5), lineWidth: selected ? 2 : 1))
            .contentShape(RoundedRectangle(cornerRadius: 6))
            .onTapGesture(count: 2) { onEdit(e) }
            .onTapGesture { toggleSelection(e) }
            .gesture(
                DragGesture(minimumDistance: 5)
                    .onChanged { v in drag = DragState(id: e.id, dx: v.translation.width, dy: v.translation.height, resize: false) }
                    .onEnded { v in
                        let dayShift = Int((v.translation.width / colW).rounded())
                        let newIdx = max(0, min(6, index + dayShift))
                        let newStart = max(0, min(snap(start + minutes(forY: v.translation.height)), 1440 - snapMinutes))
                        drag = nil
                        onMove(e, days[newIdx], newStart)
                    },
                including: e.isBilled ? .subviews : .all
            )

            if !e.isBilled {
                Color.clear
                    .frame(height: 8)
                    .contentShape(Rectangle())
                    .pointerStyle(.rowResize)
                    .gesture(
                        DragGesture(minimumDistance: 2)
                            .onChanged { v in drag = DragState(id: e.id, dx: 0, dy: v.translation.height, resize: true) }
                            .onEnded { v in
                                let newDur = max(snapMinutes, min(snap(durMin + minutes(forY: v.translation.height)), 1440 - start))
                                drag = nil
                                onResize(e, newDur * 60)
                            }
                    )
            }
        }
        .frame(width: laneW - 2, height: height)
        .offset(x: 3 + laneW * CGFloat(p.lane) + moveDX, y: CGFloat(start) / 60 * hourHeight + moveDY)
        .shadow(color: .black.opacity(d != nil ? 0.25 : 0), radius: 6, y: 3)
        .zIndex(d != nil ? 10 : 0)
        .contextMenu { menu(e) }
        .help("\(e.description) · \(who)")
    }
}

extension TimeLogView {
    fileprivate var weekStart: Date {
        mondayCalendar.dateInterval(of: .weekOfYear, for: selectedDay)?.start ?? selectedDay
    }

    fileprivate func shiftWeek(_ delta: Int) {
        if let d = mondayCalendar.date(byAdding: .day, value: 7 * delta, to: selectedDay) { select(day: d) }
    }

    fileprivate func weekMove(_ entry: TimeEntry, to day: Date, start: Int) {
        guard let store = appState.store, !entry.isBilled else { return }
        if mondayCalendar.isDate(entry.workDate, inSameDayAs: day) && entry.startMinutes == start { return }
        var copy = entry
        copy.workDate = day
        copy.startMinutes = start
        do {
            _ = try store.updateTimeEntry(copy, syncLinkedDraftInvoice: true)
            appState.reloadAll()
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    fileprivate func weekResize(_ entry: TimeEntry, seconds: Int) {
        guard let store = appState.store, !entry.isBilled, seconds != entry.durationSeconds else { return }
        var copy = entry
        copy.durationSeconds = seconds
        do {
            _ = try store.updateTimeEntry(copy, syncLinkedDraftInvoice: true)
            appState.reloadAll()
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    fileprivate func weekCreate(day: Date, start: Int, minutes: Int) {
        guard let store = appState.store else { return }
        guard !selectedClientId.isEmpty else {
            appState.showToast("Pick a client in the form above first")
            return
        }
        let desc = descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)
        let entry = TimeEntry(
            clientId: selectedClientId,
            projectId: selectedProjectId,
            workDate: day,
            durationSeconds: minutes * 60,
            hourlyRate: quickAddRateDecimal,
            description: desc.isEmpty ? "Work session" : desc,
            startMinutes: start
        )
        do {
            try store.saveTimeEntry(entry)
            descriptionText = ""
            appState.reloadAll()
            editingEntry = entry
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    fileprivate var weekEntries: [TimeEntry] {
        let end = mondayCalendar.date(byAdding: .day, value: 7, to: weekStart) ?? weekStart
        return filteredEntries.filter { $0.workDate >= weekStart && $0.workDate < end }
    }

    var weekContent: some View {
        let es = weekEntries
        let secs = es.reduce(0) { $0 + $1.durationSeconds }
        let chf = es.reduce(Decimal.zero) { $0 + $1.estimatedAmount }
        let end = mondayCalendar.date(byAdding: .day, value: 6, to: weekStart) ?? weekStart
        let week = mondayCalendar.component(.weekOfYear, from: weekStart)
        let range = "\(weekStart.formatted(.dateTime.day().month(.abbreviated))) – \(end.formatted(.dateTime.day().month(.abbreviated).year()))"

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text(range).font(.title3.weight(.semibold))
                Text("Week \(week)").font(.callout).foregroundStyle(.secondary)
                HStack(spacing: 2) {
                    Button { shiftWeek(-1) } label: { Image(systemName: "chevron.left") }
                        .help("Previous week")
                    Button("Today") { goToToday() }
                    Button { shiftWeek(1) } label: { Image(systemName: "chevron.right") }
                        .help("Next week")
                }
                .controlSize(.small)
                Spacer()
                Text("\(SwissFormat.duration(secs)) · \(SwissFormat.amount(chf, currency: "CHF"))")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            TimeLogWeekView(
                weekStart: weekStart,
                entries: es,
                selectedEntryIds: $selectedEntryIds,
                onMove: { weekMove($0, to: $1, start: $2) },
                onResize: { weekResize($0, seconds: $1) },
                onCreate: { weekCreate(day: $0, start: $1, minutes: $2) },
                onEdit: { editingEntry = $0 },
                onSelectDay: { select(day: $0) },
                menu: { e in
                    AnyView(entryActionsMenuItems(for: e, linkedInvoice: e.billedDocumentId.flatMap { documentsById[$0] }))
                }
            )
        }
        .padding(16)
    }
}

import SwiftUI
import ChiffresCore

// MARK: - Single Time Entry Editor Sheet

struct TimeEntryEditorSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    let entry: TimeEntry
    let onSaved: (TimeEntry) -> Void
    let onDeleted: (String) -> Void
    let onUnbilled: (String) -> Void
    let onDuplicated: (TimeEntry, Bool) -> Void
    let onOpenInvoice: (String) -> Void

    @State private var workDate: Date
    @State private var startText: String
    @State private var clientId: String
    @State private var projectId: String?
    @State private var durationText: String
    @State private var rateText: String
    @State private var descriptionText: String

    @State private var showDeleteConfirm = false
    @State private var showUnbillConfirm = false

    init(
        entry: TimeEntry,
        onSaved: @escaping (TimeEntry) -> Void,
        onDeleted: @escaping (String) -> Void,
        onUnbilled: @escaping (String) -> Void,
        onDuplicated: @escaping (TimeEntry, Bool) -> Void,
        onOpenInvoice: @escaping (String) -> Void
    ) {
        self.entry = entry
        self.onSaved = onSaved
        self.onDeleted = onDeleted
        self.onUnbilled = onUnbilled
        self.onDuplicated = onDuplicated
        self.onOpenInvoice = onOpenInvoice
        _workDate = State(initialValue: entry.workDate)
        _startText = State(initialValue: entry.startMinutes.map { String(format: "%02d:%02d", $0 / 60, $0 % 60) } ?? "")
        _clientId = State(initialValue: entry.clientId)
        _projectId = State(initialValue: entry.projectId)
        _durationText = State(initialValue: SwissFormat.durationInput(entry.durationSeconds))
        _rateText = State(initialValue: entry.hourlyRateDecimal.exactString)
        _descriptionText = State(initialValue: entry.description)
    }

    private var linkedInvoice: Document? {
        guard let docId = entry.billedDocumentId else { return nil }
        return appState.documents.first(where: { $0.id == docId })
    }

    private var isLockedBilled: Bool {
        linkedInvoice?.isLocked == true
    }

    private var isDraftBilled: Bool {
        entry.isBilled && !isLockedBilled
    }

    private var availableClients: [Client] {
        appState.clients.filter { !$0.archived || $0.id == clientId }
    }

    private var availableProjects: [Project] {
        appState.projects.filter { $0.clientId == clientId && (!$0.archived || $0.id == projectId) }
    }

    private var parsedDurationSeconds: Int? {
        SwissFormat.parseDurationSeconds(durationText)
    }

    private var parsedRate: Decimal? {
        let trimmed = rateText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized = trimmed.replacingOccurrences(of: "'", with: "").replacingOccurrences(of: ",", with: ".")
        guard let dec = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")), dec >= 0 else {
            return nil
        }
        return dec
    }

    private var suggestedDefaultRate: Decimal {
        if let pid = projectId,
           let proj = appState.projects.first(where: { $0.id == pid }),
           let r = proj.defaultHourlyRateDecimal {
            return r
        }
        if let client = appState.clients.first(where: { $0.id == clientId }),
           let r = client.defaultHourlyRateDecimal {
            return r
        }
        return appState.profile.defaultHourlyRateDecimal
    }

    private var estimatedAmount: Decimal? {
        guard let secs = parsedDurationSeconds, let rate = parsedRate else { return nil }
        return ((Decimal(secs) / Decimal(3600)) * rate).rounded(scale: 2)
    }

    private var trimmedDescription: String {
        descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSave: Bool {
        !isLockedBilled
            && !clientId.isEmpty
            && !trimmedDescription.isEmpty
            && parsedDurationSeconds != nil
            && parsedRate != nil
            && (startText.trimmingCharacters(in: .whitespaces).isEmpty || parsedStartMinutes != nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Header
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(isLockedBilled ? "Time Entry Details" : "Edit Time Entry")
                        .font(.title3.weight(.semibold))
                    Text("Created \(SwissFormat.date(entry.createdAt)) • Last updated \(SwissFormat.date(entry.updatedAt))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                statusBadge
            }

            // Linked Invoice Banner
            if let inv = linkedInvoice {
                if inv.isLocked {
                    HStack(spacing: 10) {
                        Image(systemName: "lock.fill")
                            .foregroundStyle(.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Billed on Locked Invoice \(inv.number)")
                                .font(.callout.weight(.semibold))
                            Text("Unlock the invoice first to modify or unbill this session, or duplicate it as a new unbilled entry.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Open Invoice") {
                            dismiss()
                            onOpenInvoice(inv.id)
                        }
                        .controlSize(.small)
                    }
                    .padding(10)
                    .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.orange.opacity(0.28), lineWidth: 1))
                } else {
                    HStack(spacing: 10) {
                        Image(systemName: "doc.text.fill")
                            .foregroundStyle(.blue)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Linked to Draft Invoice \(inv.number)")
                                .font(.callout.weight(.semibold))
                            Text("Saving changes updates the invoice line item and recalculates invoice totals automatically.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Open Draft") {
                            dismiss()
                            onOpenInvoice(inv.id)
                        }
                        .controlSize(.small)
                    }
                    .padding(10)
                    .background(Color.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.blue.opacity(0.24), lineWidth: 1))
                }
            }

            // Form fields
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 12) {
                GridRow {
                    Text("Work Date")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 92, alignment: .trailing)

                    HStack(spacing: 8) {
                        DatePicker("", selection: $workDate, displayedComponents: .date)
                            .labelsHidden()
                            .disabled(isLockedBilled)

                        if !isLockedBilled {
                            Button("Today") {
                                workDate = Date()
                            }
                            .controlSize(.small)
                            .disabled(Calendar.current.isDateInToday(workDate))

                            Button("-1 day") {
                                if let prev = Calendar.current.date(byAdding: .day, value: -1, to: workDate) {
                                    workDate = prev
                                }
                            }
                            .controlSize(.small)
                        }
                    }
                }

                GridRow {
                    Text("Start")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 92, alignment: .trailing)

                    HStack(spacing: 8) {
                        TextField("09:30", text: $startText)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 140)
                            .disabled(isLockedBilled)
                        Text(parsedStartMinutes == nil && !startText.trimmingCharacters(in: .whitespaces).isEmpty
                             ? "Use HH:MM" : "Optional, places it on the weekly planner")
                            .font(.caption)
                            .foregroundStyle(parsedStartMinutes == nil && !startText.trimmingCharacters(in: .whitespaces).isEmpty ? Color.red : Color.secondary)
                    }
                }

                GridRow {
                    Text("Client")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 92, alignment: .trailing)

                    VStack(alignment: .leading, spacing: 3) {
                        Picker("", selection: $clientId) {
                            ForEach(availableClients) { c in
                                Text(c.archived ? "\(c.displayName) (Archived)" : c.displayName).tag(c.id)
                            }
                        }
                        .labelsHidden()
                        .disabled(entry.isBilled)

                        if isDraftBilled {
                            Text("Unbill this entry first to move it to another client.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                GridRow {
                    Text("Project")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 92, alignment: .trailing)

                    Picker("", selection: $projectId) {
                        Text("No Project").tag(String?.none)
                        ForEach(availableProjects) { p in
                            Text(p.archived ? "\(p.name) (Archived)" : p.name).tag(Optional(p.id))
                        }
                    }
                    .labelsHidden()
                    .disabled(isLockedBilled)
                }

                GridRow {
                    Text("Duration")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 92, alignment: .trailing)

                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            TextField("1:30 / 1h30 / 45m / 1.5", text: $durationText)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 140)
                                .disabled(isLockedBilled)

                            if let secs = parsedDurationSeconds {
                                Text(SwissFormat.duration(secs))
                                    .font(.callout.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("Invalid duration")
                                    .font(.caption)
                                    .foregroundStyle(.red)
                            }
                        }

                        if !isLockedBilled {
                            HStack(spacing: 6) {
                                Button("-15m") { nudgeDuration(bySeconds: -900) }
                                    .controlSize(.small)
                                    .disabled((parsedDurationSeconds ?? 0) <= 900)
                                Button("+15m") { nudgeDuration(bySeconds: 900) }
                                    .controlSize(.small)
                                Button("+30m") { nudgeDuration(bySeconds: 1800) }
                                    .controlSize(.small)
                                Button("+1h") { nudgeDuration(bySeconds: 3600) }
                                    .controlSize(.small)
                            }
                        }
                    }
                }

                GridRow {
                    Text("Hourly Rate")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 92, alignment: .trailing)

                    HStack(spacing: 8) {
                        TextField("120", text: $rateText)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 90)
                            .disabled(isLockedBilled)

                        Text("CHF/h")
                            .font(.callout)
                            .foregroundStyle(.secondary)

                        if !isLockedBilled, parsedRate != suggestedDefaultRate {
                            Button("Use Default (\(SwissFormat.amount(suggestedDefaultRate)))") {
                                rateText = suggestedDefaultRate.exactString
                            }
                            .controlSize(.small)
                            .buttonStyle(.chiffresLink)
                        }
                    }
                }

                GridRow {
                    Text("Description")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 92, alignment: .trailing)

                    TextField("What did you work on?", text: $descriptionText)
                        .textFieldStyle(.roundedBorder)
                        .disabled(isLockedBilled)
                        .onSubmit {
                            if canSave { saveChanges() }
                        }
                }
            }

            // Live Calculation & Invoice Bullet Preview
            GroupBox("Summary & Invoice Line Preview") {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        if let secs = parsedDurationSeconds, let rate = parsedRate, let amt = estimatedAmount {
                            Text("\(SwissFormat.duration(secs)) × \(SwissFormat.amount(rate, currency: "CHF"))/h")
                                .font(.callout.monospacedDigit())
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(SwissFormat.amount(amt, currency: "CHF"))
                                .font(.callout.weight(.bold).monospacedDigit())
                        } else {
                            Text("Enter a valid duration and hourly rate to preview the total.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Divider()

                    Text("• \(SwissFormat.shortDate(workDate)) - \(trimmedDescription.isEmpty ? "…" : trimmedDescription)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                .padding(6)
            }

            Divider()

            // Footer Actions
            HStack(spacing: 10) {
                if !entry.isBilled {
                    Button(role: .destructive) {
                        showDeleteConfirm = true
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }

                    Button {
                        duplicateEntry(openInEditor: false)
                    } label: {
                        Label("Duplicate", systemImage: "doc.on.doc")
                    }
                } else if isDraftBilled {
                    Button(role: .destructive) {
                        showUnbillConfirm = true
                    } label: {
                        Label("Unbill", systemImage: "arrow.uturn.backward")
                    }

                    Button {
                        duplicateEntry(openInEditor: false)
                    } label: {
                        Label("Duplicate", systemImage: "doc.on.doc")
                    }
                } else {
                    Button {
                        duplicateEntry(openInEditor: true)
                    } label: {
                        Label("Duplicate as Unbilled", systemImage: "doc.on.doc")
                    }
                }

                Spacer()

                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                if !isLockedBilled {
                    Button("Save Changes") {
                        saveChanges()
                    }
                    .buttonStyle(.chiffresPrimary)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
                }
            }
        }
        .padding(20)
        .frame(width: 560)
        .onChange(of: clientId) { _, newClientId in
            if let pid = projectId,
               let proj = appState.projects.first(where: { $0.id == pid }),
               proj.clientId != newClientId {
                projectId = nil
            }
        }
        .alert("Delete Time Entry?", isPresented: $showDeleteConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                deleteEntry()
            }
        } message: {
            Text("Delete \"\(entry.description)\" (\(SwissFormat.date(entry.workDate)), \(SwissFormat.duration(entry.durationSeconds)))? This cannot be undone.")
        }
        .alert("Unbill Time Entry?", isPresented: $showUnbillConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Unbill & Remove from Draft", role: .destructive) {
                unbillEntry()
            }
        } message: {
            if let inv = linkedInvoice {
                Text("This will remove the time entry line from Draft Invoice \(inv.number), recalculate its total, and return the entry to Unbilled.")
            } else {
                Text("This will mark the time entry as Unbilled again.")
            }
        }
    }

    @ViewBuilder
    private var statusBadge: some View {
        if let inv = linkedInvoice {
            if inv.isLocked {
                Label("Invoice \(inv.number)", systemImage: "lock.fill")
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.green.opacity(0.14), in: Capsule())
                    .foregroundStyle(.green)
            } else {
                Label("Draft \(inv.number)", systemImage: "doc.text")
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.blue.opacity(0.14), in: Capsule())
                    .foregroundStyle(.blue)
            }
        } else {
            Label("Unbilled", systemImage: "clock")
                .font(.caption.weight(.medium))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.orange.opacity(0.14), in: Capsule())
                .foregroundStyle(.orange)
        }
    }

    private func nudgeDuration(bySeconds delta: Int) {
        let base = parsedDurationSeconds ?? 0
        let updated = max(300, base + delta)
        durationText = SwissFormat.durationInput(updated)
    }

    private var parsedStartMinutes: Int? {
        let t = startText.trimmingCharacters(in: .whitespaces).lowercased()
        if t.isEmpty { return nil }
        let parts = t.replacingOccurrences(of: "h", with: ":").split(separator: ":", omittingEmptySubsequences: false)
        guard let h = Int(parts[0]), (0..<24).contains(h) else { return nil }
        var m = 0
        if parts.count > 1, !parts[1].isEmpty {
            guard let mm = Int(parts[1]), (0..<60).contains(mm) else { return nil }
            m = mm
        }
        return h * 60 + m
    }

    private func saveChanges() {
        guard let store = appState.store,
              let secs = parsedDurationSeconds,
              let rate = parsedRate,
              !trimmedDescription.isEmpty else { return }

        var updated = entry
        updated.workDate = workDate
        updated.startMinutes = parsedStartMinutes
        updated.clientId = clientId
        updated.projectId = projectId
        updated.durationSeconds = secs
        updated.hourlyRate = rate.exactString
        updated.description = trimmedDescription

        do {
            let saved = try store.updateTimeEntry(updated, syncLinkedDraftInvoice: true)
            dismiss()
            onSaved(saved)
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func deleteEntry() {
        guard let store = appState.store else { return }
        do {
            try store.deleteTimeEntry(id: entry.id)
            dismiss()
            onDeleted(entry.id)
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func unbillEntry() {
        guard let store = appState.store else { return }
        do {
            _ = try store.unbillTimeEntries(ids: [entry.id], removeFromInvoice: true)
            dismiss()
            onUnbilled(entry.id)
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func duplicateEntry(openInEditor: Bool) {
        guard let store = appState.store else { return }
        do {
            let copy = try store.duplicateTimeEntry(id: entry.id)
            dismiss()
            onDuplicated(copy, openInEditor)
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }
}

// MARK: - Bulk Edit Unbilled Time Entries Sheet

struct BulkEditTimeEntriesSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    let entries: [TimeEntry]
    let onApplied: (Int) -> Void

    @State private var applyClient = false
    @State private var selectedClientId: String = ""

    @State private var applyProject = false
    @State private var selectedProjectId: String? = nil

    @State private var applyRate = false
    @State private var rateText: String = "120"

    @State private var applyDate = false
    @State private var workDate: Date = Date()

    private var uniqueClientIds: Set<String> {
        Set(entries.map(\.clientId))
    }

    private var effectiveClientIdForProject: String? {
        if applyClient { return selectedClientId.isEmpty ? nil : selectedClientId }
        return uniqueClientIds.count == 1 ? uniqueClientIds.first : nil
    }

    private var availableProjects: [Project] {
        guard let cid = effectiveClientIdForProject else { return [] }
        return appState.projects.filter { $0.clientId == cid && !$0.archived }
    }

    private var parsedRate: Decimal? {
        let trimmed = rateText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized = trimmed.replacingOccurrences(of: "'", with: "").replacingOccurrences(of: ",", with: ".")
        guard let dec = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")), dec >= 0 else {
            return nil
        }
        return dec
    }

    private var totalSeconds: Int {
        entries.reduce(0) { $0 + $1.durationSeconds }
    }

    private var currentTotalCHF: Decimal {
        entries.reduce(Decimal.zero) { $0 + $1.estimatedAmount }
    }

    private var projectedTotalCHF: Decimal {
        guard applyRate, let newRate = parsedRate else { return currentTotalCHF }
        return entries.reduce(Decimal.zero) { acc, e in
            acc + (e.hoursDecimal * newRate).rounded(scale: 2)
        }
    }

    private var canApply: Bool {
        let anySelected = applyClient || applyProject || applyRate || applyDate
        guard anySelected, !entries.isEmpty else { return false }
        if applyClient && selectedClientId.isEmpty { return false }
        if applyRate && parsedRate == nil { return false }
        return true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Bulk Edit \(entries.count) Time \(entries.count == 1 ? "Entry" : "Entries")")
                    .font(.title3.weight(.semibold))
                Text("Toggle only the fields you want to overwrite across all selected unbilled entries.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 12) {
                // Client
                HStack(spacing: 12) {
                    Toggle("Client", isOn: $applyClient)
                        .toggleStyle(.checkbox)
                        .frame(width: 110, alignment: .leading)

                    Picker("", selection: $selectedClientId) {
                        ForEach(appState.clients.filter { !$0.archived }) { c in
                            Text(c.displayName).tag(c.id)
                        }
                    }
                    .labelsHidden()
                    .disabled(!applyClient)
                }

                // Project
                HStack(alignment: .top, spacing: 12) {
                    Toggle("Project", isOn: $applyProject)
                        .toggleStyle(.checkbox)
                        .frame(width: 110, alignment: .leading)

                    VStack(alignment: .leading, spacing: 3) {
                        Picker("", selection: $selectedProjectId) {
                            Text("No Project (Clear)").tag(String?.none)
                            ForEach(availableProjects) { p in
                                Text(p.name).tag(Optional(p.id))
                            }
                        }
                        .labelsHidden()
                        .disabled(!applyProject)

                        if effectiveClientIdForProject == nil {
                            Text("Selected entries belong to multiple clients. Enable 'Client' above to assign a specific project, or keep 'No Project' to clear projects.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                // Hourly Rate
                HStack(spacing: 12) {
                    Toggle("Hourly Rate", isOn: $applyRate)
                        .toggleStyle(.checkbox)
                        .frame(width: 110, alignment: .leading)

                    HStack(spacing: 6) {
                        TextField("120", text: $rateText)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 96)
                            .disabled(!applyRate)
                        Text("CHF/h")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        if applyRate && parsedRate == nil {
                            Text("Invalid")
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    }
                }

                // Work Date
                HStack(spacing: 12) {
                    Toggle("Work Date", isOn: $applyDate)
                        .toggleStyle(.checkbox)
                        .frame(width: 110, alignment: .leading)

                    DatePicker("", selection: $workDate, displayedComponents: .date)
                        .labelsHidden()
                        .disabled(!applyDate)
                }
            }
            .padding(12)
            .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 8))

            // Impact preview
            GroupBox("Impact Summary") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(entries.count) unbilled entries • \(SwissFormat.duration(totalSeconds))")
                            .font(.callout.weight(.medium).monospacedDigit())
                        if applyClient && !applyProject {
                            Text("Projects that don't belong to the new client will be cleared automatically.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if applyRate, let _ = parsedRate, projectedTotalCHF != currentTotalCHF {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(SwissFormat.amount(currentTotalCHF, currency: "CHF"))
                                .font(.caption.monospacedDigit())
                                .strikethrough()
                                .foregroundStyle(.secondary)
                            Text(SwissFormat.amount(projectedTotalCHF, currency: "CHF"))
                                .font(.callout.weight(.bold).monospacedDigit())
                                .foregroundStyle(.blue)
                        }
                    } else {
                        Text(SwissFormat.amount(currentTotalCHF, currency: "CHF"))
                            .font(.callout.weight(.semibold).monospacedDigit())
                    }
                }
                .padding(4)
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Apply Changes") { applyChanges() }
                    .buttonStyle(.chiffresPrimary)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canApply)
            }
        }
        .padding(20)
        .frame(width: 500)
        .onAppear {
            selectedClientId = uniqueClientIds.first
                ?? appState.clients.first(where: { !$0.archived })?.id
                ?? ""
            rateText = (entries.first?.hourlyRateDecimal ?? appState.profile.defaultHourlyRateDecimal).exactString
            workDate = entries.first?.workDate ?? Date()
        }
        .onChange(of: selectedClientId) { _, newClientId in
            if let pid = selectedProjectId,
               let proj = appState.projects.first(where: { $0.id == pid }),
               proj.clientId != newClientId {
                selectedProjectId = nil
            }
        }
        .onChange(of: applyClient) { _, isOn in
            if !isOn && effectiveClientIdForProject == nil {
                selectedProjectId = nil
            }
        }
    }

    private func applyChanges() {
        guard let store = appState.store else { return }
        do {
            let count = try store.bulkUpdateTimeEntries(
                ids: entries.map(\.id),
                clientId: applyClient ? selectedClientId : nil,
                projectId: applyProject ? .some(selectedProjectId) : nil,
                hourlyRate: applyRate ? parsedRate : nil,
                workDate: applyDate ? workDate : nil
            )
            dismiss()
            onApplied(count)
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }
}

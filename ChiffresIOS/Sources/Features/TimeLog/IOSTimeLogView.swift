import SwiftUI
import ChiffresCore

struct IOSTimeLogView: View {
    @Environment(IOSAppState.self) private var appState

    @State private var filter: TimeFilter = .unbilled
    @State private var searchText: String = ""
    @State private var showAddSheet: Bool = false
    @State private var editingEntry: TimeEntry?

    enum TimeFilter: String, CaseIterable, Identifiable {
        case unbilled = "Unbilled"
        case all = "All"
        var id: String { rawValue }
    }

    private var filteredEntries: [TimeEntry] {
        let cal = Calendar.current
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return appState.timeEntries.filter { entry in
            if filter == .unbilled && entry.isBilled { return false }
            if filter == .all && cal.component(.year, from: entry.workDate) != appState.selectedYear && entry.isBilled {
                return false
            }
            if !q.isEmpty {
                let client = appState.clientName(for: entry.clientId).lowercased()
                let project = appState.projectName(for: entry.projectId).lowercased()
                return entry.description.lowercased().contains(q)
                    || client.contains(q)
                    || project.contains(q)
            }
            return true
        }
    }

    private var filteredTotalSeconds: Int {
        filteredEntries.reduce(0) { $0 + $1.durationSeconds }
    }

    private var filteredTotalCHF: Decimal {
        filteredEntries.reduce(Decimal.zero) { $0 + $1.estimatedAmount }.rounded(scale: 2)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Filter", selection: $filter) {
                        Text("Unbilled (\(appState.unbilledTimeEntries.count))").tag(TimeFilter.unbilled)
                        Text("\(String(appState.selectedYear))").tag(TimeFilter.all)
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                }

                if !filteredEntries.isEmpty {
                    Section {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(filter == .unbilled ? "Unbilled Total" : "Filtered Total")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(SwissFormat.duration(filteredTotalSeconds))
                                    .font(.title3.weight(.semibold).monospacedDigit())
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("Estimated")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(SwissFormat.amount(filteredTotalCHF, currency: "CHF"))
                                    .font(.headline.monospacedDigit())
                                    .foregroundStyle(ChiffresTheme.vermilion)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .listRowBackground(ChiffresTheme.surface)
                }

                if filteredEntries.isEmpty {
                    ContentUnavailableView(
                        filter == .unbilled ? "No Unbilled Time" : "No Time Entries",
                        systemImage: "clock",
                        description: Text("Tap + to log hours for a client or project.")
                    )
                    .listRowBackground(Color.clear)
                } else {
                    ForEach(filteredEntries) { entry in
                        IOSTimeEntryRow(entry: entry) {
                            if !entry.isBilled {
                                editingEntry = entry
                            }
                        }
                        .listRowBackground(ChiffresTheme.surface)
                        .swipeActions(edge: .trailing) {
                            if !entry.isBilled {
                                Button(role: .destructive) {
                                    appState.deleteTimeEntry(entry)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(ChiffresTheme.canvas)
            .searchable(text: $searchText, prompt: "Search client, project, description")
            .navigationTitle("Time Log")
            .refreshable { await appState.reloadAsync() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showAddSheet = true } label: {
                        Image(systemName: "plus.circle.fill")
                    }
                    .disabled(appState.clients.filter { !$0.archived }.isEmpty)
                }
            }
            .sheet(isPresented: $showAddSheet) {
                IOSTimeEntryFormSheet().environment(appState)
            }
            .sheet(item: $editingEntry) { entry in
                IOSTimeEntryFormSheet(existingEntry: entry).environment(appState)
            }
        }
    }
}

private struct IOSTimeEntryRow: View {
    @Environment(IOSAppState.self) private var appState
    let entry: TimeEntry
    let onTap: () -> Void

    private var subtitle: String {
        let client = appState.clientName(for: entry.clientId)
        let project = appState.projectName(for: entry.projectId)
        if project.isEmpty { return client }
        return "\(client) • \(project)"
    }

    var body: some View {
        Button(action: onTap) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.description.isEmpty ? subtitle : entry.description)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)

                    if !entry.description.isEmpty {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    HStack(spacing: 6) {
                        Text(SwissFormat.date(entry.workDate))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                        if let mins = entry.startMinutes {
                            Text(String(format: "%02d:%02d", mins / 60, mins % 60))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.tertiary)
                        }
                        if entry.isBilled {
                            Text("Billed")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(ChiffresTheme.positive.opacity(0.15), in: Capsule())
                                .foregroundStyle(ChiffresTheme.positive)
                        }
                    }
                }

                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 3) {
                    Text(SwissFormat.duration(entry.durationSeconds))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.primary)
                    Text(SwissFormat.amount(entry.estimatedAmount, currency: "CHF"))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 2)
        }
        .buttonStyle(.plain)
    }
}

import SwiftUI
import ChiffresCore

/// Quick form to create or edit an unbilled `TimeEntry` on iOS and sync it via `inbox/`.
struct IOSTimeEntryFormSheet: View {
    @Environment(IOSAppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    let existingEntry: TimeEntry?

    @State private var clientId: String
    @State private var projectId: String
    @State private var workDate: Date
    @State private var durationText: String
    @State private var hourlyRateText: String
    @State private var descriptionText: String
    @State private var hasStartTime: Bool
    @State private var startTimeDate: Date
    @State private var userEditedRate: Bool = false

    private let quickPresets: [(label: String, value: String)] = [
        ("0:30", "0:30"),
        ("1:00", "1:00"),
        ("1:30", "1:30"),
        ("2:00", "2:00"),
        ("4:00", "4:00")
    ]

    init(existingEntry: TimeEntry? = nil) {
        self.existingEntry = existingEntry
        _clientId = State(initialValue: existingEntry?.clientId ?? "")
        _projectId = State(initialValue: existingEntry?.projectId ?? "")
        _workDate = State(initialValue: existingEntry?.workDate ?? Date())
        _durationText = State(initialValue: existingEntry.map { SwissFormat.durationInput($0.durationSeconds) } ?? "1:00")
        _hourlyRateText = State(initialValue: existingEntry.map { $0.hourlyRateDecimal.exactString } ?? "")
        _descriptionText = State(initialValue: existingEntry?.description ?? "")

        if let mins = existingEntry?.startMinutes {
            _hasStartTime = State(initialValue: true)
            _startTimeDate = State(initialValue: Calendar.current.date(bySettingHour: mins / 60, minute: mins % 60, second: 0, of: Date()) ?? Date())
        } else {
            _hasStartTime = State(initialValue: false)
            _startTimeDate = State(initialValue: Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date()) ?? Date())
        }
    }

    private var activeClients: [Client] {
        appState.clients.filter { !$0.archived }
    }

    private var clientProjects: [Project] {
        appState.activeProjects(for: clientId.isEmpty ? nil : clientId)
    }

    private var parsedDurationSeconds: Int? {
        SwissFormat.parseDurationSeconds(durationText)
    }

    private var estimatedAmount: Decimal? {
        guard let secs = parsedDurationSeconds else { return nil }
        let rate = Decimal.parse(hourlyRateText)
        guard rate > 0 else { return nil }
        return ((Decimal(secs) / Decimal(3600)) * rate).rounded(scale: 2)
    }

    private var canSave: Bool {
        !clientId.isEmpty && parsedDurationSeconds != nil && Decimal.parse(hourlyRateText) >= 0
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Client & Project") {
                    Picker("Client", selection: $clientId) {
                        if clientId.isEmpty {
                            Text("Select Client…").tag("")
                        }
                        ForEach(activeClients) { client in
                            Text(client.displayName).tag(client.id)
                        }
                    }
                    .onChange(of: clientId) { _, newClientId in
                        let validProjects = appState.activeProjects(for: newClientId)
                        if !validProjects.contains(where: { $0.id == projectId }) {
                            projectId = ""
                        }
                        if !userEditedRate {
                            hourlyRateText = appState.defaultHourlyRate(
                                clientId: newClientId.isEmpty ? nil : newClientId,
                                projectId: projectId.isEmpty ? nil : projectId
                            ).exactString
                        }
                    }

                    if !clientProjects.isEmpty {
                        Picker("Project", selection: $projectId) {
                            Text("None").tag("")
                            ForEach(clientProjects) { proj in
                                Text(proj.name).tag(proj.id)
                            }
                        }
                        .onChange(of: projectId) { _, newProjId in
                            if !userEditedRate {
                                hourlyRateText = appState.defaultHourlyRate(
                                    clientId: clientId.isEmpty ? nil : clientId,
                                    projectId: newProjId.isEmpty ? nil : newProjId
                                ).exactString
                            }
                        }
                    }
                }

                Section {
                    DatePicker("Date", selection: $workDate, displayedComponents: .date)

                    HStack {
                        Text("Duration")
                        Spacer()
                        TextField("1:30 or 1.5", text: $durationText)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.numbersAndPunctuation)
                            .frame(maxWidth: 140)
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(quickPresets, id: \.value) { preset in
                                Button(preset.label) {
                                    durationText = preset.value
                                }
                                .buttonStyle(.bordered)
                                .tint(durationText == preset.value ? .accentColor : .secondary)
                                .controlSize(.small)
                            }
                        }
                        .padding(.vertical, 2)
                    }

                    HStack {
                        Text("Rate (CHF/h)")
                        Spacer()
                        TextField("120", text: $hourlyRateText)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.decimalPad)
                            .frame(maxWidth: 110)
                            .onChange(of: hourlyRateText) { oldVal, newVal in
                                if !oldVal.isEmpty && oldVal != newVal {
                                    userEditedRate = true
                                }
                            }
                    }

                    Toggle("Set Start Time", isOn: $hasStartTime)
                    if hasStartTime {
                        DatePicker("Start Time", selection: $startTimeDate, displayedComponents: .hourAndMinute)
                    }
                } header: {
                    Text("Time & Rate")
                } footer: {
                    if let secs = parsedDurationSeconds {
                        if let est = estimatedAmount {
                            Text("\(SwissFormat.duration(secs)) ≈ \(SwissFormat.amount(est, currency: "CHF"))")
                        } else {
                            Text(SwissFormat.duration(secs))
                        }
                    } else {
                        Text("Enter duration like 1:30, 1.5, 45m, or 2h.")
                            .foregroundStyle(.orange)
                    }
                }

                Section("Description") {
                    TextField("What did you work on?", text: $descriptionText, axis: .vertical)
                        .lineLimit(2...5)
                }

                if let entry = existingEntry, !entry.isBilled {
                    Section {
                        Button(role: .destructive) {
                            appState.deleteTimeEntry(entry)
                            dismiss()
                        } label: {
                            Label("Delete Time Entry", systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle(existingEntry == nil ? "Log Time" : "Edit Time Entry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .fontWeight(.semibold)
                        .disabled(!canSave)
                }
            }
            .onAppear { populateDefaultsIfNeeded() }
        }
    }

    private func populateDefaultsIfNeeded() {
        if clientId.isEmpty {
            // Prefer the most recently logged active client, else first active client
            let recentClientId = appState.timeEntries.first.map(\.clientId)
            if let recent = recentClientId, activeClients.contains(where: { $0.id == recent }) {
                clientId = recent
            } else if let first = activeClients.first {
                clientId = first.id
            }
        }
        if hourlyRateText.isEmpty {
            hourlyRateText = appState.defaultHourlyRate(
                clientId: clientId.isEmpty ? nil : clientId,
                projectId: projectId.isEmpty ? nil : projectId
            ).exactString
        }
    }

    private func save() {
        guard let secs = parsedDurationSeconds, !clientId.isEmpty else { return }
        let rate = Decimal.parse(hourlyRateText)
        let startMins: Int?
        if hasStartTime {
            let comps = Calendar.current.dateComponents([.hour, .minute], from: startTimeDate)
            startMins = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        } else {
            startMins = nil
        }

        let entry = TimeEntry(
            id: existingEntry?.id ?? UUID().uuidString,
            clientId: clientId,
            projectId: projectId.isEmpty ? nil : projectId,
            workDate: workDate,
            durationSeconds: secs,
            hourlyRate: rate > 0 ? rate : appState.defaultHourlyRate(clientId: clientId, projectId: projectId.isEmpty ? nil : projectId),
            description: descriptionText.trimmingCharacters(in: .whitespacesAndNewlines),
            billedDocumentId: nil,
            billedDocumentItemId: nil,
            createdAt: existingEntry?.createdAt ?? Date(),
            updatedAt: Date(),
            startMinutes: startMins
        )
        appState.saveTimeEntry(entry)
        dismiss()
    }
}

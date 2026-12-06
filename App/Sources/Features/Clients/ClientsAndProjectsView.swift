import SwiftUI
import ChiffresCore

struct ClientsAndProjectsView: View {
    @Environment(AppState.self) private var appState

    @State private var searchText = ""
    @State private var showArchived = false
    @State private var selectedClientId: String?
    @State private var draftClient: Client?
    @State private var newProjectName = ""

    private var filteredClients: [Client] {
        appState.clients.filter { c in
            if !showArchived && c.archived { return false }
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !q.isEmpty {
                let hay = "\(c.displayName) \(c.contactFullName) \(c.city) \(c.email) \(c.clientNumber)".lowercased()
                return hay.contains(q)
            }
            return true
        }
    }

    var body: some View {
        ResizableSplitView(
            initialLeadingWidth: 280,
            minLeadingWidth: 240,
            maxLeadingWidth: 360,
            minTrailingWidth: 460
        ) {
            // Left: Client List
            VStack(spacing: 0) {
                VStack(spacing: 8) {
                    HStack {
                        Text("Clients (\(filteredClients.count))")
                            .font(.headline)
                            .foregroundStyle(ChiffresTheme.inkPrimary)
                        Spacer()
                        Button { addNewClient() } label: { Label("New", systemImage: "plus") }
                            .buttonStyle(.chiffresPrimaryCompact)
                    }
                    TextField("Search clients...", text: $searchText)
                        .textFieldStyle(.roundedBorder)
                    Toggle("Show Archived", isOn: $showArchived)
                        .toggleStyle(.checkbox)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(14)

                Rectangle()
                    .fill(ChiffresTheme.hairline)
                    .frame(height: 1)

                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(filteredClients) { client in
                            let isSelected = selectedClientId == client.id
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(client.displayName)
                                        .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                                        .foregroundStyle(ChiffresTheme.inkPrimary)
                                        .lineLimit(2)
                                    if client.archived {
                                        Text("Archived")
                                            .font(.caption2)
                                            .foregroundStyle(ChiffresTheme.inkTertiary)
                                    }
                                }
                                if !client.city.isEmpty {
                                    Text("\(client.zip) \(client.city)")
                                        .font(.caption)
                                        .foregroundStyle(ChiffresTheme.inkSecondary)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                isSelected ? ChiffresTheme.listSelection : Color.clear,
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                            .contentShape(Rectangle())
                            .onTapGesture {
                                selectedClientId = client.id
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
            }
            .background(ChiffresTheme.surface)
        } trailing: {
            // Right: Client Details + Projects + Document History
            if let client = draftClient {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(client.displayName).font(.title2.weight(.semibold))
                                if !client.clientNumber.isEmpty {
                                    Text("Client #\(client.clientNumber)").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Button("New Estimate") { createDocForClient(.estimate, clientId: client.id) }
                                .buttonStyle(.chiffresSecondary)
                            Button("New Invoice") { createDocForClient(.invoice, clientId: client.id) }
                                .buttonStyle(.chiffresSecondary)
                            Button("Save Client") { saveDraftClient() }
                                .buttonStyle(.chiffresPrimary)
                        }

                        GroupBox("Contact & Billing Info") {
                            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                                GridRow {
                                    LabeledContent("Organization") { TextField("", text: binding(\.organization)).textFieldStyle(.roundedBorder) }
                                    LabeledContent("Client #") { TextField("", text: binding(\.clientNumber)).textFieldStyle(.roundedBorder) }
                                }
                                GridRow {
                                    LabeledContent("First Name") { TextField("", text: binding(\.firstName)).textFieldStyle(.roundedBorder) }
                                    LabeledContent("Last Name") { TextField("", text: binding(\.lastName)).textFieldStyle(.roundedBorder) }
                                }
                                GridRow {
                                    LabeledContent("Address") { TextField("", text: binding(\.address)).textFieldStyle(.roundedBorder) }
                                    LabeledContent("Email") { TextField("", text: binding(\.email)).textFieldStyle(.roundedBorder) }
                                }
                                GridRow {
                                    LabeledContent("ZIP / City") {
                                        HStack {
                                            TextField("1700", text: binding(\.zip)).textFieldStyle(.roundedBorder).frame(width: 72)
                                            TextField("Fribourg", text: binding(\.city)).textFieldStyle(.roundedBorder)
                                        }
                                    }
                                    LabeledContent("Country Code") { TextField("CH", text: binding(\.countryCode)).textFieldStyle(.roundedBorder).frame(width: 72) }
                                }
                                GridRow {
                                    LabeledContent("Currency") {
                                        Picker("", selection: binding(\.defaultCurrencyCode)) {
                                            ForEach(appState.currencies) { cur in Text(cur.code).tag(cur.code) }
                                        }.labelsHidden()
                                    }
                                    LabeledContent("Language") {
                                        Picker("", selection: binding(\.defaultLanguage)) {
                                            ForEach(DocumentLanguage.allCases) { l in Text(l.displayName).tag(l) }
                                        }.labelsHidden()
                                    }
                                }
                                GridRow {
                                    LabeledContent("Payment Days") { Stepper("\(client.defaultPaymentDays) days", value: binding(\.defaultPaymentDays), in: 0...180) }
                                    LabeledContent("Archived") { Toggle("Archive client", isOn: binding(\.archived)) }
                                }
                            }
                            .padding(6)
                        }

                        // Client's Projects
                        let clientProjects = appState.projects.filter { $0.clientId == client.id }
                        GroupBox("Projects (\(clientProjects.count))") {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    TextField("New project name...", text: $newProjectName)
                                        .textFieldStyle(.roundedBorder)
                                    Button("Add Project") { addProject(for: client.id) }
                                        .buttonStyle(.chiffresSecondary)
                                        .disabled(newProjectName.trimmingCharacters(in: .whitespaces).isEmpty)
                                }
                                ForEach(clientProjects) { proj in
                                    HStack {
                                        Image(systemName: "folder").foregroundStyle(.secondary)
                                        Text(proj.name).fontWeight(.medium)
                                        Spacer()
                                        let docCount = appState.documents.filter { $0.projectId == proj.id }.count
                                        Text("\(docCount) docs").font(.caption).foregroundStyle(.secondary)
                                        Button(role: .destructive) { deleteProject(proj) } label: { Image(systemName: "trash") }
                                            .buttonStyle(.borderless)
                                    }
                                    .padding(.vertical, 2)
                                }
                            }
                            .padding(6)
                        }

                        // Linked Documents History
                        let clientDocs = appState.documents.filter { $0.clientId == client.id }
                        let lifetimeCHF = clientDocs.filter { $0.kind == .invoice && $0.status == .paid }.reduce(Decimal.zero) { $0 + $1.totalInCHF }
                        GroupBox("Documents History (\(clientDocs.count) • Paid Total: \(SwissFormat.amount(lifetimeCHF, currency: "CHF")))") {
                            if clientDocs.isEmpty {
                                Text("No estimates or invoices for this client yet.").font(.caption).foregroundStyle(.secondary).padding(6)
                            } else {
                                VStack(spacing: 6) {
                                    ForEach(clientDocs.prefix(30)) { d in
                                        HStack {
                                            Button("\(d.kind.displayName) \(d.number.isEmpty ? "(Draft)" : d.number)") {
                                                appState.selectedSection = (d.kind == .estimate) ? .estimates : .invoices
                                                appState.selectedDocumentId = d.id
                                            }
                                            .buttonStyle(.chiffresLink)
                                            .font(.callout.weight(.semibold).monospacedDigit())
                                            Text(SwissFormat.date(d.issueDate)).font(.caption).foregroundStyle(.secondary)
                                            Text(d.title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                            Spacer()
                                            Text(SwissFormat.amount(d.totalDecimal, currency: d.currencyCode)).monospacedDigit()
                                            DocumentStatusBadge(document: d)
                                        }
                                    }
                                }
                                .padding(4)
                            }
                        }
                    }
                    .padding(20)
                }
                .background(ChiffresTheme.canvas)
            } else {
                ContentUnavailableView("Select a Client", systemImage: "person.2")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            if selectedClientId == nil { selectedClientId = filteredClients.first?.id }
            syncDraft()
        }
        .onChange(of: selectedClientId) { _, _ in syncDraft() }
    }

    private func binding<T>(_ keyPath: WritableKeyPath<Client, T>) -> Binding<T> {
        Binding(
            get: { draftClient![keyPath: keyPath] },
            set: { draftClient?[keyPath: keyPath] = $0 }
        )
    }

    private func syncDraft() {
        draftClient = appState.clients.first(where: { $0.id == selectedClientId })
    }

    private func addNewClient() {
        guard let store = appState.store else { return }
        let c = Client(organization: "New Client")
        do {
            try store.saveClient(c, markLocallyModified: false)
            appState.reloadAll()
            selectedClientId = c.id
            syncDraft()
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func saveDraftClient() {
        guard let c = draftClient, let store = appState.store else { return }
        do {
            try store.saveClient(c)
            appState.reloadAll()
            appState.showToast("Saved \(c.displayName)")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func addProject(for clientId: String) {
        guard let store = appState.store else { return }
        let name = newProjectName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        do {
            try store.saveProject(Project(clientId: clientId, name: name), markLocallyModified: false)
            newProjectName = ""
            appState.reloadAll()
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func deleteProject(_ proj: Project) {
        guard let store = appState.store else { return }
        do {
            try store.deleteProject(id: proj.id)
            appState.reloadAll()
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func createDocForClient(_ kind: DocumentKind, clientId: String) {
        guard let store = appState.store else { return }
        do {
            let doc = try store.createDraftDocument(kind: kind, clientId: clientId)
            appState.reloadAll()
            appState.selectedSection = (kind == .estimate) ? .estimates : .invoices
            appState.selectedDocumentId = doc.id
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }
}

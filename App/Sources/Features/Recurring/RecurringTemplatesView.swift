import SwiftUI
import ChiffresCore

struct RecurringTemplatesView: View {
    @Environment(AppState.self) private var appState

    @State private var selectedId: String?
    @State private var draft: RecurringTemplate?
    @State private var draftItems: [RecurringItemDraft] = []

    var body: some View {
        ResizableSplitView(
            initialLeadingWidth: 290,
            minLeadingWidth: 250,
            maxLeadingWidth: 370,
            minTrailingWidth: 460
        ) {
            // Left: Recurring Schedules List
            VStack(spacing: 0) {
                HStack {
                    Text("Recurring (\(appState.recurringTemplates.count))")
                        .font(.headline)
                        .foregroundStyle(ChiffresTheme.inkPrimary)
                    Spacer()
                    Button { createNew() } label: { Label("New", systemImage: "plus") }
                        .buttonStyle(.chiffresPrimaryCompact)
                }
                .padding(14)

                Rectangle()
                    .fill(ChiffresTheme.hairline)
                    .frame(height: 1)

                if appState.recurringTemplates.isEmpty {
                    ContentUnavailableView(
                        "No Recurring Templates",
                        systemImage: "arrow.triangle.2.circlepath",
                        description: Text("Set up annual hosting & maintenance billing templates here.")
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(appState.recurringTemplates, selection: $selectedId) { tmpl in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(tmpl.name).fontWeight(.medium)
                                Spacer()
                                Text(tmpl.interval.displayName)
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(ChiffresTheme.inkSecondary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(ChiffresTheme.surfaceSubtle, in: Capsule())
                            }
                            Text(appState.clientName(for: tmpl.clientId))
                                .font(.caption)
                                .foregroundStyle(ChiffresTheme.inkSecondary)
                            HStack {
                                Text("Next: \(SwissFormat.date(tmpl.nextDueDate))")
                                    .font(.caption2)
                                    .foregroundStyle(tmpl.nextDueDate <= Date() ? ChiffresTheme.warning : ChiffresTheme.inkSecondary)
                                Spacer()
                                Text(SwissFormat.amount(tmpl.estimatedTotal, currency: tmpl.currencyCode))
                                    .font(.caption.weight(.semibold).monospacedDigit())
                            }
                        }
                        .padding(.vertical, 4)
                        .opacity(tmpl.isActive ? 1.0 : 0.5)
                        .tag(tmpl.id)
                    }
                    .listStyle(.inset)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(ChiffresTheme.surface)
        } trailing: {
            // Right: Editor
            if let tmpl = draft {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(tmpl.name.isEmpty ? "Recurring Template" : tmpl.name)
                                    .font(.title2.weight(.semibold))
                                Text("Use {YYYY} in titles or line notes to insert the billing year automatically.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Generate Draft Now") { generateNow(tmpl.id) }
                                .buttonStyle(.bordered)
                            Button("Delete", role: .destructive) { deleteSelected() }
                            Button("Save") { saveSelected() }
                                .buttonStyle(.chiffresPrimary)
                        }

                        GroupBox("Schedule & Billing Settings") {
                            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                                GridRow {
                                    LabeledContent("Template Name") { TextField("Hébergement annuel", text: binding(\.name)).textFieldStyle(.roundedBorder) }
                                    LabeledContent("Invoice Lead Title") { TextField("Hébergement {YYYY}", text: binding(\.invoiceTitle)).textFieldStyle(.roundedBorder) }
                                }
                                GridRow {
                                    LabeledContent("Client") {
                                        Picker("", selection: binding(\.clientId)) {
                                            ForEach(appState.clients.filter { !$0.archived }) { c in Text(c.displayName).tag(c.id) }
                                        }.labelsHidden()
                                    }
                                    LabeledContent("Project") {
                                        Picker("", selection: binding(\.projectId)) {
                                            Text("— None —").tag(String?.none)
                                            ForEach(appState.projects.filter { $0.clientId == tmpl.clientId }) { p in Text(p.name).tag(Optional(p.id)) }
                                        }.labelsHidden()
                                    }
                                }
                                GridRow {
                                    LabeledContent("Interval") {
                                        Picker("", selection: binding(\.interval)) {
                                            ForEach(RecurringInterval.allCases) { i in Text(i.displayName).tag(i) }
                                        }.labelsHidden()
                                    }
                                    LabeledContent("Next Due Date") {
                                        DatePicker("", selection: binding(\.nextDueDate), displayedComponents: .date).labelsHidden()
                                    }
                                }
                                GridRow {
                                    LabeledContent("Layout") {
                                        Picker("", selection: binding(\.layoutId)) {
                                            ForEach(appState.layouts.filter { $0.documentKind == .invoice && !$0.archived }) { l in Text(l.name).tag(Optional(l.id)) }
                                        }.labelsHidden()
                                    }
                                    LabeledContent("Active") {
                                        Toggle("Include in renewal reminders", isOn: binding(\.isActive))
                                    }
                                }
                            }
                            .padding(6)
                        }

                        GroupBox {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text("Preset Line Items (\(draftItems.count))").font(.headline)
                                    Spacer()
                                    Button("+ Add Line") {
                                        draftItems.append(RecurringItemDraft(title: "Hébergement web {YYYY}", quantity: 1, unitPrice: 120))
                                    }
                                }
                                ForEach($draftItems) { $item in
                                    VStack(alignment: .leading, spacing: 6) {
                                        HStack {
                                            TextField("Item title", text: $item.title).textFieldStyle(.roundedBorder)
                                            TextField("Qty", text: $item.quantity).textFieldStyle(.roundedBorder).frame(width: 55)
                                            TextField("Unit", text: $item.unit).textFieldStyle(.roundedBorder).frame(width: 48)
                                            TextField("Price", text: $item.unitPrice).textFieldStyle(.roundedBorder).frame(width: 80)
                                            Button(role: .destructive) {
                                                draftItems.removeAll { $0.id == item.id }
                                            } label: { Image(systemName: "trash") }
                                            .buttonStyle(.borderless)
                                        }
                                        TextField("Description / notes (optional)", text: $item.notes)
                                            .textFieldStyle(.roundedBorder)
                                            .font(.caption)
                                    }
                                    .padding(8)
                                    .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 6))
                                }
                            }
                            .padding(6)
                        }
                    }
                    .padding(20)
                }
            } else {
                ContentUnavailableView("Select a Recurring Template", systemImage: "arrow.triangle.2.circlepath")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            if selectedId == nil { selectedId = appState.recurringTemplates.first?.id }
            syncDraft()
        }
        .onChange(of: selectedId) { _, _ in syncDraft() }
    }

    private func binding<T>(_ kp: WritableKeyPath<RecurringTemplate, T>) -> Binding<T> {
        Binding(get: { draft![keyPath: kp] }, set: { draft?[keyPath: kp] = $0 })
    }

    private func syncDraft() {
        draft = appState.recurringTemplates.first(where: { $0.id == selectedId })
        draftItems = draft?.items ?? []
    }

    private func createNew() {
        guard let store = appState.store, let firstClient = appState.clients.first(where: { !$0.archived }) else {
            appState.errorAlertMessage = "Create or import at least one client first."
            return
        }
        let tmpl = RecurringTemplate(
            name: "Annual Hosting",
            invoiceTitle: "Hébergement & Maintenance {YYYY}",
            clientId: firstClient.id,
            layoutId: DefaultLayouts.factureSansConditionId,
            interval: .yearly,
            nextDueDate: Date(),
            items: [RecurringItemDraft(title: "Hébergement annuel {YYYY}", quantity: 1, unitPrice: 120)]
        )
        do {
            try store.saveRecurringTemplate(tmpl)
            appState.reloadAll()
            selectedId = tmpl.id
            syncDraft()
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func saveSelected() {
        guard var tmpl = draft, let store = appState.store else { return }
        tmpl.items = draftItems
        do {
            try store.saveRecurringTemplate(tmpl)
            appState.reloadAll()
            appState.showToast("Saved recurring template")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func deleteSelected() {
        guard let id = draft?.id, let store = appState.store else { return }
        do {
            try store.deleteRecurringTemplate(id: id)
            appState.reloadAll()
            selectedId = appState.recurringTemplates.first?.id
            syncDraft()
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func generateNow(_ id: String) {
        saveSelected()
        guard let store = appState.store else { return }
        do {
            let doc = try store.generateInvoice(fromRecurringId: id)
            appState.reloadAll()
            appState.selectedSection = .invoices
            appState.selectedDocumentId = doc.id
            appState.showToast("Generated Draft Invoice \(doc.number)")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }
}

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
            minTrailingWidth: 500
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
                        description: Text("Set up annual hosting & maintenance billing templates here, or convert any invoice/estimate via More → Make Recurring.")
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(appState.recurringTemplates, selection: $selectedId) { tmpl in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(tmpl.name).fontWeight(.medium)
                                    .lineLimit(1)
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
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(tmpl.isActive && tmpl.nextDueDate <= Date() ? ChiffresTheme.warning : ChiffresTheme.inkSecondary)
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
            if let tmpl = draft {
                detailPane(for: tmpl)
            } else {
                ContentUnavailableView("Select a Recurring Template", systemImage: "arrow.triangle.2.circlepath")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(ChiffresTheme.canvas)
            }
        }
        .onAppear {
            if let deepLinked = appState.selectedRecurringTemplateId,
               appState.recurringTemplates.contains(where: { $0.id == deepLinked }) {
                selectedId = deepLinked
            } else if selectedId == nil {
                selectedId = appState.recurringTemplates.first?.id
            }
            syncDraft()
        }
        .onChange(of: appState.selectedRecurringTemplateId) { _, newValue in
            guard let newValue, newValue != selectedId,
                  appState.recurringTemplates.contains(where: { $0.id == newValue }) else { return }
            selectedId = newValue
        }
        .onChange(of: selectedId) { _, newValue in
            if appState.selectedRecurringTemplateId != newValue {
                appState.selectedRecurringTemplateId = newValue
            }
            syncDraft()
        }
    }

    // MARK: - Detail Pane

    private func detailPane(for tmpl: RecurringTemplate) -> some View {
        let linkedDocs = appState.documents
            .filter { $0.recurringTemplateId == tmpl.id }
            .sorted { $0.issueDate > $1.issueDate }
        let unlinkedClientDocs = appState.documents
            .filter { $0.clientId == tmpl.clientId && $0.recurringTemplateId == nil }
            .sorted { $0.issueDate > $1.issueDate }

        let linkedInvoices = linkedDocs.filter { $0.kind == .invoice }
        let paidInvoices = linkedInvoices.filter { $0.status == .paid }
        let paidCHF = paidInvoices.reduce(Decimal.zero) { $0 + $1.totalInCHF }

        let openInvoices = linkedInvoices.filter { $0.status == .sent || $0.status == .partiallyPaid }
        let openCHF = openInvoices.reduce(Decimal.zero) { $0 + $1.totalInCHF }
        let overdueCount = openInvoices.filter { $0.isOverdue() }.count

        let isDueNow = tmpl.isActive && tmpl.nextDueDate <= Date()

        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Header
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text(tmpl.name.isEmpty ? "Recurring Template" : tmpl.name)
                                .font(.title2.weight(.semibold))
                                .foregroundStyle(ChiffresTheme.inkPrimary)
                            if !tmpl.isActive {
                                Text("Paused")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(ChiffresTheme.inkTertiary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(ChiffresTheme.surfaceSubtle, in: Capsule())
                                    .overlay(Capsule().strokeBorder(ChiffresTheme.hairline, lineWidth: 0.75))
                            }
                        }
                        Text("\(appState.clientName(for: tmpl.clientId))  ·  Use {YYYY} in titles or notes to insert the billing year.")
                            .font(.caption)
                            .foregroundStyle(ChiffresTheme.inkSecondary)
                    }
                    Spacer()
                    HStack(spacing: 8) {
                        Button("Generate Draft Now") { generateNow(tmpl.id) }
                            .buttonStyle(.chiffresSecondary)
                        Button(role: .destructive) { deleteSelected() } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.chiffresGhost)
                        .help("Delete recurring template")
                        Button("Save") { saveSelected() }
                            .buttonStyle(.chiffresPrimary)
                            .keyboardShortcut("s", modifiers: .command)
                    }
                }

                // KPI Strip
                HStack(spacing: 12) {
                    KPICardView(
                        title: "Paid Total",
                        value: SwissFormat.amount(paidCHF, currency: "CHF"),
                        subtitle: paidInvoices.isEmpty
                            ? "No paid invoices yet"
                            : "\(paidInvoices.count) paid invoice\(paidInvoices.count == 1 ? "" : "s")",
                        icon: "checkmark.circle"
                    )

                    KPICardView(
                        title: overdueCount > 0 ? "Open · Overdue" : "Open Invoices",
                        value: SwissFormat.amount(openCHF, currency: "CHF"),
                        subtitle: overdueCount > 0
                            ? "\(overdueCount) overdue · \(openInvoices.count) open"
                            : (openInvoices.isEmpty ? "All settled" : "\(openInvoices.count) awaiting payment"),
                        icon: overdueCount > 0 ? "exclamationmark.triangle" : "clock",
                        tint: overdueCount > 0 ? ChiffresTheme.critical : ChiffresTheme.inkSecondary,
                        emphasizeAccent: overdueCount > 0
                    )

                    KPICardView(
                        title: "Next Due",
                        value: SwissFormat.date(tmpl.nextDueDate),
                        subtitle: tmpl.isActive
                            ? "\(tmpl.interval.displayName) · \(SwissFormat.amount(tmpl.estimatedTotal, currency: tmpl.currencyCode))"
                            : "Paused · \(tmpl.interval.displayName)",
                        icon: "calendar",
                        tint: isDueNow ? ChiffresTheme.warning : ChiffresTheme.inkSecondary,
                        emphasizeAccent: isDueNow
                    )
                }

                // Linked Documents Section
                linkedDocumentsSection(
                    template: tmpl,
                    linkedDocs: linkedDocs,
                    unlinkedClientDocs: unlinkedClientDocs
                )

                // Schedule & Billing Settings
                EditorSection("Schedule & Billing Settings") {
                    HStack(alignment: .top, spacing: 12) {
                        EditorField("Template Name") {
                            TextField("Hébergement annuel", text: binding(\.name))
                                .textFieldStyle(.roundedBorder)
                        }
                        EditorField("Invoice Lead Title") {
                            TextField("Hébergement {YYYY}", text: binding(\.invoiceTitle))
                                .textFieldStyle(.roundedBorder)
                        }
                    }

                    HStack(alignment: .top, spacing: 12) {
                        EditorField("Client") {
                            Picker("", selection: binding(\.clientId)) {
                                ForEach(appState.clients.filter { !$0.archived || $0.id == tmpl.clientId }) { c in
                                    Text(c.displayName).tag(c.id)
                                }
                            }
                            .labelsHidden()
                        }
                        EditorField("Project") {
                            Picker("", selection: binding(\.projectId)) {
                                Text("— None —").tag(String?.none)
                                ForEach(appState.projects.filter { $0.clientId == tmpl.clientId }) { p in
                                    Text(p.name).tag(Optional(p.id))
                                }
                            }
                            .labelsHidden()
                        }
                    }

                    HStack(alignment: .top, spacing: 12) {
                        EditorField("Interval") {
                            Picker("", selection: binding(\.interval)) {
                                ForEach(RecurringInterval.allCases) { i in Text(i.displayName).tag(i) }
                            }
                            .labelsHidden()
                        }
                        EditorField("Next Due Date") {
                            DatePicker("", selection: binding(\.nextDueDate), displayedComponents: .date)
                                .labelsHidden()
                                .fixedSize()
                        }
                        EditorField("Layout") {
                            Picker("", selection: binding(\.layoutId)) {
                                Text("Default").tag(String?.none)
                                ForEach(appState.layouts.filter { $0.documentKind == .invoice && (!$0.archived || $0.id == tmpl.layoutId) }) { l in
                                    Text(l.name).tag(Optional(l.id))
                                }
                            }
                            .labelsHidden()
                        }
                    }

                    Toggle("Active (include in renewal reminders)", isOn: binding(\.isActive))
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }

                // Preset Line Items
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Preset Line Items (\(draftItems.count))")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ChiffresTheme.inkSecondary)
                        Spacer()
                        Button {
                            draftItems.append(RecurringItemDraft(title: "Hébergement web {YYYY}", quantity: 1, unitPrice: 120))
                        } label: {
                            Label("Add Line", systemImage: "plus")
                        }
                        .buttonStyle(.chiffresSecondaryCompact)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        if draftItems.isEmpty {
                            Text("No preset lines yet. Click Add Line to define what goes on each generated invoice.")
                                .font(.caption)
                                .foregroundStyle(ChiffresTheme.inkTertiary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 6)
                        } else {
                            ForEach($draftItems) { $item in
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 8) {
                                        TextField("Item title", text: $item.title)
                                            .textFieldStyle(.roundedBorder)
                                        TextField("Qty", text: $item.quantity)
                                            .textFieldStyle(.roundedBorder)
                                            .multilineTextAlignment(.trailing)
                                            .frame(width: 58)
                                        TextField("Unit", text: $item.unit)
                                            .textFieldStyle(.roundedBorder)
                                            .frame(width: 50)
                                        TextField("Price", text: $item.unitPrice)
                                            .textFieldStyle(.roundedBorder)
                                            .multilineTextAlignment(.trailing)
                                            .frame(width: 84)
                                        Button(role: .destructive) {
                                            draftItems.removeAll { $0.id == item.id }
                                        } label: {
                                            Image(systemName: "trash")
                                                .foregroundStyle(ChiffresTheme.inkTertiary)
                                        }
                                        .buttonStyle(.chiffresGhost)
                                    }
                                    TextField("Description / notes (optional)", text: $item.notes)
                                        .textFieldStyle(.roundedBorder)
                                        .font(.caption)
                                }
                                .padding(10)
                                .background(ChiffresTheme.surfaceSubtle.opacity(0.45), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(ChiffresTheme.hairline, lineWidth: 0.75)
                                )
                            }
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .chiffresCard(cornerRadius: 12)
                }
            }
            .padding(20)
        }
        .background(ChiffresTheme.canvas)
    }

    // MARK: - Linked Documents Section

    private func linkedDocumentsSection(
        template: RecurringTemplate,
        linkedDocs: [Document],
        unlinkedClientDocs: [Document]
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Linked Documents (\(linkedDocs.count))")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ChiffresTheme.inkSecondary)
                Spacer()
                Menu {
                    if unlinkedClientDocs.isEmpty {
                        Text("No unlinked documents for this client")
                    } else {
                        ForEach(unlinkedClientDocs.prefix(40)) { doc in
                            Button {
                                linkDocument(doc.id, to: template.id)
                            } label: {
                                Text("\(doc.kind.displayName) \(doc.number.isEmpty ? "(Draft)" : doc.number) · \(SwissFormat.date(doc.issueDate)) · \(SwissFormat.amount(doc.totalDecimal, currency: doc.currencyCode))")
                            }
                        }
                    }
                } label: {
                    Label("Link Existing…", systemImage: "link.badge.plus")
                        .font(.caption.weight(.medium))
                }
                .menuStyle(.borderlessButton)
                .padding(.horizontal, 10)
                .padding(.vertical, 4.5)
                .background(ChiffresTheme.surface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(ChiffresTheme.hairline, lineWidth: 1))
                .fixedSize()
                .disabled(unlinkedClientDocs.isEmpty)
            }

            VStack(spacing: 0) {
                if linkedDocs.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "doc.plaintext")
                            .font(.title3)
                            .foregroundStyle(ChiffresTheme.inkTertiary)
                        Text("No invoices linked to this recurring schedule yet.")
                            .font(.callout)
                            .foregroundStyle(ChiffresTheme.inkSecondary)
                        Text("Click Generate Draft Now above, or use Link Existing… to attach past invoices.")
                            .font(.caption)
                            .foregroundStyle(ChiffresTheme.inkTertiary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                } else {
                    ForEach(Array(linkedDocs.enumerated()), id: \.element.id) { index, doc in
                        if index > 0 {
                            Rectangle()
                                .fill(ChiffresTheme.hairline)
                                .frame(height: 0.5)
                                .padding(.horizontal, 14)
                        }
                        HStack(spacing: 12) {
                            Image(systemName: doc.kind == .invoice ? "doc.plaintext" : "doc.text")
                                .font(.system(size: 13))
                                .foregroundStyle(ChiffresTheme.inkTertiary)
                                .frame(width: 18)

                            Button("\(doc.kind.displayName) \(doc.number.isEmpty ? "(Draft)" : doc.number)") {
                                appState.selectedSection = (doc.kind == .estimate) ? .estimates : .invoices
                                appState.selectedDocumentId = doc.id
                            }
                            .buttonStyle(.chiffresLink)
                            .font(.callout.weight(.semibold).monospacedDigit())
                            .frame(minWidth: 130, alignment: .leading)

                            Text(SwissFormat.date(doc.issueDate))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(ChiffresTheme.inkTertiary)
                                .frame(width: 78, alignment: .leading)

                            Text(doc.title.isEmpty ? "—" : doc.title)
                                .font(.callout)
                                .foregroundStyle(ChiffresTheme.inkSecondary)
                                .lineLimit(1)

                            Spacer(minLength: 8)

                            Text(SwissFormat.amount(doc.totalDecimal, currency: doc.currencyCode))
                                .font(.callout.weight(.medium).monospacedDigit())
                                .foregroundStyle(ChiffresTheme.inkPrimary)

                            DocumentStatusBadge(document: doc)
                                .frame(minWidth: 96, alignment: .trailing)

                            Button {
                                linkDocument(doc.id, to: nil)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(ChiffresTheme.inkTertiary)
                            }
                            .buttonStyle(.chiffresGhost)
                            .help("Unlink from this recurring template")
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                    }
                }
            }
            .chiffresCard(cornerRadius: 12)
        }
    }

    // MARK: - Bindings & Actions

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
            layoutId: appState.layouts.first(where: { $0.id == DefaultLayouts.factureSansConditionId })?.id
                ?? appState.layouts.first(where: { !$0.archived && $0.documentKind == .invoice })?.id,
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

    private func linkDocument(_ documentId: String, to templateId: String?) {
        guard let store = appState.store else { return }
        do {
            try store.setDocumentRecurringLink(documentId: documentId, recurringTemplateId: templateId)
            appState.reloadAll()
            appState.showToast(templateId == nil ? "Unlinked document" : "Linked document to recurring template")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }
}

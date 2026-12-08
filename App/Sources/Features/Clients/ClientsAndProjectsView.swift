import SwiftUI
import ChiffresCore

struct ClientsAndProjectsView: View {
    @Environment(AppState.self) private var appState

    @State private var searchText = ""
    @State private var showArchived = false
    @State private var selectedClientId: String?
    @State private var draftClient: Client?
    @State private var savedClientSnapshot: Client?
    @State private var activeTab: ClientDetailTab = .activity
    @State private var activityFilter: ActivityFilter = .all
    @State private var newProjectName = ""

    enum ClientDetailTab: String, CaseIterable, Identifiable {
        case activity = "Activity"
        case details = "Details & Billing"
        case projects = "Projects"

        var id: String { rawValue }
    }

    enum ActivityFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case invoices = "Invoices"
        case estimates = "Estimates"
        case vouchers = "Vouchers"

        var id: String { rawValue }
    }

    private enum ClientActivityItem: Identifiable {
        case document(Document)
        case voucher(Voucher, VoucherClientMatchRole)

        var id: String {
            switch self {
            case .document(let d): return "doc-\(d.id)"
            case .voucher(let v, _): return "vch-\(v.id)"
            }
        }

        var date: Date {
            switch self {
            case .document(let d): return d.issueDate
            case .voucher(let v, _): return v.purchaseDate
            }
        }
    }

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

    private var hasUnsavedChanges: Bool {
        guard let draft = draftClient, let saved = savedClientSnapshot else { return false }
        return draft != saved
    }

    var body: some View {
        ResizableSplitView(
            initialLeadingWidth: 280,
            minLeadingWidth: 240,
            maxLeadingWidth: 360,
            minTrailingWidth: 520
        ) {
            clientListColumn
        } trailing: {
            if let client = draftClient {
                clientDetailPane(for: client)
            } else {
                ContentUnavailableView("Select a Client", systemImage: "person.2")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(ChiffresTheme.canvas)
            }
        }
        .onAppear {
            if selectedClientId == nil { selectedClientId = filteredClients.first?.id }
            syncDraft()
        }
        .onChange(of: selectedClientId) { _, _ in
            syncDraft()
        }
        .onChange(of: appState.clients) { _, _ in
            if let sid = selectedClientId,
               let latest = appState.clients.first(where: { $0.id == sid }),
               !hasUnsavedChanges {
                draftClient = latest
                savedClientSnapshot = latest
            }
        }
    }

    // MARK: - Left Column: Minimal Client List

    private var clientListColumn: some View {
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
                                Text("\(client.zip) \(client.city)".trimmingCharacters(in: .whitespaces))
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
    }

    // MARK: - Right Column: Header + KPIs + Segmented Tabs

    private func clientDetailPane(for client: Client) -> some View {
        let clientDocs = appState.documents
            .filter { $0.clientId == client.id }
            .sorted { $0.issueDate > $1.issueDate }
        let matchedVouchers: [(Voucher, VoucherClientMatchRole)] = appState.vouchers
            .filter { !$0.archived }
            .compactMap { v in
                guard let role = v.clientMatchRole(for: client) else { return nil }
                return (v, role)
            }
            .sorted { $0.0.purchaseDate > $1.0.purchaseDate }
        let clientProjects = appState.projects.filter { $0.clientId == client.id }

        let invoices = clientDocs.filter { $0.kind == .invoice }
        let paidInvoices = invoices.filter { $0.status == .paid }
        let paidInvoicesCHF = paidInvoices.reduce(Decimal.zero) { $0 + $1.totalInCHF }

        let openInvoices = invoices.filter { $0.status == .sent || $0.status == .partiallyPaid }
        let openInvoicesCHF = openInvoices.reduce(Decimal.zero) { $0 + $1.totalInCHF }
        let overdueCount = openInvoices.filter { $0.isOverdue() }.count

        let validVouchers = matchedVouchers.map(\.0).filter { $0.status != .rejected }
        let vouchersCHF = validVouchers.reduce(Decimal.zero) { $0 + $1.amountPaidDecimal }
        let activeVouchersCount = matchedVouchers.map(\.0).filter {
            let eff = $0.effectiveStatus
            return eff == .issued || eff == .pending
        }.count
        let usedVouchersCount = matchedVouchers.map(\.0).filter { $0.effectiveStatus == .redeemed }.count

        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // Header
                clientHeader(for: client)

                // KPI Strip
                HStack(spacing: 12) {
                    KPICardView(
                        title: "Paid Invoices",
                        value: SwissFormat.amount(paidInvoicesCHF, currency: "CHF"),
                        subtitle: paidInvoices.isEmpty
                            ? "No paid invoices"
                            : "\(paidInvoices.count) paid invoice\(paidInvoices.count == 1 ? "" : "s")",
                        icon: "checkmark.circle"
                    )

                    KPICardView(
                        title: overdueCount > 0 ? "Open · Overdue" : "Open Invoices",
                        value: SwissFormat.amount(openInvoicesCHF, currency: "CHF"),
                        subtitle: openSubtitle(openCount: openInvoices.count, overdueCount: overdueCount),
                        icon: overdueCount > 0 ? "exclamationmark.triangle" : "clock",
                        tint: overdueCount > 0 ? ChiffresTheme.critical : ChiffresTheme.inkSecondary,
                        emphasizeAccent: overdueCount > 0
                    )

                    KPICardView(
                        title: "Vouchers",
                        value: SwissFormat.amount(vouchersCHF, currency: "CHF"),
                        subtitle: matchedVouchers.isEmpty
                            ? "No vouchers yet"
                            : "\(activeVouchersCount) active · \(usedVouchersCount) used",
                        icon: "giftcard"
                    )
                }

                // Segmented Tab Bar
                tabBar(
                    activityCount: clientDocs.count + matchedVouchers.count,
                    projectsCount: clientProjects.count
                )

                // Tab Content
                switch activeTab {
                case .activity:
                    activityTabContent(
                        client: client,
                        documents: clientDocs,
                        vouchers: matchedVouchers
                    )
                case .details:
                    detailsTabContent(client: client)
                case .projects:
                    projectsTabContent(clientId: client.id, projects: clientProjects)
                }
            }
            .padding(20)
        }
        .background(ChiffresTheme.canvas)
    }

    private func openSubtitle(openCount: Int, overdueCount: Int) -> String {
        if overdueCount > 0 {
            return "\(overdueCount) overdue · \(openCount) open"
        }
        if openCount > 0 {
            return "\(openCount) awaiting payment"
        }
        return "All settled"
    }

    // MARK: - Header

    private func clientHeader(for client: Client) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(client.displayName)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(ChiffresTheme.inkPrimary)
                    if client.archived {
                        Text("Archived")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(ChiffresTheme.inkTertiary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(ChiffresTheme.surfaceSubtle, in: Capsule())
                            .overlay(Capsule().strokeBorder(ChiffresTheme.hairline, lineWidth: 0.75))
                    }
                }

                let metaParts = headerMetadataParts(for: client)
                if !metaParts.isEmpty {
                    Text(metaParts.joined(separator: "  ·  "))
                        .font(.caption)
                        .foregroundStyle(ChiffresTheme.inkSecondary)
                        .lineLimit(1)
                }
            }

            Spacer()

            HStack(spacing: 8) {
                if hasUnsavedChanges {
                    Button("Discard") { syncDraft() }
                        .buttonStyle(.chiffresGhost)
                    Button("Save Changes") { saveDraftClient() }
                        .buttonStyle(.chiffresPrimary)
                        .keyboardShortcut("s", modifiers: .command)
                }

                Button("New Estimate") { createDocForClient(.estimate, clientId: client.id) }
                    .buttonStyle(.chiffresSecondary)
                Button("New Invoice") { createDocForClient(.invoice, clientId: client.id) }
                    .buttonStyle(.chiffresSecondary)
                Button("New Voucher") { createVoucherForClient(client) }
                    .buttonStyle(.chiffresSecondary)
            }
        }
    }

    private func headerMetadataParts(for client: Client) -> [String] {
        var parts: [String] = []
        if !client.clientNumber.trimmingCharacters(in: .whitespaces).isEmpty {
            parts.append("Client #\(client.clientNumber)")
        }
        if !client.email.trimmingCharacters(in: .whitespaces).isEmpty {
            parts.append(client.email)
        }
        let cityLine = [client.zip, client.city].filter { !$0.isEmpty }.joined(separator: " ")
        if !cityLine.isEmpty {
            parts.append(cityLine)
        }
        return parts
    }

    // MARK: - Segmented Tab Bar

    private func tabBar(activityCount: Int, projectsCount: Int) -> some View {
        HStack(spacing: 4) {
            ForEach(ClientDetailTab.allCases) { tab in
                let isSelected = activeTab == tab
                Button {
                    activeTab = tab
                } label: {
                    HStack(spacing: 6) {
                        Text(tab.rawValue)
                            .font(.callout.weight(isSelected ? .semibold : .medium))
                        if tab == .activity {
                            tabCountBadge(activityCount, isSelected: isSelected)
                        } else if tab == .projects {
                            tabCountBadge(projectsCount, isSelected: isSelected)
                        } else if tab == .details && hasUnsavedChanges {
                            Circle()
                                .fill(ChiffresTheme.vermilion)
                                .frame(width: 6, height: 6)
                        }
                    }
                    .foregroundStyle(isSelected ? ChiffresTheme.inkPrimary : ChiffresTheme.inkSecondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        isSelected ? ChiffresTheme.surface : Color.clear,
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(isSelected ? ChiffresTheme.hairline : Color.clear, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(4)
        .background(ChiffresTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(ChiffresTheme.hairline, lineWidth: 0.75)
        )
    }

    private func tabCountBadge(_ count: Int, isSelected: Bool) -> some View {
        Text("\(count)")
            .font(.caption2.weight(.semibold).monospacedDigit())
            .foregroundStyle(isSelected ? ChiffresTheme.inkSecondary : ChiffresTheme.inkTertiary)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(
                isSelected ? ChiffresTheme.surfaceSubtle : ChiffresTheme.surface.opacity(0.6),
                in: Capsule()
            )
    }

    // MARK: - Tab 1: Activity (Documents & Vouchers)

    private func activityTabContent(
        client: Client,
        documents: [Document],
        vouchers: [(Voucher, VoucherClientMatchRole)]
    ) -> some View {
        let invoiceDocs = documents.filter { $0.kind == .invoice }
        let estimateDocs = documents.filter { $0.kind == .estimate }

        let items: [ClientActivityItem] = {
            var list: [ClientActivityItem] = []
            switch activityFilter {
            case .all:
                list.append(contentsOf: documents.map { .document($0) })
                list.append(contentsOf: vouchers.map { .voucher($0.0, $0.1) })
            case .invoices:
                list.append(contentsOf: invoiceDocs.map { .document($0) })
            case .estimates:
                list.append(contentsOf: estimateDocs.map { .document($0) })
            case .vouchers:
                list.append(contentsOf: vouchers.map { .voucher($0.0, $0.1) })
            }
            return list.sorted { $0.date > $1.date }
        }()

        return VStack(alignment: .leading, spacing: 12) {
            // Filter pills
            HStack(spacing: 6) {
                activityFilterPill(.all, count: documents.count + vouchers.count)
                activityFilterPill(.invoices, count: invoiceDocs.count)
                activityFilterPill(.estimates, count: estimateDocs.count)
                activityFilterPill(.vouchers, count: vouchers.count)
                Spacer()
            }

            // Timetable list
            VStack(spacing: 0) {
                if items.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: activityFilter == .vouchers ? "giftcard" : "doc.text")
                            .font(.title2)
                            .foregroundStyle(ChiffresTheme.inkTertiary)
                        Text(emptyActivityTitle)
                            .font(.callout.weight(.medium))
                            .foregroundStyle(ChiffresTheme.inkSecondary)
                        Text(emptyActivitySubtitle)
                            .font(.caption)
                            .foregroundStyle(ChiffresTheme.inkTertiary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 36)
                } else {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        if index > 0 {
                            Rectangle()
                                .fill(ChiffresTheme.hairline)
                                .frame(height: 0.5)
                                .padding(.horizontal, 14)
                        }
                        activityRow(item)
                    }
                }
            }
            .chiffresCard(cornerRadius: 12)
        }
    }

    private var emptyActivityTitle: String {
        switch activityFilter {
        case .all: return "No activity yet"
        case .invoices: return "No invoices yet"
        case .estimates: return "No estimates yet"
        case .vouchers: return "No vouchers for this client"
        }
    }

    private var emptyActivitySubtitle: String {
        switch activityFilter {
        case .all: return "Create an estimate, invoice, or voucher using the actions above."
        case .invoices: return "Use New Invoice in the header to create one for this client."
        case .estimates: return "Use New Estimate in the header to create one for this client."
        case .vouchers: return "Create a voucher above, or link an existing voucher in the Vouchers view."
        }
    }

    private func activityFilterPill(_ filter: ActivityFilter, count: Int) -> some View {
        let isActive = activityFilter == filter
        return Button {
            activityFilter = filter
        } label: {
            HStack(spacing: 5) {
                Text(filter.rawValue)
                    .font(.caption.weight(isActive ? .semibold : .medium))
                Text("\(count)")
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .opacity(isActive ? 0.85 : 0.7)
            }
            .foregroundStyle(isActive ? ChiffresTheme.surface : ChiffresTheme.inkSecondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                isActive ? ChiffresTheme.inkPrimary : ChiffresTheme.surface,
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .strokeBorder(isActive ? Color.clear : ChiffresTheme.hairline, lineWidth: 0.75)
            )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func activityRow(_ item: ClientActivityItem) -> some View {
        switch item {
        case .document(let doc):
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
                .frame(minWidth: 135, alignment: .leading)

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
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

        case .voucher(let voucher, let role):
            HStack(spacing: 12) {
                Image(systemName: "giftcard")
                    .font(.system(size: 13))
                    .foregroundStyle(ChiffresTheme.inkTertiary)
                    .frame(width: 18)

                Button(voucher.code.isEmpty ? "Voucher" : voucher.code) {
                    appState.selectedVoucherId = voucher.id
                    appState.selectedSection = .vouchers
                }
                .buttonStyle(.chiffresLink)
                .font(.callout.weight(.semibold).monospacedDigit())
                .frame(minWidth: 135, alignment: .leading)

                Text(SwissFormat.date(voucher.purchaseDate))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(ChiffresTheme.inkTertiary)
                    .frame(width: 78, alignment: .leading)

                HStack(spacing: 6) {
                    Text(voucherSummaryText(voucher))
                        .font(.callout)
                        .foregroundStyle(ChiffresTheme.inkSecondary)
                        .lineLimit(1)

                    if let roleLabel = role.badgeLabel {
                        Text(roleLabel)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(ChiffresTheme.inkTertiary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(ChiffresTheme.surfaceSubtle, in: Capsule())
                            .overlay(Capsule().strokeBorder(ChiffresTheme.hairline, lineWidth: 0.5))
                    }
                }

                Spacer(minLength: 8)

                Text(SwissFormat.amount(voucher.amountPaidDecimal, currency: voucher.currencyCode))
                    .font(.callout.weight(.medium).monospacedDigit())
                    .foregroundStyle(ChiffresTheme.inkPrimary)

                VoucherStatusBadge(voucher: voucher)
                    .frame(minWidth: 96, alignment: .trailing)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }

    private func voucherSummaryText(_ voucher: Voucher) -> String {
        var parts: [String] = []
        if voucher.voucherType == .service, !voucher.serviceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            parts.append(voucher.serviceName)
        } else {
            parts.append("Gift Voucher")
        }
        let recipient = voucher.recipientName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !recipient.isEmpty {
            parts.append("for \(recipient)")
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - Tab 2: Details & Billing

    private func detailsTabContent(client: Client) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            EditorSection("Identity & Contact") {
                HStack(alignment: .top, spacing: 12) {
                    EditorField("Organization") {
                        TextField("Company or studio name", text: binding(\.organization))
                            .textFieldStyle(.roundedBorder)
                    }
                    EditorField("Client #") {
                        TextField("Optional", text: binding(\.clientNumber))
                            .textFieldStyle(.roundedBorder)
                    }
                    .frame(width: 140)
                }

                HStack(alignment: .top, spacing: 12) {
                    EditorField("First Name") {
                        TextField("", text: binding(\.firstName))
                            .textFieldStyle(.roundedBorder)
                    }
                    EditorField("Last Name") {
                        TextField("", text: binding(\.lastName))
                            .textFieldStyle(.roundedBorder)
                    }
                }

                HStack(alignment: .top, spacing: 12) {
                    EditorField("Email") {
                        TextField("client@example.ch", text: binding(\.email))
                            .textFieldStyle(.roundedBorder)
                    }
                    EditorField("Phone") {
                        TextField("+41 79 000 00 00", text: binding(\.phone))
                            .textFieldStyle(.roundedBorder)
                    }
                }

                EditorField("Address") {
                    TextField("Street and number", text: binding(\.address), axis: .vertical)
                        .lineLimit(1...3)
                        .textFieldStyle(.roundedBorder)
                }

                HStack(alignment: .top, spacing: 12) {
                    EditorField("ZIP") {
                        TextField("1700", text: binding(\.zip))
                            .textFieldStyle(.roundedBorder)
                    }
                    .frame(width: 96)

                    EditorField("City") {
                        TextField("Fribourg", text: binding(\.city))
                            .textFieldStyle(.roundedBorder)
                    }

                    EditorField("Country") {
                        TextField("CH", text: binding(\.countryCode))
                            .textFieldStyle(.roundedBorder)
                    }
                    .frame(width: 84)
                }
            }

            EditorSection("Billing Defaults") {
                HStack(alignment: .top, spacing: 16) {
                    EditorField("Currency") {
                        ChiffresMenuPicker(
                            selection: binding(\.defaultCurrencyCode),
                            options: appState.currencies.map { ($0.code, $0.code) },
                            placeholder: "CHF"
                        )
                    }
                    .frame(width: 120)

                    EditorField("Language") {
                        ChiffresMenuPicker(
                            selection: binding(\.defaultLanguage),
                            options: DocumentLanguage.allCases.map { ($0, $0.displayName) }
                        )
                    }
                    .frame(width: 150)

                    EditorField("Payment Terms") {
                        Stepper("\(client.defaultPaymentDays) days", value: binding(\.defaultPaymentDays), in: 0...180)
                    }
                }

                Toggle("Archive this client", isOn: binding(\.archived))
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }

            EditorSection("Notes") {
                TextEditor(text: binding(\.notes))
                    .font(.body)
                    .frame(minHeight: 80)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .background(ChiffresTheme.surfaceSubtle.opacity(0.45), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(ChiffresTheme.hairline, lineWidth: 1)
                    )
            }

            if hasUnsavedChanges {
                HStack {
                    Text("You have unsaved changes.")
                        .font(.caption)
                        .foregroundStyle(ChiffresTheme.inkSecondary)
                    Spacer()
                    Button("Discard") { syncDraft() }
                        .buttonStyle(.chiffresSecondary)
                    Button("Save Changes") { saveDraftClient() }
                        .buttonStyle(.chiffresPrimary)
                }
                .padding(12)
                .chiffresCard(cornerRadius: 10)
            }
        }
    }

    // MARK: - Tab 3: Projects

    private func projectsTabContent(clientId: String, projects: [Project]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                TextField("New project name...", text: $newProjectName)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        if !newProjectName.trimmingCharacters(in: .whitespaces).isEmpty {
                            addProject(for: clientId)
                        }
                    }
                Button("Add Project") { addProject(for: clientId) }
                    .buttonStyle(.chiffresSecondary)
                    .disabled(newProjectName.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            VStack(spacing: 0) {
                if projects.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "folder")
                            .font(.title2)
                            .foregroundStyle(ChiffresTheme.inkTertiary)
                        Text("No projects for this client yet.")
                            .font(.callout)
                            .foregroundStyle(ChiffresTheme.inkSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
                } else {
                    ForEach(Array(projects.enumerated()), id: \.element.id) { index, proj in
                        if index > 0 {
                            Rectangle()
                                .fill(ChiffresTheme.hairline)
                                .frame(height: 0.5)
                                .padding(.horizontal, 14)
                        }
                        HStack(spacing: 10) {
                            Image(systemName: "folder")
                                .foregroundStyle(ChiffresTheme.inkTertiary)
                            Text(proj.name)
                                .font(.callout.weight(.medium))
                                .foregroundStyle(ChiffresTheme.inkPrimary)
                            Spacer()
                            let docCount = appState.documents.filter { $0.projectId == proj.id }.count
                            Text("\(docCount) doc\(docCount == 1 ? "" : "s")")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(ChiffresTheme.inkSecondary)
                            Button(role: .destructive) { deleteProject(proj) } label: {
                                Image(systemName: "trash")
                                    .foregroundStyle(ChiffresTheme.inkTertiary)
                            }
                            .buttonStyle(.chiffresGhost)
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

    private func binding<T>(_ keyPath: WritableKeyPath<Client, T>) -> Binding<T> {
        Binding(
            get: { draftClient![keyPath: keyPath] },
            set: { draftClient?[keyPath: keyPath] = $0 }
        )
    }

    private func syncDraft() {
        let current = appState.clients.first(where: { $0.id == selectedClientId })
        draftClient = current
        savedClientSnapshot = current
    }

    private func addNewClient() {
        guard let store = appState.store else { return }
        let c = Client(organization: "New Client")
        do {
            try store.saveClient(c, markLocallyModified: false)
            appState.reloadAll()
            selectedClientId = c.id
            syncDraft()
            activeTab = .details
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func saveDraftClient() {
        guard let c = draftClient, let store = appState.store else { return }
        do {
            try store.saveClient(c)
            appState.reloadAll()
            let updated = appState.clients.first(where: { $0.id == c.id }) ?? c
            draftClient = updated
            savedClientSnapshot = updated
            appState.showToast("Saved \(updated.displayName)")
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

    private func createVoucherForClient(_ client: Client) {
        guard let store = appState.store else { return }
        do {
            let voucher = try store.createManualVoucher(
                clientId: client.id,
                buyerName: client.displayName,
                buyerEmail: client.email,
                language: client.defaultLanguage
            )
            appState.reloadAll()
            appState.selectedVoucherId = voucher.id
            appState.selectedSection = .vouchers
            appState.showToast("Created voucher \(voucher.code) for \(client.displayName)")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }
}

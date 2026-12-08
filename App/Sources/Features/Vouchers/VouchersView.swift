import SwiftUI
import AppKit
import ChiffresCore
import ChiffresPDF

struct VouchersView: View {
    @Environment(AppState.self) private var appState

    @State private var searchText = ""
    @State private var filter: VoucherFilter = .all
    @State private var selectedVoucherId: String?
    @State private var draft: Voucher?
    @State private var showPDFPreview = true
    @State private var previewPDFData: Data?
    @State private var showSettings = false
    @State private var lastSavedDraft: Voucher?
    @State private var isAutoSaving: Bool = false
    @State private var autoSaveTask: Task<Void, Never>? = nil

    enum VoucherFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case active = "Pending & Active"
        case pending = "Pending Review"
        case used = "Used"
        case closed = "Rejected / Expired"

        var id: String { rawValue }
    }

    private var filteredVouchers: [Voucher] {
        appState.vouchers.filter { v in
            guard !v.archived else { return false }
            let eff = v.effectiveStatus
            switch filter {
            case .all: break
            case .active: guard eff == .pending || eff == .issued else { return false }
            case .pending: guard eff == .pending else { return false }
            case .used: guard eff == .redeemed else { return false }
            case .closed: guard eff == .rejected || eff == .expired else { return false }
            }

            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !q.isEmpty {
                let hay = "\(v.code) \(v.buyerName) \(v.buyerEmail) \(v.recipientName) \(v.serviceName) \(v.stripePaymentIntentId ?? "")".lowercased()
                if !hay.contains(q) { return false }
            }
            return true
        }
    }

    var body: some View {
        ResizableSplitView(
            initialLeadingWidth: 320,
            minLeadingWidth: 270,
            maxLeadingWidth: 420,
            minTrailingWidth: 560
        ) {
            voucherListColumn
        } trailing: {
            if let _ = draft {
                voucherDetailPane
            } else {
                ContentUnavailableView(
                    "No Voucher Selected",
                    systemImage: "giftcard",
                    description: Text("Create a manual voucher or pull paid vouchers from Stripe.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            if let deepLinked = appState.selectedVoucherId,
               appState.vouchers.contains(where: { $0.id == deepLinked }) {
                if !filteredVouchers.contains(where: { $0.id == deepLinked }) {
                    filter = .all
                    searchText = ""
                }
                selectedVoucherId = deepLinked
            } else if selectedVoucherId == nil {
                selectedVoucherId = filteredVouchers.first?.id
            }
            loadSelectedVoucher()
        }
        .onChange(of: appState.selectedVoucherId) { _, newValue in
            guard let newValue, newValue != selectedVoucherId,
                  appState.vouchers.contains(where: { $0.id == newValue }) else { return }
            if !filteredVouchers.contains(where: { $0.id == newValue }) {
                filter = .all
                searchText = ""
            }
            selectedVoucherId = newValue
        }
        .onChange(of: selectedVoucherId) { _, newValue in
            flushAutoSave()
            if appState.selectedVoucherId != newValue {
                appState.selectedVoucherId = newValue
            }
            loadSelectedVoucher()
        }
        .onChange(of: appState.vouchers) { _, _ in
            if let sid = selectedVoucherId, let updated = appState.vouchers.first(where: { $0.id == sid }) {
                if draft?.id != updated.id || (!isAutoSaving && draft?.updatedAt != updated.updatedAt) {
                    lastSavedDraft = updated
                    draft = updated
                    refreshPreview()
                }
            } else if selectedVoucherId == nil {
                selectedVoucherId = filteredVouchers.first?.id
                loadSelectedVoucher()
            }
        }
        .onChange(of: draft) { _, newValue in
            if newValue != lastSavedDraft {
                refreshPreview()
                scheduleAutoSave()
            }
        }
        .onDisappear { flushAutoSave() }
    }

    // MARK: - Left Column: Filterable Voucher List with One-Click Used Tick

    private var voucherListColumn: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    Text("Vouchers")
                        .font(.headline)
                    Spacer()

                    Button {
                        Task { await appState.syncStripeVouchers(fullBackfill: false) }
                    } label: {
                        if appState.isSyncingStripe {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("Sync Stripe", systemImage: "arrow.triangle.2.circlepath")
                        }
                    }
                    .controlSize(.small)
                    .disabled(appState.isSyncingStripe)
                    .help(appState.hasConfiguredStripeKey ? "Pull new succeeded vouchers from Stripe (read-only)" : "Configure your read-only Stripe key in Settings first")

                    Button {
                        createVoucher()
                    } label: {
                        Label("New", systemImage: "plus")
                    }
                    .buttonStyle(.chiffresPrimaryCompact)
                }

                TextField("Search code, buyer, recipient, service...", text: $searchText)
                    .textFieldStyle(.roundedBorder)

                ChiffresMenuPicker(
                    selection: $filter,
                    options: VoucherFilter.allCases.map { ($0, $0.rawValue) },
                    compact: true
                )
            }
            .padding(14)

            Divider()

            if filteredVouchers.isEmpty {
                ContentUnavailableView(
                    "No Vouchers",
                    systemImage: "giftcard",
                    description: Text(appState.vouchers.isEmpty
                        ? "Click + New to create a voucher or Sync Stripe to pull paid website vouchers."
                        : "No vouchers match this filter.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(filteredVouchers, selection: $selectedVoucherId) { voucher in
                    voucherRow(voucher)
                        .tag(voucher.id)
                }
                .listStyle(.inset)
            }

            Divider()

            HStack {
                let openCount = filteredVouchers.filter { $0.effectiveStatus == .issued || $0.effectiveStatus == .pending }.count
                Text("\(filteredVouchers.count) voucher(s) • \(openCount) open")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                let openSum = filteredVouchers
                    .filter { $0.effectiveStatus == .issued || $0.effectiveStatus == .pending }
                    .reduce(Decimal.zero) { $0 + $1.voucherValueDecimal }
                Text(SwissFormat.amount(openSum, currency: "CHF"))
                    .font(.caption.weight(.semibold).monospacedDigit())
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.bar)
        }
    }

    private func voucherRow(_ voucher: Voucher) -> some View {
        HStack(alignment: .top, spacing: 10) {
            // Instant one-click tick to mark Used / Active
            Button {
                quickToggleUsed(voucher)
            } label: {
                Image(systemName: voucher.isUsed ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(voucher.isUsed ? Color.green : Color.secondary)
            }
            .buttonStyle(.plain)
            .padding(.top, 2)
            .help(voucher.isUsed ? "Marked Used — click to mark Active again" : "Tick when voucher has been used")

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(voucher.code.isEmpty ? "Voucher" : voucher.code)
                        .font(.headline.monospacedDigit())
                        .strikethrough(voucher.isUsed, color: .secondary)
                    if voucher.source == .stripe {
                        Text("Stripe")
                            .font(.caption2.weight(.medium))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.indigo.opacity(0.15), in: Capsule())
                            .foregroundStyle(.indigo)
                    }
                    if voucher.hasAmountDiscrepancy {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .help("Stripe amount_received differs from metadata.originalAmount")
                    }
                    Spacer()
                    Text(SwissFormat.amount(voucher.voucherValueDecimal, currency: voucher.currencyCode))
                        .font(.callout.weight(.semibold).monospacedDigit())
                }

                Text(voucher.displayTitle)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)

                let peopleLine = [
                    voucher.recipientName.isEmpty ? nil : "Pour : \(voucher.recipientName)",
                    voucher.buyerName.isEmpty ? (voucher.buyerEmail.isEmpty ? nil : voucher.buyerEmail) : "Par : \(voucher.buyerName)"
                ].compactMap { $0 }.joined(separator: " • ")

                if !peopleLine.isEmpty {
                    Text(peopleLine)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                HStack {
                    Text(SwissFormat.date(voucher.purchaseDate))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    if voucher.deliveryType == .printed {
                        Text("Printed")
                            .font(.caption2)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.secondary.opacity(0.14), in: Capsule())
                    }
                    Spacer()
                    VoucherStatusBadge(voucher: voucher)
                }
            }
        }
        .padding(.vertical, 4)
        .opacity(voucher.isUsed || voucher.status == .rejected ? 0.72 : 1.0)
    }

    // MARK: - Right Detail Pane + Live PDF Preview

    private var voucherDetailPane: some View {
        VStack(spacing: 0) {
            detailToolbar
            Divider()

            if showPDFPreview {
                ResizableSplitView(
                    initialLeadingWidth: 460,
                    minLeadingWidth: 380,
                    maxLeadingWidth: 700,
                    minTrailingWidth: 340
                ) {
                    detailFormScroll
                } trailing: {
                    VStack(spacing: 0) {
                        HStack {
                            Label("Live Voucher PDF Preview", systemImage: "doc.viewfinder")
                                .font(.caption.weight(.semibold))
                            Spacer()
                            if let layoutId = draft?.layoutId,
                               let layout = appState.voucherLayouts.first(where: { $0.id == layoutId }) {
                                Text(layout.config.pageFormat.shortName)
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.secondary.opacity(0.16), in: Capsule())
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(.bar)
                        Divider()
                        PDFPreviewView(pdfData: previewPDFData)
                    }
                }
            } else {
                detailFormScroll
            }
        }
    }

    private var detailToolbar: some View {
        Group {
            if let v = draft {
                StudioTopBar {
                    HStack(spacing: 8) {
                        Text(v.code.isEmpty ? "Voucher" : v.code)
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(ChiffresTheme.inkPrimary)
                        VoucherStatusBadge(voucher: v)
                    }
                } center: {
                    EmptyView()
                } trailing: {
                    HStack(spacing: 8) {
                        AutosaveStatusPill(isSaving: isAutoSaving)

                        Button("") { saveDraft(silent: false) }
                            .keyboardShortcut("s", modifiers: .command)
                            .frame(width: 0, height: 0)
                            .opacity(0)
                            .accessibilityHidden(true)

                        if v.status == .pending {
                            Button {
                                draft?.status = .issued
                                saveDraft()
                            } label: {
                                Label("Accept & Issue", systemImage: "checkmark.seal")
                            }
                            .buttonStyle(.chiffresPrimaryCompact)
                            .fixedSize()
                        } else {
                            Button {
                                toggleDraftUsed()
                            } label: {
                                Label(v.isUsed ? "Mark Unused" : "Mark Used", systemImage: v.isUsed ? "arrow.uturn.backward.circle" : "checkmark.circle.fill")
                            }
                            .buttonStyle(.chiffresPrimaryCompact)
                            .fixedSize()
                        }

                        Button {
                            saveDraft(silent: true)
                            if let current = draft {
                                appState.exportVoucherPDF(current)
                            }
                        } label: {
                            Label("Export PDF", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(.chiffresSecondaryCompact)
                        .fixedSize()
                        .keyboardShortcut("e", modifiers: .command)

                        CompactEllipsisMenu {
                            if v.status == .pending {
                                Button(v.isUsed ? "Mark Unused" : "Mark Used") {
                                    toggleDraftUsed()
                                }
                            }
                            Button("Mark Active (Issued)") {
                                draft?.status = .issued
                                draft?.redeemedAt = nil
                                saveDraft()
                            }
                            Button("Mark Rejected / Refunded", role: .destructive) {
                                draft?.status = .rejected
                                saveDraft()
                            }
                            Divider()
                            Button("Delete Voucher", role: .destructive) { deleteSelected() }
                        }

                        Button {
                            showPDFPreview.toggle()
                        } label: {
                            Image(systemName: "sidebar.right")
                        }
                        .buttonStyle(.chiffresGhost(active: showPDFPreview))
                        .help("Toggle Live Voucher PDF Preview")
                    }
                }
            }
        }
    }

    private var detailFormScroll: some View {
        ScrollView {
            if let v = draft {
                VStack(alignment: .leading, spacing: 24) {
                    if v.hasAmountDiscrepancy {
                        HStack(spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Stripe Amount Discrepancy Detected")
                                    .font(.callout.weight(.semibold))
                                Text("Stripe received \(SwissFormat.amount(v.amountPaidDecimal, currency: v.currencyCode)) (minus \(SwissFormat.amount(v.shippingFeeDecimal, currency: v.currencyCode)) shipping = \(SwissFormat.amount(v.voucherValueDecimal, currency: v.currencyCode))), whereas metadata.originalAmount reported \(v.metadataOriginalAmountCHF ?? "—") CHF. Chiffres trusts Stripe amount_received.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(10)
                        .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                    }

                    EditorSection("Voucher") {
                        HStack(alignment: .top, spacing: 12) {
                            EditorField("Type") {
                                ChiffresMenuPicker(
                                    selection: binding(\.voucherType),
                                    options: VoucherType.allCases.map { ($0, $0.displayName) }
                                )
                            }
                            EditorField("Value (CHF)") {
                                TextField("100.00", text: binding(\.voucherValueCHF))
                                    .textFieldStyle(.roundedBorder)
                                    .multilineTextAlignment(.trailing)
                            }
                        }
                        if v.voucherType == .service {
                            HStack(alignment: .top, spacing: 12) {
                                EditorField("Service") {
                                    TextField("e.g. Massage sur-mesure", text: binding(\.serviceName))
                                        .textFieldStyle(.roundedBorder)
                                }
                                EditorField("Service ID") {
                                    TextField("optional slug", text: binding(\.serviceId))
                                        .textFieldStyle(.roundedBorder)
                                }
                            }
                        }
                        HStack(alignment: .top, spacing: 12) {
                            EditorField("Purchased") {
                                DatePicker("", selection: binding(\.purchaseDate), displayedComponents: .date)
                                    .labelsHidden().fixedSize()
                            }
                            EditorField("Valid until") {
                                DatePicker("", selection: Binding(
                                    get: { draft?.validUntil ?? Calendar.current.date(byAdding: .year, value: 1, to: v.purchaseDate) ?? v.purchaseDate },
                                    set: { draft?.validUntil = $0 }
                                ), displayedComponents: .date)
                                .labelsHidden().fixedSize()
                            }
                        }
                    }

                    EditorSection("People") {
                        EditorField("Linked Client") {
                            let clientOptions: [(String, String)] = [("", "None (unlinked)")]
                                + appState.clients
                                    .filter { !$0.archived || $0.id == draft?.clientId }
                                    .map { ($0.id, $0.displayName) }
                            ChiffresMenuPicker(
                                selection: Binding<String>(
                                    get: { draft?.clientId ?? "" },
                                    set: { newId in
                                        let resolved = newId.isEmpty ? nil : newId
                                        draft?.clientId = resolved
                                        if let resolved, let client = appState.clients.first(where: { $0.id == resolved }) {
                                            if (draft?.buyerName ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                                draft?.buyerName = client.displayName
                                            }
                                            if (draft?.buyerEmail ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                                               !client.email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                                draft?.buyerEmail = client.email
                                            }
                                        }
                                    }
                                ),
                                options: clientOptions,
                                placeholder: "None (unlinked)"
                            )
                        }
                        HStack(alignment: .top, spacing: 12) {
                            EditorField("For (recipient)") {
                                TextField("Optional recipient name", text: binding(\.recipientName))
                                    .textFieldStyle(.roundedBorder)
                            }
                            EditorField("Bought by") {
                                TextField("Marie Dupont", text: binding(\.buyerName))
                                    .textFieldStyle(.roundedBorder)
                            }
                        }
                        EditorField("Buyer email") {
                            TextField("marie@example.ch", text: binding(\.buyerEmail))
                                .textFieldStyle(.roundedBorder)
                        }
                    }

                    EditorSection("Payment") {
                        HStack(alignment: .top, spacing: 12) {
                            EditorField("Shipping fee (CHF)") {
                                TextField("0", text: binding(\.shippingFeeCHF))
                                    .textFieldStyle(.roundedBorder)
                                    .multilineTextAlignment(.trailing)
                            }
                            EditorField("Total paid (CHF)") {
                                TextField("100.00", text: binding(\.amountPaidCHF))
                                    .textFieldStyle(.roundedBorder)
                                    .multilineTextAlignment(.trailing)
                            }
                        }
                        Toggle("Payment received", isOn: binding(\.isPaid))
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }

                    EditorSection("Redemption & notes") {
                        HStack {
                            Toggle("Redeemed", isOn: Binding(
                                get: { draft?.isUsed ?? false },
                                set: { isNowUsed in
                                    draft?.status = isNowUsed ? .redeemed : .issued
                                    draft?.redeemedAt = isNowUsed ? (draft?.redeemedAt ?? Date()) : nil
                                }
                            ))
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            Spacer()
                            if v.isUsed {
                                DatePicker("on", selection: Binding(
                                    get: { draft?.redeemedAt ?? Date() },
                                    set: { draft?.redeemedAt = $0 }
                                ), displayedComponents: .date)
                                .fixedSize()
                            }
                        }
                        TextField("Redemption note (e.g. used during a 60 min session)", text: binding(\.redemptionNotes))
                            .textFieldStyle(.roundedBorder)
                        EditorField("Internal notes") {
                            TextEditor(text: binding(\.notes))
                                .font(.callout)
                                .scrollContentBackground(.hidden)
                                .padding(4)
                                .frame(minHeight: 54, maxHeight: 100)
                                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                        }
                    }

                    DisclosureGroup(isExpanded: $showSettings) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(alignment: .top, spacing: 12) {
                                EditorField("Code") {
                                    TextField("BC-2026-0001", text: binding(\.code)).textFieldStyle(.roundedBorder)
                                }
                                EditorField("Status") {
                                    ChiffresMenuPicker(
                                        selection: binding(\.status),
                                        options: VoucherStatus.allCases.map { ($0, $0.displayName) }
                                    )
                                }
                            }
                            HStack(alignment: .top, spacing: 12) {
                                EditorField("Delivery") {
                                    ChiffresMenuPicker(
                                        selection: binding(\.deliveryType),
                                        options: VoucherDeliveryType.allCases.map { ($0, $0.displayName) }
                                    )
                                }
                                EditorField("Layout") {
                                    ChiffresMenuPicker(
                                        selection: binding(\.layoutId),
                                        options: appState.voucherLayouts
                                            .filter { !$0.archived }
                                            .map { (Optional($0.id), $0.name) },
                                        placeholder: "Default Layout"
                                    )
                                }
                                EditorField("Language") {
                                    ChiffresMenuPicker(
                                        selection: binding(\.language),
                                        options: DocumentLanguage.allCases.map { ($0, $0.displayName) }
                                    )
                                }
                            }
                        }
                        .padding(.top, 10)
                    } label: {
                        HStack(spacing: 8) {
                            Text("Voucher settings").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                            if !showSettings {
                                Text("\(v.deliveryType.displayName) · \(v.language.displayName)")
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { withAnimation(.easeOut(duration: 0.2)) { showSettings.toggle() } }
                    }

                    if v.source == .stripe || v.stripePaymentIntentId != nil {
                        GroupBox("Stripe PaymentIntent (Read-Only Sync)") {
                            VStack(alignment: .leading, spacing: 6) {
                                if let pi = v.stripePaymentIntentId {
                                    HStack {
                                        Text("PaymentIntent ID:")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        Text(pi)
                                            .font(.caption.monospaced())
                                            .textSelection(.enabled)
                                        Spacer()
                                        Button("Copy") {
                                            NSPasteboard.general.clearContents()
                                            NSPasteboard.general.setString(pi, forType: .string)
                                            appState.showToast("Copied \(pi)")
                                        }
                                        .controlSize(.mini)
                                    }
                                }
                                if let orig = v.serviceOriginalPriceDecimal, let disc = v.serviceVoucherPriceDecimal {
                                    Text("Catalog Price: \(SwissFormat.amount(orig, currency: "CHF")) → Voucher Price: \(SwissFormat.amount(disc, currency: "CHF"))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                if !v.stripeDescription.isEmpty {
                                    Text(v.stripeDescription)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .textSelection(.enabled)
                                }
                                if let syncedAt = v.stripeSyncedAt {
                                    Text("Last synced: \(SwissFormat.date(syncedAt))")
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .padding(6)
                        }
                    }
                }
                .padding(20)
            }
        }
    }

    // MARK: - Actions

    private func binding<T>(_ keyPath: WritableKeyPath<Voucher, T>) -> Binding<T> {
        Binding(
            get: { draft![keyPath: keyPath] },
            set: { draft?[keyPath: keyPath] = $0 }
        )
    }

    private func loadSelectedVoucher() {
        autoSaveTask?.cancel()
        autoSaveTask = nil
        isAutoSaving = false
        if let id = selectedVoucherId, let found = appState.vouchers.first(where: { $0.id == id }) {
            lastSavedDraft = found
            draft = found
            refreshPreview()
        } else {
            lastSavedDraft = nil
            draft = nil
            previewPDFData = nil
        }
    }

    private func refreshPreview() {
        guard let v = draft else {
            previewPDFData = nil
            return
        }
        previewPDFData = appState.renderVoucherPDF(for: v)
    }

    private func createVoucher() {
        flushAutoSave()
        guard let store = appState.store else { return }
        do {
            let created = try store.createManualVoucher()
            appState.reloadAll()
            selectedVoucherId = created.id
            lastSavedDraft = created
            draft = created
            refreshPreview()
            appState.showToast("Created voucher \(created.code)")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func quickToggleUsed(_ voucher: Voucher) {
        if voucher.id == draft?.id {
            flushAutoSave()
        }
        guard let store = appState.store else { return }
        do {
            let updated = try store.toggleVoucherRedeemed(id: voucher.id, used: !voucher.isUsed)
            appState.reloadAll()
            if draft?.id == updated.id {
                lastSavedDraft = updated
                draft = updated
            }
            appState.showToast(updated.isUsed ? "Marked \(updated.code) as Used" : "Marked \(updated.code) as Active")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func toggleDraftUsed() {
        guard let v = draft else { return }
        quickToggleUsed(v)
    }

    private func scheduleAutoSave() {
        guard let current = draft, current != lastSavedDraft else { return }
        isAutoSaving = true
        autoSaveTask?.cancel()
        autoSaveTask = Task {
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                saveDraft(silent: true)
            }
        }
    }

    private func flushAutoSave() {
        autoSaveTask?.cancel()
        autoSaveTask = nil
        guard let current = draft else {
            isAutoSaving = false
            return
        }
        if isAutoSaving || current != lastSavedDraft {
            saveDraft(silent: true)
        }
    }

    private func saveDraft(silent: Bool = false) {
        autoSaveTask?.cancel()
        autoSaveTask = nil
        guard let store = appState.store, var v = draft else {
            isAutoSaving = false
            return
        }
        guard appState.vouchers.contains(where: { $0.id == v.id }) else {
            isAutoSaving = false
            return
        }
        if v.status == .redeemed && v.redeemedAt == nil {
            v.redeemedAt = Date()
        } else if v.status != .redeemed {
            v.redeemedAt = nil
        }
        do {
            try store.saveVoucher(v)
            appState.reloadAll()
            let persisted = appState.vouchers.first(where: { $0.id == v.id }) ?? v
            lastSavedDraft = persisted
            draft = persisted
            isAutoSaving = false
            if !silent {
                refreshPreview()
                appState.showToast("Saved voucher \(persisted.code)")
            }
        } catch {
            isAutoSaving = false
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func deleteSelected() {
        autoSaveTask?.cancel()
        autoSaveTask = nil
        isAutoSaving = false
        guard let store = appState.store, let id = draft?.id else { return }
        lastSavedDraft = nil
        draft = nil
        selectedVoucherId = nil
        do {
            try store.deleteVoucher(id: id)
            appState.reloadAll()
            appState.showToast("Deleted voucher")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }
}

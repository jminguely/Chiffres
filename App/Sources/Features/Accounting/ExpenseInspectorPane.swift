import SwiftUI
import AppKit
import UniformTypeIdentifiers
import ChiffresCore

/// Inline right-hand Inspector + live Receipt PDF/Image preview for `ExpensesWorkspaceView` (replaces modal editing).
struct ExpenseInspectorPane: View {
    @Environment(AppState.self) private var appState

    let expense: Expense
    let onMarkedReviewed: (String) -> Void
    let onDeleted: (String) -> Void

    private struct EditableSnapshot: Equatable {
        let isoDay: String
        let label: String
        let categoryId: String
        let amount: Decimal
        let originalAmount: Decimal?
        let originalCurrency: String?
        let notes: String
        let status: ExpenseStatus

        static func from(_ expense: Expense) -> EditableSnapshot {
            let origAmt = expense.originalAmountDecimal.flatMap { $0 > 0 ? $0 : nil }
            let origCur = expense.originalCurrency?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            return EditableSnapshot(
                isoDay: SwissFormat.isoDay(expense.expenseDate),
                label: expense.label.trimmingCharacters(in: .whitespacesAndNewlines),
                categoryId: expense.categoryId,
                amount: expense.amountDecimal,
                originalAmount: origAmt,
                originalCurrency: (origCur?.isEmpty == false) ? origCur : nil,
                notes: expense.notes,
                status: expense.status
            )
        }
    }

    @State private var date: Date
    @State private var label: String
    @State private var categoryId: String
    @State private var amountText: String
    @State private var originalAmountText: String
    @State private var originalCurrency: String
    @State private var notes: String
    @State private var status: ExpenseStatus
    @State private var lastSavedExpense: Expense
    @State private var isAutoSaving: Bool = false
    @State private var autoSaveTask: Task<Void, Never>? = nil
    @State private var isDeleted: Bool = false
    @State private var attachments: [ExpenseAttachment] = []
    @State private var selectedAttachmentId: String?
    @State private var isDropTargeted: Bool = false
    @State private var isCalculatingFX: Bool = false
    @State private var lastFXQuote: DailyExchangeRateQuote?
    @State private var fxErrorMessage: String?
    @State private var fxCalculationTask: Task<Void, Never>?

    init(
        expense: Expense,
        onMarkedReviewed: @escaping (String) -> Void,
        onDeleted: @escaping (String) -> Void
    ) {
        self.expense = expense
        self.onMarkedReviewed = onMarkedReviewed
        self.onDeleted = onDeleted
        _date = State(initialValue: expense.expenseDate)
        _label = State(initialValue: expense.label)
        _categoryId = State(initialValue: expense.categoryId)
        _amountText = State(initialValue: expense.amountDecimal > 0 ? expense.amountDecimal.exactString : "")
        _originalAmountText = State(initialValue: expense.originalAmount ?? "")
        _originalCurrency = State(initialValue: expense.originalCurrency ?? "")
        _notes = State(initialValue: expense.notes)
        _status = State(initialValue: expense.status)
        _lastSavedExpense = State(initialValue: expense)
    }

    private var selectedAttachment: ExpenseAttachment? {
        attachments.first(where: { $0.id == selectedAttachmentId }) ?? attachments.first
    }

    private var accountCurrencyCode: String {
        let code = appState.profile.defaultCurrencyCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return code.isEmpty ? "CHF" : code
    }

    private var canCalculateFX: Bool {
        Decimal.parse(originalAmountText) > 0
            && !originalCurrency.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !isCalculatingFX
    }

    private var canMarkReviewed: Bool {
        !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && Decimal.parse(amountText) > 0
    }

    private var currentSnapshot: EditableSnapshot {
        let origAmt = Decimal.parse(originalAmountText)
        let origCur = originalCurrency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return EditableSnapshot(
            isoDay: SwissFormat.isoDay(date),
            label: label.trimmingCharacters(in: .whitespacesAndNewlines),
            categoryId: categoryId,
            amount: Decimal.parse(amountText),
            originalAmount: origAmt > 0 ? origAmt : nil,
            originalCurrency: origCur.isEmpty ? nil : origCur,
            notes: notes,
            status: status
        )
    }

    private var lastSavedSnapshot: EditableSnapshot {
        EditableSnapshot.from(lastSavedExpense)
    }

    private var isDirty: Bool {
        currentSnapshot != lastSavedSnapshot
    }

    private var canAutoSaveCurrentState: Bool {
        status == .needsReview || canMarkReviewed
    }

    var body: some View {
        VStack(spacing: 0) {
            inspectorHeader
            Divider().overlay(ChiffresTheme.hairline)

            HStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        detailsCard
                        foreignCurrencyCard
                        notesCard
                        receiptsCard
                    }
                    .padding(18)
                }
                .frame(minWidth: 320, idealWidth: 370, maxWidth: 420)
                .background(ChiffresTheme.canvas)

                Divider().overlay(ChiffresTheme.hairline)

                previewColumn
            }
        }
        .onAppear {
            attachments = appState.attachments(for: expense.id)
            selectedAttachmentId = attachments.first?.id
        }
        .onChange(of: appState.expenseAttachments) { _, _ in
            attachments = appState.attachments(for: expense.id)
            if selectedAttachmentId == nil || !attachments.contains(where: { $0.id == selectedAttachmentId }) {
                selectedAttachmentId = attachments.first?.id
            }
        }
        .onDisappear {
            fxCalculationTask?.cancel()
            fxCalculationTask = nil
            flushAutoSave()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            flushAutoSave()
        }
        .onChange(of: currentSnapshot) { _, _ in
            scheduleAutoSave()
        }
        .onChange(of: expense) { _, updated in
            guard !isAutoSaving && !isDirty else { return }
            lastSavedExpense = updated
            guard EditableSnapshot.from(updated) != currentSnapshot else { return }
            date = updated.expenseDate
            label = updated.label
            categoryId = updated.categoryId
            amountText = updated.amountDecimal > 0 ? updated.amountDecimal.exactString : ""
            originalAmountText = updated.originalAmount ?? ""
            originalCurrency = updated.originalCurrency ?? ""
            notes = updated.notes
            status = updated.status
        }
        .onChange(of: date) { _, _ in
            fxErrorMessage = nil
            lastFXQuote = nil
        }
        .onChange(of: originalAmountText) { _, _ in
            fxErrorMessage = nil
        }
        .onChange(of: originalCurrency) { _, _ in
            fxErrorMessage = nil
            lastFXQuote = nil
        }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(ChiffresTheme.vermilion.opacity(0.08))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(
                                ChiffresTheme.vermilion,
                                style: StrokeStyle(lineWidth: 2, dash: [7, 5])
                            )
                    )
                    .overlay {
                        VStack(spacing: 8) {
                            Image(systemName: "paperclip.badge.ellipsis")
                                .font(.system(size: 28, weight: .medium))
                                .foregroundStyle(ChiffresTheme.vermilion)
                            Text("Drop to attach to this expense")
                                .font(.headline)
                            Text("PDFs and images are archived as PDF")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(20)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .padding(10)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDroppedAttachmentProviders(providers)
        }
    }

    private var inspectorHeader: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Circle()
                    .fill(status == .needsReview ? ChiffresTheme.warning : ChiffresTheme.positive)
                    .frame(width: 8, height: 8)
                Text(status == .needsReview ? "Pending Review" : "Reviewed")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(status == .needsReview ? ChiffresTheme.warning : ChiffresTheme.positive)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(
                (status == .needsReview ? ChiffresTheme.warning : ChiffresTheme.positive).opacity(0.12),
                in: Capsule()
            )

            Spacer()

            Button("") { save(newStatus: status, showToast: true) }
                .keyboardShortcut("s", modifiers: .command)
                .frame(width: 0, height: 0)
                .opacity(0)
                .accessibilityHidden(true)

            if status == .complete && !canMarkReviewed {
                HStack(spacing: 4) {
                    Circle()
                        .fill(ChiffresTheme.warning)
                        .frame(width: 5.5, height: 5.5)
                    Text("Label & amount required")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(ChiffresTheme.warning)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(ChiffresTheme.warning.opacity(0.12), in: Capsule())
                .fixedSize()
                .help("Enter a supplier label and an amount greater than 0 to autosave this reviewed expense")
            } else {
                AutosaveStatusPill(isSaving: isAutoSaving)
            }

            if status == .needsReview {
                Button {
                    save(newStatus: .complete, showToast: true)
                } label: {
                    Label("Mark Reviewed", systemImage: "checkmark.circle.fill")
                }
                .buttonStyle(.chiffresPrimary)
                .disabled(!canMarkReviewed)
                .keyboardShortcut(.return, modifiers: .command)
            } else {
                Button("Move to Pending") {
                    save(newStatus: .needsReview, showToast: true)
                }
                .buttonStyle(.chiffresSecondary)
            }

            Button(role: .destructive) {
                deleteCurrentExpense()
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .help("Delete Expense")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(ChiffresTheme.surface)
    }

    private var detailsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Details")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            labeledField("Supplier / Label") {
                TextField("e.g. Media Markt, Infomaniak…", text: $label)
                    .textFieldStyle(.roundedBorder)
            }

            HStack(spacing: 12) {
                labeledField("Date") {
                    DatePicker("", selection: $date, displayedComponents: .date)
                        .labelsHidden()
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                labeledField("Amount (\(accountCurrencyCode))") {
                    TextField("0.00", text: $amountText)
                        .textFieldStyle(.roundedBorder)
                        .monospacedDigit()
                }
            }

            labeledField("Category") {
                ChiffresMenuPicker(
                    selection: $categoryId,
                    options: appState.expenseCategories
                        .filter { !$0.archived }
                        .map { ($0.id, $0.name) },
                    placeholder: "Select Category"
                )
            }
        }
        .padding(14)
        .chiffresCard(cornerRadius: 12)
    }

    private var foreignCurrencyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Foreign Currency (Optional)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            HStack(alignment: .bottom, spacing: 8) {
                labeledField("Original Amount") {
                    TextField("0.00", text: $originalAmountText)
                        .textFieldStyle(.roundedBorder)
                        .monospacedDigit()
                }
                labeledField("Currency") {
                    TextField("EUR / USD", text: $originalCurrency)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 74)
                }
                Button {
                    calculateForeignAmount()
                } label: {
                    if isCalculatingFX {
                        HStack(spacing: 5) {
                            ProgressView()
                                .controlSize(.mini)
                            Text("Calculate")
                        }
                    } else {
                        Label("Calculate", systemImage: "arrow.triangle.2.circlepath")
                    }
                }
                .buttonStyle(.chiffresSecondaryCompact)
                .fixedSize()
                .disabled(!canCalculateFX)
                .help("Fill Amount (\(accountCurrencyCode)) using the daily average rate for \(SwissFormat.date(date))")
            }

            if let fxErrorMessage {
                Text(fxErrorMessage)
                    .font(.caption2)
                    .foregroundStyle(ChiffresTheme.critical)
            } else if let quote = lastFXQuote {
                Text("1 \(quote.baseCurrency) = \(quote.formattedRate) \(quote.targetCurrency) · \(SwissFormat.date(quote.rateDate))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .padding(14)
        .chiffresCard(cornerRadius: 12)
    }

    private var notesCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Notes")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            TextField("Reference, project, accounting details…", text: $notes, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(2...5)
        }
        .padding(14)
        .chiffresCard(cornerRadius: 12)
    }

    private var receiptsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Receipts (\(attachments.count))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button { attachFileFromMac() } label: {
                    Label("Attach…", systemImage: "paperclip")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
            }

            if attachments.isEmpty {
                Text("No receipt attached yet.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            } else {
                VStack(spacing: 6) {
                    ForEach(attachments) { att in
                        let isSelected = selectedAttachment?.id == att.id
                        HStack(spacing: 8) {
                            Image(systemName: att.isPDF ? "doc.richtext" : "photo")
                                .foregroundStyle(isSelected ? ChiffresTheme.vermilion : .secondary)
                            Text(att.originalFilename.isEmpty ? URL(fileURLWithPath: att.relativePath).lastPathComponent : att.originalFilename)
                                .font(.caption.weight(isSelected ? .semibold : .regular))
                                .lineLimit(1)
                            Spacer()
                            Button("Open") { openAttachment(att) }
                                .font(.caption)
                                .buttonStyle(.borderless)
                            Button(role: .destructive) { deleteAttachment(att) } label: {
                                Image(systemName: "trash")
                                    .font(.caption)
                            }
                            .buttonStyle(.borderless)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(
                            isSelected ? ChiffresTheme.vermilion.opacity(0.10) : ChiffresTheme.surfaceSubtle.opacity(0.5),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                        .contentShape(Rectangle())
                        .onTapGesture { selectedAttachmentId = att.id }
                    }
                }
            }
        }
        .padding(14)
        .chiffresCard(cornerRadius: 12)
    }

    private var previewColumn: some View {
        VStack(spacing: 0) {
            if let att = selectedAttachment, let data = appState.package?.readAsset(relativePath: att.relativePath) {
                HStack {
                    Label(
                        att.originalFilename.isEmpty ? URL(fileURLWithPath: att.relativePath).lastPathComponent : att.originalFilename,
                        systemImage: att.isPDF ? "doc.richtext" : "photo"
                    )
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    Spacer()
                    Button { openAttachment(att) } label: {
                        Label("Open in Preview", systemImage: "arrow.up.right.square")
                            .font(.caption)
                    }
                    .buttonStyle(.borderless)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(ChiffresTheme.surface)
                Divider().overlay(ChiffresTheme.hairline)

                if att.isPDF {
                    PDFPreviewView(pdfData: data)
                } else if let img = NSImage(data: data) {
                    ScrollView([.horizontal, .vertical]) {
                        Image(nsImage: img)
                            .resizable()
                            .scaledToFit()
                            .padding(16)
                    }
                    .background(ChiffresTheme.canvas)
                } else {
                    ContentUnavailableView("Preview Unavailable", systemImage: "doc")
                }
            } else {
                ContentUnavailableView(
                    "No Receipt Attached",
                    systemImage: "doc.viewfinder",
                    description: Text("Drop a PDF or image here, scan from iPhone, or click Attach…")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(ChiffresTheme.canvas)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func labeledField<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            content()
        }
    }

    private func calculateForeignAmount() {
        let origAmount = Decimal.parse(originalAmountText)
        guard origAmount > 0 else {
            fxErrorMessage = DailyExchangeRateError.invalidAmount.localizedDescription
            return
        }

        fxCalculationTask?.cancel()
        isCalculatingFX = true
        fxErrorMessage = nil

        let rawCurrency = originalCurrency
        let targetCurrency = accountCurrencyCode
        let txDate = date

        fxCalculationTask = Task {
            do {
                let quote = try await DailyExchangeRateService.shared.fetchDailyRate(
                    from: rawCurrency,
                    to: targetCurrency,
                    on: txDate
                )
                guard !Task.isCancelled else { return }
                originalCurrency = quote.baseCurrency
                amountText = quote.formattedConvertedAmount(origAmount)
                lastFXQuote = quote
                isCalculatingFX = false
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                fxErrorMessage = error.localizedDescription
                isCalculatingFX = false
            }
        }
    }

    private func scheduleAutoSave() {
        guard !isDeleted, isDirty else { return }
        guard canAutoSaveCurrentState else {
            autoSaveTask?.cancel()
            autoSaveTask = nil
            isAutoSaving = false
            return
        }
        isAutoSaving = true
        autoSaveTask?.cancel()
        autoSaveTask = Task {
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                save(newStatus: status, showToast: false)
            }
        }
    }

    private func flushAutoSave() {
        autoSaveTask?.cancel()
        autoSaveTask = nil
        guard !isDeleted else {
            isAutoSaving = false
            return
        }
        if (isAutoSaving || isDirty) && canAutoSaveCurrentState {
            save(newStatus: status, showToast: false)
        } else {
            isAutoSaving = false
        }
    }

    private func save(newStatus: ExpenseStatus, showToast: Bool = true) {
        autoSaveTask?.cancel()
        autoSaveTask = nil
        guard !isDeleted,
              let store = appState.store,
              appState.expenses.contains(where: { $0.id == expense.id })
        else {
            isAutoSaving = false
            return
        }
        if newStatus == .complete && !canMarkReviewed {
            isAutoSaving = false
            return
        }

        let wasPending = lastSavedExpense.needsReview
        var updated = lastSavedExpense
        updated.expenseDate = date
        updated.label = label.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.categoryId = categoryId
        updated.amountCHF = Decimal.parse(amountText).exactString
        let origAmt = Decimal.parse(originalAmountText)
        updated.originalAmount = origAmt > 0 ? origAmt.exactString : nil
        let origCur = originalCurrency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        updated.originalCurrency = origCur.isEmpty ? nil : origCur
        updated.notes = notes
        updated.status = newStatus

        do {
            try store.saveExpense(updated)
            lastSavedExpense = updated
            status = newStatus
            isAutoSaving = false
            appState.reloadAll()
            if wasPending && newStatus == .complete {
                appState.showToast("Marked Reviewed")
                onMarkedReviewed(updated.id)
            } else if showToast {
                appState.showToast(!wasPending && newStatus == .needsReview ? "Moved to Pending" : "Saved changes")
            }
        } catch {
            isAutoSaving = false
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func deleteCurrentExpense() {
        isDeleted = true
        autoSaveTask?.cancel()
        autoSaveTask = nil
        isAutoSaving = false
        fxCalculationTask?.cancel()
        fxCalculationTask = nil
        let id = expense.id
        try? appState.store?.deleteExpense(id: id)
        appState.reloadAll()
        onDeleted(id)
        appState.showToast("Expense removed")
    }

    private func attachFileFromMac() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf, .png, .jpeg, .heic, .tiff]
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            attachReceiptURLs(panel.urls)
        }
    }

    private func handleDroppedAttachmentProviders(_ providers: [NSItemProvider]) -> Bool {
        let fileProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !fileProviders.isEmpty else { return false }

        Task {
            var urls: [URL] = []
            for provider in fileProviders {
                if let url = await loadFileURL(from: provider), Self.isSupportedAttachmentURL(url) {
                    urls.append(url)
                }
            }
            if !urls.isEmpty {
                attachReceiptURLs(urls)
            } else {
                appState.showToast("Only PDF and image files can be attached")
            }
        }
        return true
    }

    private func loadFileURL(from provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                    continuation.resume(returning: url)
                } else if let url = item as? URL {
                    continuation.resume(returning: url)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private static func isSupportedAttachmentURL(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        return type.conforms(to: .pdf) || type.conforms(to: .image)
    }

    private func attachReceiptURLs(_ urls: [URL]) {
        guard let store = appState.store else { return }
        let supportedURLs = urls.filter(Self.isSupportedAttachmentURL)
        guard !supportedURLs.isEmpty else { return }

        let targetExpense = expense
        Task {
            let converted: [(Data, String)] = await Task.detached(priority: .userInitiated) {
                var items: [(Data, String)] = []
                for url in supportedURLs {
                    guard let rawData = try? Data(contentsOf: url) else { continue }
                    let type = UTType(filenameExtension: url.pathExtension)
                    if type?.conforms(to: .pdf) == true {
                        items.append((rawData, url.lastPathComponent))
                    } else if let pdfData = ReceiptPDFAnalyzer.pdfData(fromImageData: rawData) {
                        items.append((pdfData, "\(url.deletingPathExtension().lastPathComponent).pdf"))
                    }
                }
                return items
            }.value

            guard !converted.isEmpty else { return }

            var addedCount = 0
            for (pdfData, filename) in converted {
                if let att = try? store.addAttachment(
                    toExpense: targetExpense,
                    data: pdfData,
                    originalFilename: filename,
                    mimeType: "application/pdf"
                ) {
                    attachments.append(att)
                    selectedAttachmentId = att.id
                    addedCount += 1
                }
            }
            if addedCount > 0 {
                appState.reloadAll()
                appState.showToast(addedCount == 1 ? "Attached receipt PDF" : "Attached \(addedCount) receipt PDFs")
            }
        }
    }

    private func openAttachment(_ att: ExpenseAttachment) {
        guard let pkg = appState.package else { return }
        NSWorkspace.shared.open(pkg.resolve(relativePath: att.relativePath))
    }

    private func deleteAttachment(_ att: ExpenseAttachment) {
        try? appState.store?.deleteExpenseAttachment(id: att.id)
        attachments.removeAll { $0.id == att.id }
        appState.reloadAll()
    }
}

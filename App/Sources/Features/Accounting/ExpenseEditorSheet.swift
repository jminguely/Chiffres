import SwiftUI
import AppKit
import UniformTypeIdentifiers
import ChiffresCore

/// Sheet to review/edit an expense and manage its attached PDF/image receipts on macOS.
struct ExpenseEditorSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    let expense: Expense
    let onSaved: () -> Void

    @State private var date: Date
    @State private var label: String
    @State private var categoryId: String
    @State private var amountText: String
    @State private var originalAmountText: String
    @State private var originalCurrency: String
    @State private var notes: String
    @State private var status: ExpenseStatus
    @State private var attachments: [ExpenseAttachment] = []
    @State private var selectedAttachmentId: String?

    init(expense: Expense, onSaved: @escaping () -> Void) {
        self.expense = expense
        self.onSaved = onSaved
        _date = State(initialValue: expense.expenseDate)
        _label = State(initialValue: expense.label)
        _categoryId = State(initialValue: expense.categoryId)
        _amountText = State(initialValue: expense.amountDecimal > 0 ? expense.amountDecimal.exactString : "")
        _originalAmountText = State(initialValue: expense.originalAmount ?? "")
        _originalCurrency = State(initialValue: expense.originalCurrency ?? "")
        _notes = State(initialValue: expense.notes)
        _status = State(initialValue: expense.status)
    }

    private var selectedAttachment: ExpenseAttachment? {
        attachments.first(where: { $0.id == selectedAttachmentId }) ?? attachments.first
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(expense.needsReview ? "Review Companion Receipt" : "Edit Expense").font(.headline)
                Spacer()
                if status == .needsReview {
                    Label("Needs Review", systemImage: "exclamationmark.circle.fill")
                        .font(.caption.weight(.semibold)).foregroundStyle(.orange)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Color.orange.opacity(0.14), in: Capsule())
                }
            }
            .padding(14)
            Divider()
            HStack(spacing: 0) {
                Form {
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                    TextField("Supplier / Label", text: $label)
                    Picker("Category", selection: $categoryId) {
                        ForEach(appState.expenseCategories.filter { !$0.archived }) { Text($0.name).tag($0.id) }
                    }
                    TextField("Amount (CHF)", text: $amountText)
                    HStack {
                        TextField("Original Amt", text: $originalAmountText)
                        TextField("Currency", text: $originalCurrency).frame(width: 82)
                    }
                    Picker("Status", selection: $status) {
                        Text("Complete (Grand Livre)").tag(ExpenseStatus.complete)
                        Text("Needs Review").tag(ExpenseStatus.needsReview)
                    }
                    TextField("Notes", text: $notes, axis: .vertical).lineLimit(2...4)

                    Section("Receipts (\(attachments.count))") {
                        ForEach(attachments) { att in
                            HStack {
                                Image(systemName: att.isPDF ? "doc.richtext" : "photo").foregroundStyle(.secondary)
                                Text(att.originalFilename.isEmpty ? URL(fileURLWithPath: att.relativePath).lastPathComponent : att.originalFilename)
                                    .lineLimit(1)
                                Spacer()
                                Button("Open") { openAttachment(att) }.buttonStyle(.borderless)
                                Button(role: .destructive) { deleteAttachment(att) } label: { Image(systemName: "trash") }
                                    .buttonStyle(.borderless)
                            }
                            .contentShape(Rectangle())
                            .onTapGesture { selectedAttachmentId = att.id }
                        }
                        Button { attachFileFromMac() } label: {
                            Label("Attach PDF / Image...", systemImage: "paperclip")
                        }
                    }
                }
                .formStyle(.grouped)
                .frame(width: 390)

                Divider()
                previewColumn
            }
            Divider()
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if status == .needsReview {
                    Button("Mark Complete & Save") { status = .complete; save() }
                        .buttonStyle(.borderedProminent)
                        .disabled(label.trimmingCharacters(in: .whitespaces).isEmpty || Decimal.parse(amountText) <= 0)
                } else {
                    Button("Save") { save() }
                        .buttonStyle(.borderedProminent)
                        .disabled(label.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .padding(14)
        }
        .frame(width: 780, height: 560)
        .onAppear {
            attachments = appState.attachments(for: expense.id)
            selectedAttachmentId = attachments.first?.id
        }
    }
}

private extension ExpenseEditorSheet {
    var previewColumn: some View {
        VStack(spacing: 0) {
            if let att = selectedAttachment, let data = appState.package?.readAsset(relativePath: att.relativePath) {
                if att.isPDF {
                    PDFPreviewView(pdfData: data)
                } else if let img = NSImage(data: data) {
                    ScrollView([.horizontal, .vertical]) {
                        Image(nsImage: img).resizable().scaledToFit().padding(12)
                    }
                } else {
                    ContentUnavailableView("Preview Unavailable", systemImage: "doc")
                }
            } else {
                ContentUnavailableView(
                    "No Receipt Attached",
                    systemImage: "doc.viewfinder",
                    description: Text("Attach a PDF or image, or scan from the iOS companion.")
                )
            }
        }
        .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
    }

    func save() {
        guard let store = appState.store else { return }
        var updated = expense
        updated.expenseDate = date
        updated.label = label.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.categoryId = categoryId
        updated.amountCHF = Decimal.parse(amountText).exactString
        let origAmt = Decimal.parse(originalAmountText)
        updated.originalAmount = origAmt > 0 ? origAmt.exactString : nil
        let origCur = originalCurrency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        updated.originalCurrency = origCur.isEmpty ? nil : origCur
        updated.notes = notes
        updated.status = status
        do {
            try store.saveExpense(updated)
            appState.reloadAll()
            onSaved()
            dismiss()
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    func attachFileFromMac() {
        guard let store = appState.store else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf, .png, .jpeg, .heic]
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            for url in panel.urls {
                if let data = try? Data(contentsOf: url) {
                    let isPDF = url.pathExtension.lowercased() == "pdf"
                    let mime = isPDF ? "application/pdf" : "image/jpeg"
                    if let att = try? store.addAttachment(toExpense: expense, data: data, originalFilename: url.lastPathComponent, mimeType: mime) {
                        attachments.append(att)
                        selectedAttachmentId = att.id
                    }
                }
            }
            appState.reloadAll()
        }
    }

    func openAttachment(_ att: ExpenseAttachment) {
        guard let pkg = appState.package else { return }
        NSWorkspace.shared.open(pkg.resolve(relativePath: att.relativePath))
    }

    func deleteAttachment(_ att: ExpenseAttachment) {
        try? appState.store?.deleteExpenseAttachment(id: att.id)
        attachments.removeAll { $0.id == att.id }
        appState.reloadAll()
    }
}

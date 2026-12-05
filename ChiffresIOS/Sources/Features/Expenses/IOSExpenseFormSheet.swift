import SwiftUI
import ChiffresCore

/// Prefilled expense & receipt capture/review form with on-device Swiss QR-bill + Vision OCR extraction.
struct IOSExpenseFormSheet: View {
    @Environment(IOSAppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    let existingExpense: Expense?
    let capturedPayload: CapturedReceiptPayload?

    @State private var date: Date
    @State private var label: String
    @State private var categoryId: String
    @State private var amountCHFText: String
    @State private var originalAmountText: String
    @State private var originalCurrency: String
    @State private var notes: String
    @State private var isAnalyzing: Bool = false
    @State private var extractedFromQR: Bool = false
    @State private var showFullPDFPreview: Bool = false
    @State private var previewPDFData: Data?

    init(existingExpense: Expense? = nil, capturedPayload: CapturedReceiptPayload? = nil) {
        self.existingExpense = existingExpense
        self.capturedPayload = capturedPayload
        _date = State(initialValue: existingExpense?.expenseDate ?? Date())
        _label = State(initialValue: existingExpense?.label ?? "")
        _categoryId = State(initialValue: existingExpense?.categoryId ?? "")
        let amt = existingExpense?.amountDecimal ?? 0
        _amountCHFText = State(initialValue: amt > 0 ? amt.exactString : "")
        _originalAmountText = State(initialValue: existingExpense?.originalAmount ?? "")
        _originalCurrency = State(initialValue: existingExpense?.originalCurrency ?? "")
        _notes = State(initialValue: existingExpense?.notes ?? "")
    }

    private var activeCategories: [ExpenseCategory] { appState.expenseCategories.filter { !$0.archived } }

    var body: some View {
        NavigationStack {
            Form {
                if let pdfData = previewPDFData {
                    Section {
                        ZStack(alignment: .bottomTrailing) {
                            IOSPDFViewer(data: pdfData).frame(height: 200).clipShape(RoundedRectangle(cornerRadius: 10))
                            Button { showFullPDFPreview = true } label: {
                                Label("Full Screen", systemImage: "arrow.up.left.and.arrow.down.right")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .background(.ultraThickMaterial, in: Capsule())
                            }.padding(8)
                        }
                        .listRowInsets(EdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 6))

                        if isAnalyzing {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("Reading Swiss QR-bill & OCR on-device...").font(.caption).foregroundStyle(.secondary)
                            }
                        } else if extractedFromQR {
                            Label("Auto-filled from Swiss QR-bill", systemImage: "qrcode.viewfinder")
                                .font(.caption.weight(.medium)).foregroundStyle(.green)
                        }
                    }
                }

                Section("Expense Details") {
                    TextField("Supplier / Label", text: $label)
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                    Picker("Category", selection: $categoryId) {
                        ForEach(activeCategories) { Text($0.name).tag($0.id) }
                    }
                    HStack {
                        Text("CHF").foregroundStyle(.secondary)
                        TextField("0.00", text: $amountCHFText).keyboardType(.decimalPad)
                    }
                }

                Section {
                    HStack {
                        TextField("Original Amount", text: $originalAmountText).keyboardType(.decimalPad)
                        Divider()
                        TextField("EUR / USD", text: $originalCurrency)
                            .textInputAutocapitalization(.characters).frame(width: 88)
                    }
                } header: {
                    Text("Foreign Currency (Optional)")
                } footer: {
                    if !originalCurrency.trimmingCharacters(in: .whitespaces).isEmpty && Decimal.parse(amountCHFText) <= 0 {
                        Text("Enter the CHF equivalent above to save as complete, or tap Later to review on Mac.")
                    }
                }

                Section("Notes") {
                    TextField("Reference, project, details...", text: $notes, axis: .vertical).lineLimit(2...5)
                }

                if let exp = existingExpense {
                    Section {
                        Button(role: .destructive) { appState.deleteExpense(exp); dismiss() } label: {
                            Label("Delete Expense", systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle(existingExpense == nil ? "New Receipt" : "Edit Expense")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItemGroup(placement: .confirmationAction) {
                    Button("Later") { save(status: .needsReview) }.tint(.orange)
                    Button("Save") { save(status: .complete) }
                        .fontWeight(.semibold)
                        .disabled(label.trimmingCharacters(in: .whitespaces).isEmpty || Decimal.parse(amountCHFText) <= 0)
                }
            }
            .sheet(isPresented: $showFullPDFPreview) {
                NavigationStack {
                    IOSPDFViewer(data: previewPDFData).ignoresSafeArea(edges: .bottom)
                        .navigationTitle("Receipt Preview").navigationBarTitleDisplayMode(.inline)
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showFullPDFPreview = false } } }
                }
            }
            .task { await prepareInitialData() }
        }
    }
}


private extension IOSExpenseFormSheet {
    func prepareInitialData() async {
        if categoryId.isEmpty {
            categoryId = activeCategories.first(where: { $0.id == "cat-other" })?.id
                ?? activeCategories.first?.id ?? "cat-other"
        }
        if let payload = capturedPayload {
            previewPDFData = payload.pdfData
            isAnalyzing = true
            let cats = appState.expenseCategories
            let hist = appState.expenses
            let suggestion = await Task.detached(priority: .userInitiated) {
                ReceiptPDFBuilder.analyzePDF(data: payload.pdfData, categories: cats, historicalExpenses: hist)
            }.value
            isAnalyzing = false
            extractedFromQR = suggestion.fromSwissQR

            if label.isEmpty, let sup = suggestion.supplierLabel { label = sup }
            if let dt = suggestion.date { date = dt }
            if let catId = suggestion.suggestedCategoryId { categoryId = catId }
            if notes.isEmpty, let n = suggestion.notes { notes = n }
            if let amt = suggestion.amount {
                let curr = (suggestion.currency ?? "CHF").uppercased()
                if curr == "CHF" {
                    if amountCHFText.isEmpty { amountCHFText = amt.rounded(scale: 2).exactString }
                } else {
                    originalAmountText = amt.rounded(scale: 2).exactString
                    originalCurrency = curr
                }
            }
        } else if let exp = existingExpense,
                  let firstAtt = appState.attachments(for: exp.id).first,
                  let pkgURL = appState.packageURL {
            let relPath = firstAtt.relativePath
            previewPDFData = await Task.detached(priority: .userInitiated) {
                IOSPackageCoordinator.readFileData(relativePath: relPath, in: pkgURL)
            }.value
        }
    }

    func save(status: ExpenseStatus) {
        let finalLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let amt = Decimal.parse(amountCHFText)
        let origAmt = Decimal.parse(originalAmountText)
        let origCur = originalCurrency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()

        let exp = Expense(
            id: existingExpense?.id ?? UUID().uuidString,
            expenseDate: date,
            label: finalLabel.isEmpty ? "Receipt \(SwissFormat.date(date))" : finalLabel,
            categoryId: categoryId.isEmpty ? (activeCategories.first?.id ?? "cat-other") : categoryId,
            amountCHF: amt,
            notes: notes,
            status: status,
            originalAmount: origAmt > 0 ? origAmt : nil,
            originalCurrency: origCur.isEmpty ? nil : origCur,
            createdAt: existingExpense?.createdAt ?? Date(),
            updatedAt: Date()
        )
        var newAtts: [(Data, String, String)] = []
        if let payload = capturedPayload {
            newAtts.append((payload.pdfData, payload.originalFilename, "application/pdf"))
        }
        appState.saveExpense(exp, newAttachments: newAtts)
        dismiss()
    }
}

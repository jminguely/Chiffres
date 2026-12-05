import SwiftUI
import UIKit
import UniformTypeIdentifiers
import ChiffresCore

struct ShareExtensionView: View {
    let extensionContext: NSExtensionContext?
    let onDismiss: () -> Void
    let onCancel: () -> Void

    @State private var isLoading: Bool = true
    @State private var pdfData: Data?
    @State private var filename: String = "SharedReceipt.pdf"
    @State private var label: String = ""
    @State private var amountText: String = ""
    @State private var date: Date = Date()
    @State private var notes: String = ""
    @State private var originalCurrency: String = "CHF"
    @State private var suggestedCategoryId: String?
    @State private var fromSwissQR: Bool = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView("Preparing receipt...")
                } else if let errorText {
                    ContentUnavailableView("Cannot Import", systemImage: "exclamationmark.triangle", description: Text(errorText))
                } else {
                    Form {
                        Section {
                            HStack(spacing: 10) {
                                Image(systemName: "doc.richtext.fill").foregroundStyle(.tint)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(filename).font(.subheadline.weight(.semibold)).lineLimit(1)
                                    Text(fromSwissQR ? "Swiss QR-bill detected" : "Ready for Chiffres Inbox")
                                        .font(.caption).foregroundStyle(fromSwissQR ? .green : .secondary)
                                }
                            }
                        }

                        Section("Quick Details (Optional)") {
                            TextField("Supplier / Label", text: $label)
                            DatePicker("Date", selection: $date, displayedComponents: .date)
                            HStack {
                                Text(originalCurrency).foregroundStyle(.secondary)
                                TextField("Amount", text: $amountText).keyboardType(.decimalPad)
                            }
                            TextField("Notes", text: $notes)
                        }

                        Section {
                            Button { saveAndDismiss(status: .needsReview) } label: {
                                Label("Save to Needs Review (1-Tap)", systemImage: "tray.and.arrow.down.fill")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
            }
            .navigationTitle("Add to Chiffres")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onCancel) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let hasFields = !label.trimmingCharacters(in: .whitespaces).isEmpty
                            && Decimal.parse(amountText) > 0 && originalCurrency == "CHF"
                        saveAndDismiss(status: hasFields ? .complete : .needsReview)
                    }
                    .fontWeight(.semibold)
                    .disabled(pdfData == nil)
                }
            }
            .task { await extractSharedAttachment() }
        }
    }
}

private extension ShareExtensionView {
    func extractSharedAttachment() async {
        defer { isLoading = false }
        guard let items = extensionContext?.inputItems as? [NSExtensionItem] else {
            errorText = "No shared attachment found."
            return
        }
        for item in items {
            for provider in item.attachments ?? [] {
                if provider.hasItemConformingToTypeIdentifier(UTType.pdf.identifier),
                   let data = await loadData(from: provider, typeIdentifier: UTType.pdf.identifier) {
                    let name = provider.suggestedName.map { $0.hasSuffix(".pdf") ? $0 : "\($0).pdf" } ?? "SharedInvoice.pdf"
                    await populate(pdfData: data, filename: name)
                    return
                }
                if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier),
                   let data = await loadData(from: provider, typeIdentifier: UTType.image.identifier),
                   let img = UIImage(data: data) {
                    let pdf = ReceiptPDFBuilder.pdfData(from: [img], maxDimension: 1400, jpegQuality: 0.72)
                    let name = (provider.suggestedName ?? "SharedPhoto") + ".pdf"
                    await populate(pdfData: pdf, filename: name)
                    return
                }
            }
        }
        errorText = "Unsupported file format. Share a PDF or image."
    }

    func populate(pdfData: Data, filename: String) async {
        self.pdfData = pdfData
        self.filename = filename
        let suggestion = await Task.detached(priority: .userInitiated) {
            ReceiptPDFBuilder.analyzePDF(data: pdfData, categories: ExpenseCategory.defaultCategories())
        }.value
        self.fromSwissQR = suggestion.fromSwissQR
        self.suggestedCategoryId = suggestion.suggestedCategoryId
        if let sup = suggestion.supplierLabel { self.label = sup }
        if let dt = suggestion.date { self.date = dt }
        if let n = suggestion.notes { self.notes = n }
        if let amt = suggestion.amount {
            self.amountText = amt.rounded(scale: 2).exactString
            self.originalCurrency = (suggestion.currency ?? "CHF").uppercased()
        }
    }

    func loadData(from provider: NSItemProvider, typeIdentifier: String) async -> Data? {
        await withCheckedContinuation { cont in
            provider.loadItem(forTypeIdentifier: typeIdentifier, options: nil) { item, _ in
                if let url = item as? URL {
                    cont.resume(returning: try? Data(contentsOf: url))
                } else if let data = item as? Data {
                    cont.resume(returning: data)
                } else if let img = item as? UIImage {
                    cont.resume(returning: img.jpegData(compressionQuality: 0.85))
                } else {
                    cont.resume(returning: nil)
                }
            }
        }
    }

    func saveAndDismiss(status: ExpenseStatus) {
        guard let pdfData else { return }
        let parsedAmt = Decimal.parse(amountText)
        let isCHF = originalCurrency.uppercased() == "CHF"
        let trimmedLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let meta = StagedShareReceipt(
            expenseDate: date,
            label: trimmedLabel.isEmpty ? URL(fileURLWithPath: filename).deletingPathExtension().lastPathComponent : trimmedLabel,
            amountCHF: isCHF ? parsedAmt.exactString : "0",
            originalAmount: (!isCHF && parsedAmt > 0) ? parsedAmt.exactString : nil,
            originalCurrency: (!isCHF && parsedAmt > 0) ? originalCurrency.uppercased() : nil,
            categoryId: suggestedCategoryId,
            notes: notes,
            status: status,
            originalFilename: filename,
            stagedFileName: "",
            mimeType: "application/pdf"
        )
        do {
            try AppGroupStaging.stageReceipt(fileData: pdfData, fileExtension: "pdf", metadata: meta)
            onDismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}


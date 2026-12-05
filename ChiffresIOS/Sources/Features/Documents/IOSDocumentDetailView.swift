import SwiftUI
import ChiffresCore

struct IOSDocumentDetailView: View {
    @Environment(IOSAppState.self) private var appState
    let documentId: String

    @State private var pdfData: Data?
    @State private var shareFileURL: URL?
    @State private var showShareSheet: Bool = false
    @State private var showMarkSentConfirm: Bool = false
    @State private var showLogPaymentSheet: Bool = false

    private var document: BillingDocument? {
        appState.documents.first(where: { $0.id == documentId })
    }

    var body: some View {
        Group {
            if let doc = document {
                VStack(spacing: 0) {
                    // Summary Strip
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(appState.clientName(for: doc.clientId))
                                .font(.subheadline.weight(.semibold))
                            HStack(spacing: 8) {
                                Text("Total: \(SwissFormat.amount(doc.totalDecimal, currency: doc.currencyCode))")
                                if doc.kind == .invoice && doc.balanceDecimal > 0 && doc.balanceDecimal < doc.totalDecimal {
                                    Text("• Balance: \(SwissFormat.amount(doc.balanceDecimal, currency: doc.currencyCode))")
                                        .foregroundStyle(.orange)
                                }
                            }
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        }
                        Spacer()
                        DocumentStatusPill(document: doc)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color(.secondarySystemGroupedBackground))

                    Divider()

                    if let pdfData {
                        IOSPDFViewer(data: pdfData)
                            .ignoresSafeArea(edges: .bottom)
                    } else {
                        ProgressView("Rendering PDF...")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .navigationTitle("\(doc.kind.displayName) \(doc.number)")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        if doc.kind == .invoice && doc.balanceDecimal > 0 && doc.status != .cancelled {
                            Button { showLogPaymentSheet = true } label: {
                                Label("Log Payment", systemImage: "checkmark.circle")
                            }
                        }
                        Button { prepareAndShare(doc) } label: {
                            Label("Share PDF", systemImage: "square.and.arrow.up")
                        }
                    }
                }
                .task(id: doc.updatedAt) {
                    pdfData = appState.resolvedPDFData(for: doc, preferFrozen: true)
                }
                .sheet(isPresented: $showShareSheet) {
                    if let url = shareFileURL {
                        ActivityShareSheet(items: [url]) { completed in
                            showShareSheet = false
                            if completed && doc.status == .draft {
                                showMarkSentConfirm = true
                            }
                        }
                    }
                }
                .confirmationDialog(
                    "Mark \(doc.kind.displayName) \(doc.number) as Sent?",
                    isPresented: $showMarkSentConfirm,
                    titleVisibility: .visible
                ) {
                    Button("Mark as Sent & Lock PDF") {
                        appState.markDocumentSent(doc)
                    }
                    Button("Keep as Draft", role: .cancel) {}
                } message: {
                    Text("This queues a Sent event in inbox/ and freezes the PDF snapshot for your Mac.")
                }
                .sheet(isPresented: $showLogPaymentSheet) {
                    IOSLogPaymentSheet(document: doc).environment(appState)
                }
            } else {
                ContentUnavailableView("Document Not Found", systemImage: "doc.questionmark")
            }
        }
    }

    private func prepareAndShare(_ doc: BillingDocument) {
        if let url = appState.temporaryExportFileURL(for: doc) {
            shareFileURL = url
            showShareSheet = true
        }
    }
}

import SwiftUI
import UIKit

enum CompanionTab: Hashable {
    case dashboard
    case timeLog
    case expenses
    case documents
    case settings
}

struct CapturedReceiptPayload: Identifiable, Hashable {
    let id = UUID()
    let pdfData: Data
    let originalFilename: String
}

struct IOSRootView: View {
    @Environment(IOSAppState.self) private var appState
    @State private var selectedTab: CompanionTab = .dashboard
    @State private var showPackagePicker: Bool = false
    @State private var showQuickScanner: Bool = false
    @State private var showQuickFileImporter: Bool = false
    @State private var showQuickTimeLog: Bool = false
    @State private var pendingDraftCapture: CapturedReceiptPayload?

    var body: some View {
        ZStack(alignment: .bottom) {
            if appState.isConnected {
                TabView(selection: $selectedTab) {
                    Tab("Dashboard", systemImage: "square.grid.2x2", value: CompanionTab.dashboard) {
                        IOSDashboardView(
                            onScanReceipt: { startCameraScan() },
                            onImportPDF: { showQuickFileImporter = true },
                            onLogTime: { showQuickTimeLog = true },
                            onOpenTimeLog: { selectedTab = .timeLog },
                            onOpenNeedsReview: { selectedTab = .expenses },
                            onOpenInvoices: { selectedTab = .documents }
                        )
                    }

                    Tab("Time", systemImage: "clock", value: CompanionTab.timeLog) {
                        IOSTimeLogView()
                    }

                    Tab("Expenses", systemImage: "receipt", value: CompanionTab.expenses) {
                        IOSExpensesView(
                            onScanReceipt: { startCameraScan() },
                            onImportPDF: { showQuickFileImporter = true }
                        )
                    }
                    .badge(appState.needsReviewCount)

                    Tab("Invoices", systemImage: "doc.plaintext", value: CompanionTab.documents) {
                        IOSDocumentsView()
                    }
                    .badge(appState.openInvoicesCount)

                    Tab("Settings", systemImage: "gearshape", value: CompanionTab.settings) {
                        IOSSettingsView(onSwitchPackage: { showPackagePicker = true })
                    }
                }
                .tabViewStyle(.sidebarAdaptable)
            } else {
                IOSOnboardingView(
                    onOpenPackage: { showPackagePicker = true },
                    onCreateLocalDemo: { appState.createAndConnectLocalDemo() }
                )
            }

            if let toast = appState.toastMessage {
                Text(toast)
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.ultraThickMaterial, in: Capsule())
                    .shadow(color: .black.opacity(0.14), radius: 8, y: 3)
                    .padding(.bottom, 22)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .tint(ChiffresTheme.vermilion)
        .animation(.easeInOut(duration: 0.2), value: appState.toastMessage)
        .sheet(isPresented: $showPackagePicker) {
            PackagePickerView(
                onPick: { url in showPackagePicker = false; appState.connectPackage(at: url) },
                onCancel: { showPackagePicker = false }
            )
            .ignoresSafeArea()
        }
        .fullScreenCover(isPresented: $showQuickScanner) {
            DocumentCameraView(
                onScan: { images in
                    showQuickScanner = false
                    guard !images.isEmpty else { return }
                    let filename = "Scan_\(Date.now.formatted(.iso8601.year().month().day())).pdf"
                    Task {
                        let pdfData = await Task.detached(priority: .userInitiated) {
                            ReceiptPDFBuilder.pdfData(from: images)
                        }.value
                        pendingDraftCapture = CapturedReceiptPayload(
                            pdfData: pdfData,
                            originalFilename: filename
                        )
                    }
                },
                onCancel: { showQuickScanner = false }
            )
            .ignoresSafeArea()
        }
        .fileImporter(isPresented: $showQuickFileImporter, allowedContentTypes: [.pdf, .image]) { handleImportedFile($0) }
        .sheet(item: $pendingDraftCapture) { payload in
            IOSExpenseFormSheet(capturedPayload: payload).environment(appState)
        }
        .sheet(isPresented: $showQuickTimeLog) {
            IOSTimeEntryFormSheet().environment(appState)
        }
        .alert("Error", isPresented: Binding(
            get: { appState.errorMessage != nil },
            set: { if !$0 { appState.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { appState.errorMessage = nil }
        } message: {
            Text(appState.errorMessage ?? "")
        }
    }

    private func startCameraScan() {
        if DocumentCameraView.isSupported { showQuickScanner = true }
        else { showQuickFileImporter = true }
    }

    private func handleImportedFile(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let error):
            appState.errorMessage = "Could not import file: \(error.localizedDescription)"
        case .success(let url):
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            guard let rawData = try? Data(contentsOf: url) else {
                appState.errorMessage = "Could not read \(url.lastPathComponent)."
                return
            }

            if url.pathExtension.lowercased() == "pdf" {
                pendingDraftCapture = CapturedReceiptPayload(pdfData: rawData, originalFilename: url.lastPathComponent)
            } else if let img = UIImage(data: rawData) {
                let filename = "\(url.deletingPathExtension().lastPathComponent).pdf"
                Task {
                    let pdfData = await Task.detached(priority: .userInitiated) {
                        ReceiptPDFBuilder.pdfData(from: [img])
                    }.value
                    pendingDraftCapture = CapturedReceiptPayload(pdfData: pdfData, originalFilename: filename)
                }
            } else {
                appState.errorMessage = "Unsupported file format. Please choose a PDF or image."
            }
        }
    }
}

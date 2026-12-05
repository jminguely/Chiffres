import SwiftUI
import ChiffresCore

struct IOSSettingsView: View {
    @Environment(IOSAppState.self) private var appState
    let onSwitchPackage: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section("Connected Package") {
                    LabeledContent("Package", value: appState.packageURL?.lastPathComponent ?? "None")
                    LabeledContent("iCloud Status", value: appState.iCloudStatusLabel)
                    LabeledContent("Queued for Mac", value: "\(appState.pendingInboxEvents.count) event(s)")
                    if let last = appState.lastRefreshedAt {
                        LabeledContent("Last Refreshed", value: last.formatted(date: .omitted, time: .standard))
                    }
                    if let dbMod = appState.databaseModifiedAt {
                        LabeledContent("Database Updated", value: dbMod.formatted(date: .abbreviated, time: .standard))
                    }
                    if let path = appState.packageURL?.path {
                        Text(path)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }

                    Button {
                        Task {
                            await appState.reloadAsync()
                        }
                    } label: {
                        Label("Refresh from iCloud", systemImage: "arrow.clockwise.icloud")
                    }
                    Button(action: onSwitchPackage) {
                        Label("Switch .chiffres Package...", systemImage: "folder")
                    }
                    Button(role: .destructive) { appState.disconnectPackage() } label: {
                        Label("Disconnect Package", systemImage: "eject")
                    }
                }

                Section("Expense Categories (\(appState.expenseCategories.filter { !$0.archived }.count))") {
                    ForEach(appState.expenseCategories.filter { !$0.archived }) { cat in
                        HStack(spacing: 10) {
                            Circle().fill(Color(hex: cat.colorHex)).frame(width: 10, height: 10)
                            Text(cat.name)
                        }
                    }
                }

                Section("About") {
                    LabeledContent("App", value: "Chiffres Companion")
                    Text("All receipts and changes are written atomically to inbox/ and receipts/ inside your .chiffres package in iCloud Drive, and ingested automatically by Chiffres on macOS.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
        }
    }
}

import SwiftUI
import AppKit

@main
struct ChiffresApp: App {
    @State private var appState = AppState()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(appState)
                .frame(minWidth: 1080, minHeight: 700)
                .onOpenURL { url in
                    if url.pathExtension.lowercased() == "chiffres" {
                        appState.openPackage(at: url)
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    appState.ingestCompanionInbox(silentIfEmpty: true)
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    appState.shutdown()
                }
        }
        .defaultSize(width: 1320, height: 840)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About Chiffres") {
                    openWindow(id: "about-chiffres")
                }
            }

            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") {
                    appState.updates.checkForUpdates()
                }
                .disabled(!appState.updates.canCheckForUpdates)
            }

            CommandGroup(replacing: .newItem) {
                Button("New Invoice") {
                    appState.createQuickDocument(kind: .invoice)
                }
                .keyboardShortcut("n", modifiers: .command)

                Button("New Estimate") {
                    appState.createQuickDocument(kind: .estimate)
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])

                Button("New Voucher") {
                    appState.createQuickVoucher()
                }
                .keyboardShortcut("n", modifiers: [.command, .option])

                Divider()

                Button("Import / Sync from GrandTotal...") {
                    appState.showMigrationSheet = true
                }
                .keyboardShortcut("i", modifiers: [.command, .shift])

                Divider()

                Button("Open Package...") {
                    appState.chooseExistingPackage()
                }
                .keyboardShortcut("o", modifiers: .command)

                Button("Create New Package...") {
                    appState.createNewPackage()
                }
            }
        }

        Window("About Chiffres", id: "about-chiffres") {
            AboutChiffresView()
                .environment(appState)
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
    }
}

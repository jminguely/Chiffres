import SwiftUI

@main
struct ChiffresIOSApp: App {
    @State private var appState = IOSAppState()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            IOSRootView()
                .environment(appState)
                .onOpenURL { url in
                    if url.pathExtension.lowercased() == "chiffres" {
                        appState.connectPackage(at: url)
                    }
                }
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .active && appState.isConnected {
                        appState.reload()
                    }
                }
                .task(id: appState.packageURL) {
                    guard appState.isConnected else { return }
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .seconds(30))
                        guard !Task.isCancelled, scenePhase == .active, appState.isConnected else { continue }
                        await appState.reloadAsync()
                    }
                }
        }
    }
}

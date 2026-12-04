import SwiftUI
import AppKit

/// Refined, brief launch splash overlay that fades cleanly into the app once the package finishes loading.
struct LaunchSplashOverlay: View {
    let packageName: String?
    let onDismiss: () -> Void

    @State private var appeared = false

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.regularMaterial)
                .ignoresSafeArea()

            VStack(spacing: 16) {
                Image("AppIconPreview")
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: 108, height: 108)
                    .shadow(color: .black.opacity(0.22), radius: 18, y: 8)
                    .scaleEffect(appeared ? 1.0 : 0.90)
                    .opacity(appeared ? 1.0 : 0.0)

                VStack(spacing: 5) {
                    Text("Chiffres")
                        .font(.system(size: 28, weight: .semibold, design: .default))
                        .tracking(-0.4)

                    Text("Swiss Freelance Administration")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .opacity(appeared ? 1.0 : 0.0)
                .offset(y: appeared ? 0 : 6)

                if let packageName, !packageName.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: "externaldrive.fill")
                            .font(.caption2)
                        Text(packageName)
                            .font(.caption.monospaced())
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Color.primary.opacity(0.06), in: Capsule())
                    .opacity(appeared ? 1.0 : 0.0)
                }
            }
            .padding(32)
        }
        .contentShape(Rectangle())
        .onTapGesture { onDismiss() }
        .onAppear {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) {
                appeared = true
            }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(850))
                onDismiss()
            }
        }
    }
}

/// Custom native macOS "About Chiffres" window.
struct AboutChiffresView: View {
    @Environment(AppState.self) private var appState

    private var versionString: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "Version \(short) (\(build))"
    }

    var body: some View {
        VStack(spacing: 14) {
            Image("AppIconPreview")
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: 96, height: 96)
                .shadow(color: .black.opacity(0.2), radius: 12, y: 6)

            VStack(spacing: 4) {
                Text("Chiffres")
                    .font(.title.weight(.bold))
                Text(versionString)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Text("Native macOS invoicing, estimates, vouchers, time log, and Swiss cash-basis Grand Livre.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 280)

            Button("Check for Updates…") {
                appState.updates.checkForUpdates()
            }
            .controlSize(.small)
            .disabled(!appState.updates.canCheckForUpdates)

            if let url = appState.packageURL {
                Divider()
                    .padding(.vertical, 2)
                HStack(spacing: 6) {
                    Image(systemName: "externaldrive.badge.checkmark")
                        .foregroundStyle(.secondary)
                    Text(url.lastPathComponent)
                        .font(.caption.monospaced())
                        .lineLimit(1)
                    Button("Reveal") {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                    .controlSize(.mini)
                }
            }

            Text("Copyright © 2026 Julien Minguely")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .padding(.top, 4)
        }
        .padding(24)
        .frame(width: 340)
        .fixedSize()
    }
}

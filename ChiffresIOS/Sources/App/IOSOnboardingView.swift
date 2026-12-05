import SwiftUI

struct IOSOnboardingView: View {
    let onOpenPackage: () -> Void
    let onCreateLocalDemo: () -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Spacer()
                Image(systemName: "doc.text.viewfinder")
                    .font(.system(size: 56, weight: .light))
                    .foregroundStyle(.tint)
                    .padding(22)
                    .background(.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 24, style: .continuous))

                VStack(spacing: 8) {
                    Text("Chiffres Companion")
                        .font(.largeTitle.weight(.bold))
                    Text("Open your portable .chiffres package from iCloud Drive to scan receipts, log expenses, and share invoices on the go.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                }

                VStack(spacing: 12) {
                    Button(action: onOpenPackage) {
                        Label("Open .chiffres Package", systemImage: "icloud.and.arrow.down")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                    Button(action: onCreateLocalDemo) {
                        Label("Try with Local Demo Package", systemImage: "sparkles")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }
                .frame(maxWidth: 360)
                .padding(.horizontal, 24)

                Spacer()
                Text("Local-first • Read-only SQLite + conflict-free inbox/")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .padding(.bottom, 12)
            }
            .navigationBarHidden(true)
        }
    }
}

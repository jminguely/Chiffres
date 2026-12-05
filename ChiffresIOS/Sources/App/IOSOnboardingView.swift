import SwiftUI

struct IOSOnboardingView: View {
    let onOpenPackage: () -> Void
    let onCreateLocalDemo: () -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: 28) {
                Spacer()

                ChiffresBrandMark(size: 88)
                    .shadow(color: .black.opacity(0.18), radius: 16, y: 8)

                VStack(spacing: 10) {
                    Text("Chiffres")
                        .font(.largeTitle.weight(.bold))
                        .tracking(-0.4)
                    Text("Open your portable .chiffres package from iCloud Drive to scan receipts, log time, and track invoices.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                }

                VStack(spacing: 12) {
                    Button(action: onOpenPackage) {
                        Label("Open .chiffres Package", systemImage: "icloud.and.arrow.down")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 52)
                            .background(ChiffresTheme.vermilion, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Button(action: onCreateLocalDemo) {
                        Label("Try with Local Demo", systemImage: "sparkles")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 48)
                            .chiffresSurface(cornerRadius: 14)
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: 360)
                .padding(.horizontal, 24)

                Spacer()

                Text("Local-first • Swiss freelance administration")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .padding(.bottom, 16)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(ChiffresTheme.canvas)
            .navigationBarHidden(true)
        }
    }
}

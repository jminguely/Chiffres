import SwiftUI
import ChiffresCore

struct ContentView: View {
    @Environment(AppState.self) private var appState
    @State private var showLaunchSplash = true

    var body: some View {
        @Bindable var state = appState

        NavigationSplitView {
            List(selection: $state.selectedSection) {
                Section("Overview") {
                    sidebarRow(.dashboard)
                }

                Section("Billing") {
                    sidebarRow(.estimates, badge: appState.estimatesBadgeCount > 0 ? "\(appState.estimatesBadgeCount)" : nil)
                    sidebarRow(.invoices, badge: appState.invoicesBadgeCount > 0 ? "\(appState.invoicesBadgeCount)" : nil)
                    sidebarRow(.recurring, badge: appState.recurringDueBadgeCount > 0 ? "\(appState.recurringDueBadgeCount)" : nil)
                    sidebarRow(.vouchers, badge: appState.activeVouchersBadgeCount > 0 ? "\(appState.activeVouchersBadgeCount)" : nil)
                    sidebarRow(.timeLog, badge: appState.unbilledHoursBadge)
                }

                Section("Business") {
                    sidebarRow(.clients)
                    sidebarRow(
                        .expenses,
                        badge: appState.needsReviewExpensesCount > 0 ? "\(appState.needsReviewExpensesCount)" : nil,
                        badgeTint: appState.needsReviewExpensesCount > 0 ? ChiffresTheme.warning : nil
                    )
                    sidebarRow(.grandLivre)
                    sidebarRow(.layouts)
                    sidebarRow(.catalog)
                }

                Section("System") {
                    sidebarRow(.settings)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 205, ideal: 228, max: 265)
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 0) {
                    Divider()
                    if let version = appState.updates.stagedVersion {
                        Button {
                            appState.updates.restartToUpdate()
                        } label: {
                            Label("Restart to Update to \(version)", systemImage: "arrow.down.circle.fill")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .padding(.horizontal, 12)
                        .padding(.top, 10)
                        .help("A new version is downloaded. It also installs automatically when you quit Chiffres.")
                    }
                    HStack(spacing: 8) {
                        Image(systemName: "externaldrive.fill")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(appState.packageURL?.lastPathComponent ?? "No Package")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer()
                        Button {
                            appState.showMigrationSheet = true
                        } label: {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.caption)
                        }
                        .buttonStyle(.borderless)
                        .help("Import / Sync from GrandTotal")
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }
            }
        } detail: {
            ZStack(alignment: .bottomTrailing) {
                Group {
                    switch appState.selectedSection {
                    case .dashboard:
                        DashboardView()
                    case .estimates:
                        DocumentsListView(kind: .estimate)
                    case .invoices:
                        DocumentsListView(kind: .invoice)
                    case .recurring:
                        RecurringTemplatesView()
                    case .vouchers:
                        VouchersView()
                    case .timeLog:
                        TimeLogView()
                    case .clients:
                        ClientsAndProjectsView()
                    case .expenses:
                        ExpensesWorkspaceView()
                    case .grandLivre:
                        GrandLivreView()
                    case .layouts:
                        LayoutEditorView()
                    case .catalog:
                        CatalogView()
                    case .settings:
                        SettingsView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if let toast = appState.toastMessage {
                    Text(toast)
                        .font(.callout.weight(.medium))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.ultraThickMaterial, in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
                        .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
                        .padding(18)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeInOut(duration: 0.2), value: appState.toastMessage)
        }
        .tint(ChiffresTheme.vermilion)
        .sheet(isPresented: $state.showMigrationSheet) {
            GrandTotalMigrationSheet()
                .environment(appState)
        }
        .alert("Package Lock Warning", isPresented: $state.showForeignLockAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(appState.foreignLockMessage)
        }
        .alert("Error", isPresented: Binding(
            get: { appState.errorAlertMessage != nil },
            set: { if !$0 { appState.errorAlertMessage = nil } }
        )) {
            Button("OK", role: .cancel) { appState.errorAlertMessage = nil }
        } message: {
            Text(appState.errorAlertMessage ?? "")
        }
        .overlay {
            if showLaunchSplash {
                LaunchSplashOverlay(packageName: appState.packageURL?.lastPathComponent) {
                    withAnimation(.easeOut(duration: 0.28)) {
                        showLaunchSplash = false
                    }
                }
                .transition(.opacity)
                .zIndex(99)
            }
        }
    }

    private func sidebarRow(_ section: SidebarSection, badge: String? = nil, badgeTint: Color? = nil) -> some View {
        HStack {
            Label(section.title, systemImage: section.systemImage)
            Spacer()
            if let badge {
                Text(badge)
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(badgeTint ?? .primary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background((badgeTint ?? Color.secondary).opacity(0.18), in: Capsule())
            }
        }
        .tag(section)
    }
}

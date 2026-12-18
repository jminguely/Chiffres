import SwiftUI
import ChiffresCore

struct ContentView: View {
    @Environment(AppState.self) private var appState
    @State private var showLaunchSplash = true
    @State private var sidebarCollapsed = false

    var body: some View {
        @Bindable var state = appState

        HStack(spacing: 0) {
            if !sidebarCollapsed {
                navigationRail
                    .transition(.move(edge: .leading).combined(with: .opacity))
            } else {
                collapsedRailStrip
                    .transition(.opacity)
            }

            Rectangle()
                .fill(ChiffresTheme.hairline)
                .frame(width: 1)
                .ignoresSafeArea()

            // Detail Workspace
            ZStack(alignment: .bottomTrailing) {
                Group {
                    switch appState.selectedSection {
                    case .dashboard:
                        DashboardView()
                    case .revenue:
                        RevenueView()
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
                .background(ChiffresTheme.canvas)

                if let toast = appState.toastMessage {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(ChiffresTheme.vermilion)
                            .frame(width: 6, height: 6)
                        Text(toast)
                            .font(.callout.weight(.medium))
                            .foregroundStyle(ChiffresTheme.inkPrimary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(ChiffresTheme.surface, in: Capsule())
                    .overlay(Capsule().strokeBorder(ChiffresTheme.hairline, lineWidth: 1))
                    .shadow(color: .black.opacity(0.14), radius: 12, y: 4)
                    .padding(18)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.2), value: appState.toastMessage)
        }
        .background(ChiffresTheme.canvas)
        .tint(ChiffresTheme.controlTint)
        .groupBoxStyle(.chiffres)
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

    // MARK: - Collapsed Rail Strip

    private var collapsedRailStrip: some View {
        VStack(spacing: 12) {
            ChiffresBrandMark(size: 20)
                .padding(.top, 12)

            Button {
                withAnimation(.easeOut(duration: 0.18)) {
                    sidebarCollapsed = false
                }
            } label: {
                Image(systemName: "sidebar.left")
                    .font(.caption)
            }
            .buttonStyle(.chiffresGhost)
            .help("Expand Navigation Sidebar")

            Spacer()
        }
        .frame(width: 44)
        .background(ChiffresTheme.rail)
    }

    // MARK: - Custom Branded Monochrome Navigation Rail

    private var navigationRail: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Brand Header
            HStack(spacing: 9) {
                ChiffresBrandMark(size: 22)
                Text("Chiffres")
                    .font(.system(size: 14, weight: .semibold))
                    .tracking(-0.2)
                    .foregroundStyle(ChiffresTheme.inkPrimary)
                Spacer()
                Button {
                    withAnimation(.easeOut(duration: 0.18)) {
                        sidebarCollapsed = true
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.caption)
                }
                .buttonStyle(.chiffresGhost)
                .help("Collapse Sidebar")
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 10)

            Rectangle()
                .fill(ChiffresTheme.hairline)
                .frame(height: 1)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    railSection("Overview") {
                        railRow(.dashboard)
                        railRow(.revenue)
                    }

                    railSection("Billing") {
                        railRow(.estimates, badge: appState.estimatesBadgeCount > 0 ? "\(appState.estimatesBadgeCount)" : nil)
                        railRow(.invoices, badge: appState.invoicesBadgeCount > 0 ? "\(appState.invoicesBadgeCount)" : nil)
                        railRow(.recurring, badge: appState.recurringDueBadgeCount > 0 ? "\(appState.recurringDueBadgeCount)" : nil)
                        railRow(.vouchers, badge: appState.activeVouchersBadgeCount > 0 ? "\(appState.activeVouchersBadgeCount)" : nil)
                        railRow(.timeLog, badge: appState.unbilledHoursBadge)
                    }

                    railSection("Business") {
                        railRow(.clients)
                        railRow(
                            .expenses,
                            badge: appState.needsReviewExpensesCount > 0 ? "\(appState.needsReviewExpensesCount)" : nil,
                            badgeAlert: appState.needsReviewExpensesCount > 0
                        )
                        railRow(.grandLivre)
                        railRow(.layouts)
                        railRow(.catalog)
                    }

                    railSection("System") {
                        railRow(.settings)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 14)
            }

            // Bottom Package & Update Footer
            VStack(alignment: .leading, spacing: 0) {
                Rectangle()
                    .fill(ChiffresTheme.hairline)
                    .frame(height: 1)

                if let version = appState.updates.stagedVersion {
                    Button {
                        appState.updates.restartToUpdate()
                    } label: {
                        Label("Restart to Update \(version)", systemImage: "arrow.down.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.chiffresPrimaryCompact)
                    .padding(.horizontal, 12)
                    .padding(.top, 10)
                    .help("A new version is downloaded. It also installs automatically when you quit Chiffres.")
                }

                HStack(spacing: 8) {
                    Image(systemName: "externaldrive.fill")
                        .font(.caption2)
                        .foregroundStyle(ChiffresTheme.inkTertiary)
                    Text(appState.packageURL?.lastPathComponent ?? "No Package")
                        .font(.caption2.monospaced())
                        .foregroundStyle(ChiffresTheme.inkSecondary)
                        .lineLimit(1)
                    Spacer()
                    Button {
                        appState.showMigrationSheet = true
                    } label: {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.caption)
                    }
                    .buttonStyle(.chiffresGhost)
                    .help("Import / Sync from GrandTotal")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
            }
        }
        .frame(width: 224)
        .background(ChiffresTheme.rail)
    }

    private func railSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(0.4)
                .textCase(.uppercase)
                .foregroundStyle(ChiffresTheme.inkTertiary)
                .padding(.horizontal, 10)
                .padding(.bottom, 4)
            content()
        }
    }

    private func railRow(_ section: SidebarSection, badge: String? = nil, badgeAlert: Bool = false) -> some View {
        NavigationRailRow(
            title: section.title,
            systemImage: section.systemImage,
            isSelected: appState.selectedSection == section,
            badge: badge,
            badgeAlert: badgeAlert
        ) {
            appState.selectedSection = section
        }
    }
}

private struct NavigationRailRow: View {
    let title: String
    let systemImage: String
    let isSelected: Bool
    let badge: String?
    let badgeAlert: Bool
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? ChiffresTheme.inkPrimary : ChiffresTheme.inkSecondary)
                    .frame(width: 17, alignment: .center)

                Text(title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? ChiffresTheme.inkPrimary : ChiffresTheme.inkSecondary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if let badge {
                    Text(badge)
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(badgeAlert ? ChiffresTheme.warning : ChiffresTheme.inkSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(
                            (badgeAlert ? ChiffresTheme.warning.opacity(0.14) : ChiffresTheme.surfaceSubtle),
                            in: Capsule()
                        )
                }

                if isSelected {
                    Circle()
                        .fill(ChiffresTheme.vermilion)
                        .frame(width: 6, height: 6)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(rowBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(isSelected ? ChiffresTheme.hairline : Color.clear, lineWidth: 1)
            )
            .shadow(
                color: (isSelected && colorScheme == .light) ? Color.black.opacity(0.04) : Color.clear,
                radius: 3,
                y: 1
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }

    private var rowBackground: Color {
        if isSelected {
            return ChiffresTheme.selection
        }
        if isHovered {
            return ChiffresTheme.surfaceSubtle.opacity(0.75)
        }
        return .clear
    }
}

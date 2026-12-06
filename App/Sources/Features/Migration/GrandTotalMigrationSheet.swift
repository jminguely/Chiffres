import SwiftUI
import AppKit
import ChiffresCore
import ChiffresMigration

struct GrandTotalMigrationSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var bundleURL: URL?
    @State private var isAnalyzing = false
    @State private var isApplying = false
    @State private var preview: MigrationDryRunPreview?
    @State private var selectedKinds: Set<MigrationEntityKind> = Set(MigrationEntityKind.allCases)
    @State private var forceUpdateUnchanged = false
    @State private var overwriteIds: Set<String> = []
    @State private var applyReport: MigrationApplyReport?
    @State private var localError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Import / Sync from GrandTotal")
                        .font(.title2.weight(.semibold))
                    Text("Idempotent migration from a .grandtotal database — safe to re-run during your side-by-side transition.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Close") { dismiss() }
            }

            // Source selector
            GroupBox("GrandTotal Database (.grandtotal)") {
                HStack {
                    Text(bundleURL?.path ?? "No .grandtotal database selected")
                        .font(.callout.monospaced())
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(bundleURL == nil ? .secondary : .primary)
                    Spacer()
                    Button("Choose .grandtotal...") { chooseBundle() }
                    Button("Analyze Changes") { runPreview() }
                        .buttonStyle(.chiffresPrimary)
                        .disabled(bundleURL == nil || isAnalyzing)
                }
                .padding(6)
            }

            if let localError {
                Label(localError, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .font(.callout)
            }

            if isAnalyzing {
                ProgressView("Replaying GrandTotal event logs...")
                    .frame(maxWidth: .infinity, minHeight: 160)
            } else if let report = applyReport {
                reportView(report)
            } else if let preview {
                previewView(preview)
            } else {
                ContentUnavailableView(
                    "Ready to Inspect GrandTotal",
                    systemImage: "arrow.triangle.2.circlepath.doc.on.clipboard",
                    description: Text("Click 'Analyze Changes' for a dry-run preview before anything is written to your Chiffres package.")
                )
                .frame(maxWidth: .infinity, minHeight: 220)
            }
        }
        .padding(20)
        .frame(width: 680, height: 610)
        .onAppear {
            let defaultGT = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Documents/Work/GT.grandtotal")
            if FileManager.default.fileExists(atPath: defaultGT.path) {
                bundleURL = defaultGT
            }
        }
    }

    @ViewBuilder
    private func previewView(_ preview: MigrationDryRunPreview) -> some View {
        let totals = preview.totals(for: selectedKinds)
        let visibleConflicts = preview.conflicts.filter { selectedKinds.contains($0.kind) }
        let selectedOverwrites = overwriteIds.filter { id in visibleConflicts.contains(where: { $0.id == id }) }
        let hasWorkToApply =
            !selectedKinds.isEmpty && (
                totals.new > 0 ||
                totals.updates > 0 ||
                !selectedOverwrites.isEmpty ||
                (forceUpdateUnchanged && totals.unchanged > 0) ||
                selectedKinds.contains(.profileAndSettings)
            )

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    KPICardView(title: "New Records", value: "\(totals.new)", icon: "plus.circle", tint: ChiffresTheme.positive)
                    KPICardView(title: "Safe Updates", value: "\(totals.updates)", icon: "arrow.triangle.2.circlepath", tint: ChiffresTheme.inkPrimary)
                    KPICardView(title: "Unchanged", value: "\(totals.unchanged)", icon: "checkmark.circle", tint: ChiffresTheme.inkSecondary)
                    KPICardView(
                        title: "Conflicts",
                        value: "\(totals.conflicts)",
                        icon: "exclamationmark.triangle",
                        tint: totals.conflicts == 0 ? ChiffresTheme.inkSecondary : ChiffresTheme.warning,
                        emphasizeAccent: totals.conflicts > 0
                    )
                }

                GroupBox {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Choose What to Migrate")
                                .font(.callout.weight(.semibold))
                            Spacer()
                            Button("Select All") { selectedKinds = Set(MigrationEntityKind.allCases) }
                                .buttonStyle(.chiffresGhost)
                                .controlSize(.small)
                            Button("Clients Only") { selectedKinds = [.clients] }
                                .buttonStyle(.chiffresGhost)
                                .controlSize(.small)
                            Button("None") { selectedKinds = [] }
                                .buttonStyle(.chiffresGhost)
                                .controlSize(.small)
                        }

                        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                            GridRow {
                                Text("Entity").fontWeight(.semibold)
                                Text("New").fontWeight(.semibold)
                                Text("Update").fontWeight(.semibold)
                                Text("Unchanged").fontWeight(.semibold)
                                Text("Skipped").fontWeight(.semibold)
                            }
                            Divider()
                            selectableCountRow(.clients, preview.clients)
                            selectableCountRow(.projects, preview.projects)
                            selectableCountRow(.catalogItems, preview.catalogItems)
                            selectableCountRow(.estimates, preview.estimates)
                            selectableCountRow(.invoices, preview.invoices)
                            selectableCountRow(.payments, preview.payments)
                            selectableCountRow(.followUpsAndLogs, preview.historicalFollowUps)
                        }
                        .font(.callout.monospacedDigit())

                        Divider()

                        HStack(spacing: 12) {
                            Toggle(isOn: kindBinding(.profileAndSettings)) {
                                Text("Profile, Currencies & Brand Assets")
                                    .font(.callout)
                            }
                            .toggleStyle(.checkbox)

                            Spacer()

                            HStack(spacing: 10) {
                                Label(preview.hasLogoAsset ? "Logo" : "No logo", systemImage: preview.hasLogoAsset ? "checkmark.seal.fill" : "minus.circle")
                                    .foregroundStyle(preview.hasLogoAsset ? ChiffresTheme.positive : ChiffresTheme.inkTertiary)
                                Label(preview.hasSignatureAsset ? "Signature" : "No signature", systemImage: preview.hasSignatureAsset ? "checkmark.seal.fill" : "minus.circle")
                                    .foregroundStyle(preview.hasSignatureAsset ? ChiffresTheme.positive : ChiffresTheme.inkTertiary)
                            }
                            .font(.caption)
                        }

                        Toggle("Re-import unchanged records for checked entities (still skips locally modified conflicts)", isOn: $forceUpdateUnchanged)
                            .toggleStyle(.checkbox)
                            .font(.caption)
                            .foregroundStyle(ChiffresTheme.inkSecondary)
                    }
                    .padding(6)
                }

                if !visibleConflicts.isEmpty {
                    GroupBox("Locally Modified Conflicts (skipped by default — check to overwrite from GrandTotal)") {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(visibleConflicts) { conflict in
                                Toggle(isOn: Binding(
                                    get: { overwriteIds.contains(conflict.id) },
                                    set: { checked in
                                        if checked { overwriteIds.insert(conflict.id) } else { overwriteIds.remove(conflict.id) }
                                    }
                                )) {
                                    Text("[\(conflict.entityKind)] \(conflict.displayTitle) — \(conflict.reason)")
                                        .font(.caption)
                                }
                            }
                        }
                        .padding(6)
                    }
                }
            }
        }

        HStack {
            Text("\(selectedKinds.count) of \(MigrationEntityKind.allCases.count) categories selected")
                .font(.caption)
                .foregroundStyle(ChiffresTheme.inkSecondary)
            Spacer()
            if isApplying {
                ProgressView().controlSize(.small)
                Text("Importing...").font(.callout)
            }
            Button("Apply Migration") { runApply() }
                .buttonStyle(.chiffresPrimary)
                .disabled(isApplying || !hasWorkToApply)
        }
    }

    private func kindBinding(_ kind: MigrationEntityKind) -> Binding<Bool> {
        Binding(
            get: { selectedKinds.contains(kind) },
            set: { checked in
                if checked { selectedKinds.insert(kind) } else { selectedKinds.remove(kind) }
            }
        )
    }

    private func selectableCountRow(_ kind: MigrationEntityKind, _ counts: MigrationEntityCounts) -> some View {
        let isIncluded = selectedKinds.contains(kind)
        return GridRow {
            Toggle(kind.displayName, isOn: kindBinding(kind))
                .toggleStyle(.checkbox)
            Text("\(counts.toInsert)")
                .foregroundStyle(isIncluded && counts.toInsert > 0 ? ChiffresTheme.positive : ChiffresTheme.inkTertiary)
            Text("\(counts.toUpdate)")
                .foregroundStyle(isIncluded && counts.toUpdate > 0 ? ChiffresTheme.inkPrimary : ChiffresTheme.inkTertiary)
            Text("\(counts.unchanged)")
                .foregroundStyle(ChiffresTheme.inkTertiary)
            Text("\(counts.skippedLocallyModified)")
                .foregroundStyle(isIncluded && counts.skippedLocallyModified > 0 ? ChiffresTheme.warning : ChiffresTheme.inkTertiary)
        }
        .opacity(isIncluded ? 1.0 : 0.45)
    }

    @ViewBuilder
    private func reportView(_ report: MigrationApplyReport) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Label("Migration Completed Successfully", systemImage: "checkmark.circle.fill")
                    .font(.headline)
                    .foregroundStyle(.green)

                GroupBox("Summary") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("• Clients: +\(report.insertedClients) new, \(report.updatedClients) updated")
                        Text("• Projects: +\(report.insertedProjects) new, \(report.updatedProjects) updated")
                        Text("• Estimates: +\(report.insertedEstimates) new, \(report.updatedEstimates) updated")
                        Text("• Invoices: +\(report.insertedInvoices) new, \(report.updatedInvoices) updated")
                        Text("• Payments: +\(report.insertedPayments) new, \(report.updatedPayments) updated")
                        Text("• Original Frozen PDFs archived: \(report.importedFrozenPDFs)")
                        Text("• Next numbering sequences: Estimate \(SwissFormat.documentNumber(report.nextEstimateNumber)), Invoice \(SwissFormat.documentNumber(report.nextInvoiceNumber))")
                        if report.skippedConflicts > 0 {
                            Text("• Preserved \(report.skippedConflicts) locally modified item(s)").foregroundStyle(.orange)
                        }
                    }
                    .font(.callout)
                    .padding(6)
                }

                if !report.totalDiscrepancies.isEmpty {
                    GroupBox("Total Validation Notices (\(report.totalDiscrepancies.count))") {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(report.totalDiscrepancies.prefix(20)) { d in
                                Text("\(d.documentKind.displayName) \(d.documentNumber): GT=\(SwissFormat.amount(d.expectedGT)) vs Chiffres=\(SwissFormat.amount(d.computedChiffres))")
                                    .font(.caption.monospacedDigit())
                            }
                        }
                        .padding(6)
                    }
                }
            }
        }

        HStack {
            Spacer()
            Button("Done") { dismiss() }
                .buttonStyle(.chiffresPrimary)
        }
    }

    private func chooseBundle() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = "Select your GT.grandtotal file"
        if panel.runModal() == .OK, let url = panel.url {
            bundleURL = url
            preview = nil
            applyReport = nil
            localError = nil
        }
    }

    private func runPreview() {
        guard let url = bundleURL, let store = appState.store else { return }
        isAnalyzing = true
        localError = nil
        applyReport = nil
        Task.detached {
            do {
                let res = try GrandTotalMigrator.preview(from: url, store: store)
                await MainActor.run {
                    self.preview = res
                    self.isAnalyzing = false
                }
            } catch {
                await MainActor.run {
                    self.localError = error.localizedDescription
                    self.isAnalyzing = false
                }
            }
        }
    }

    private func runApply() {
        guard let url = bundleURL, let store = appState.store else { return }
        let pkg = appState.package
        let overwrites = overwriteIds
        let kinds = selectedKinds
        let forceUnchanged = forceUpdateUnchanged
        isApplying = true
        localError = nil
        Task.detached {
            do {
                let report = try GrandTotalMigrator.apply(
                    from: url,
                    package: pkg,
                    store: store,
                    overwriteExternalIds: overwrites,
                    includedKinds: kinds,
                    forceUpdateUnchanged: forceUnchanged
                )
                await MainActor.run {
                    self.applyReport = report
                    self.isApplying = false
                    appState.reloadAll()
                    appState.showToast("GrandTotal sync finished")
                }
            } catch {
                await MainActor.run {
                    self.localError = error.localizedDescription
                    self.isApplying = false
                }
            }
        }
    }
}

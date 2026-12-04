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
                        .buttonStyle(.borderedProminent)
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
        .frame(width: 660, height: 560)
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
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    KPICardView(title: "New Records", value: "\(preview.totalNew)", icon: "plus.circle", tint: .green)
                    KPICardView(title: "Safe Updates", value: "\(preview.totalUpdates)", icon: "arrow.triangle.2.circlepath", tint: .blue)
                    KPICardView(title: "Unchanged", value: "\(preview.totalUnchanged)", icon: "checkmark.circle", tint: .secondary)
                    KPICardView(title: "Conflicts", value: "\(preview.conflicts.count)", icon: "exclamationmark.triangle", tint: preview.conflicts.isEmpty ? .secondary : .orange)
                }

                GroupBox("Breakdown") {
                    Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                        GridRow {
                            Text("Entity").fontWeight(.semibold)
                            Text("New").fontWeight(.semibold)
                            Text("Update").fontWeight(.semibold)
                            Text("Unchanged").fontWeight(.semibold)
                            Text("Skipped").fontWeight(.semibold)
                        }
                        Divider()
                        countRow("Clients", preview.clients)
                        countRow("Projects", preview.projects)
                        countRow("Catalog Items", preview.catalogItems)
                        countRow("Estimates", preview.estimates)
                        countRow("Invoices", preview.invoices)
                        countRow("Payments", preview.payments)
                        countRow("Archived Reminders", preview.historicalFollowUps)
                    }
                    .font(.callout.monospacedDigit())
                    .padding(6)
                }

                HStack(spacing: 16) {
                    Label(preview.hasLogoAsset ? "Vector Logo detected" : "No logo found", systemImage: preview.hasLogoAsset ? "checkmark.seal.fill" : "minus.circle")
                        .foregroundStyle(preview.hasLogoAsset ? .green : .secondary)
                    Label(preview.hasSignatureAsset ? "Vector Signature detected" : "No signature found", systemImage: preview.hasSignatureAsset ? "checkmark.seal.fill" : "minus.circle")
                        .foregroundStyle(preview.hasSignatureAsset ? .green : .secondary)
                }
                .font(.caption)

                if !preview.conflicts.isEmpty {
                    GroupBox("Locally Modified Conflicts (skipped by default — check to overwrite from GrandTotal)") {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(preview.conflicts) { conflict in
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
            Spacer()
            if isApplying {
                ProgressView().controlSize(.small)
                Text("Importing...").font(.callout)
            }
            Button("Apply Migration") { runApply() }
                .buttonStyle(.borderedProminent)
                .disabled(isApplying || (preview.totalNew == 0 && preview.totalUpdates == 0 && overwriteIds.isEmpty))
        }
    }

    private func countRow(_ label: String, _ counts: MigrationEntityCounts) -> some View {
        GridRow {
            Text(label)
            Text("\(counts.toInsert)").foregroundStyle(counts.toInsert > 0 ? .green : .secondary)
            Text("\(counts.toUpdate)").foregroundStyle(counts.toUpdate > 0 ? .blue : .secondary)
            Text("\(counts.unchanged)").foregroundStyle(.secondary)
            Text("\(counts.skippedLocallyModified)").foregroundStyle(counts.skippedLocallyModified > 0 ? .orange : .secondary)
        }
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
                .buttonStyle(.borderedProminent)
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
        isApplying = true
        localError = nil
        Task.detached {
            do {
                let report = try GrandTotalMigrator.apply(
                    from: url,
                    package: pkg,
                    store: store,
                    overwriteExternalIds: overwrites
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

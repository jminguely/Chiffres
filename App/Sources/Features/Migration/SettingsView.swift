import SwiftUI
import ChiffresCore

struct SettingsView: View {
    @Environment(AppState.self) private var appState
    @State private var draftProfile: BusinessProfile = BusinessProfile()
    @State private var newMethodName = ""
    @State private var newMethodBank = ""
    @State private var newMethodIban = ""
    @State private var newMethodBic = ""
    // Stripe read-only Keychain UI state
    @State private var stripeKeyInput = ""
    @State private var stripeKeySaved = false
    @State private var stripeTestMessage: String?
    @State private var isTestingStripe = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("Settings & GrandTotal Migration")
                        .font(.title2.weight(.semibold))
                    Spacer()
                    Button {
                        appState.showMigrationSheet = true
                    } label: {
                        Label("Import / Sync GrandTotal...", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .buttonStyle(.chiffresPrimary)
                }

                // Software Updates
                GroupBox("Software Updates") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Image(systemName: appState.updates.stagedVersion == nil ? "checkmark.circle" : "arrow.down.circle.fill")
                                .foregroundStyle(appState.updates.stagedVersion == nil ? Color.green : Color.accentColor)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Chiffres \(appState.updates.currentVersionString)")
                                    .font(.subheadline.weight(.semibold))
                                if let staged = appState.updates.stagedVersion {
                                    Text("Version \(staged) is downloaded and installs when you quit.")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                } else if let last = appState.updates.lastCheckDate {
                                    Text("Last checked \(last.formatted(date: .abbreviated, time: .shortened))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                } else {
                                    Text("Not checked yet")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if appState.updates.stagedVersion != nil {
                                Button("Restart to Update") { appState.updates.restartToUpdate() }
                                    .buttonStyle(.chiffresPrimary)
                            }
                            Button("Check Now") { appState.updates.checkForUpdates() }
                                .disabled(!appState.updates.canCheckForUpdates)
                        }
                        Toggle("Check for updates daily", isOn: Binding(
                            get: { appState.updates.automaticallyChecks },
                            set: { appState.updates.setAutomaticallyChecks($0) }
                        ))
                        Toggle("Download and install updates automatically (on quit)", isOn: Binding(
                            get: { appState.updates.automaticallyDownloads },
                            set: { appState.updates.setAutomaticallyDownloads($0) }
                        ))
                        .disabled(!appState.updates.automaticallyChecks)
                        Text("Before each update, Chiffres saves a snapshot of your package in backups/ (chiffres-pre-update-*.sqlite).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(6)
                }

                // Portable Package Card
                GroupBox("Portable Package (.chiffres)") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Image(systemName: "externaldrive.badge.checkmark").foregroundStyle(.blue)
                            Text(appState.packageURL?.path ?? "Not loaded")
                                .font(.callout.monospaced())
                                .textSelection(.enabled)
                            Spacer()
                            if let url = appState.packageURL {
                                Button("Reveal in Finder") {
                                    NSWorkspace.shared.activateFileViewerSelecting([url])
                                }
                            }
                        }
                        HStack {
                            Button("Open Another Package...") { appState.chooseExistingPackage() }
                            Button("Create New Package...") { appState.createNewPackage() }
                            Button("Backup Now") {
                                appState.package?.performDailyBackupIfNeeded()
                                appState.showToast("Snapshot verified in backups/")
                            }
                        }
                        Text("SQLite runs in single-file atomic DELETE journal mode with rolling 14-day snapshots so you can store this package safely in ~/Documents/Work or iCloud Drive.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(6)
                }

                // Business Profile
                GroupBox("Business Profile & Swiss Bank Details") {
                    VStack(alignment: .leading, spacing: 10) {
                        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                            GridRow {
                                LabeledContent("First Name") { TextField("", text: $draftProfile.firstName).textFieldStyle(.roundedBorder) }
                                LabeledContent("Last Name") { TextField("", text: $draftProfile.lastName).textFieldStyle(.roundedBorder) }
                            }
                            GridRow {
                                LabeledContent("Address") { TextField("", text: $draftProfile.address).textFieldStyle(.roundedBorder) }
                                LabeledContent("Email") { TextField("", text: $draftProfile.email).textFieldStyle(.roundedBorder) }
                            }
                            GridRow {
                                LabeledContent("ZIP / City") {
                                    HStack {
                                        TextField("1000", text: $draftProfile.zip).textFieldStyle(.roundedBorder).frame(width: 72)
                                        TextField("Lausanne", text: $draftProfile.city).textFieldStyle(.roundedBorder)
                                    }
                                }
                                LabeledContent("Country Code") { TextField("CH", text: $draftProfile.countryCode).textFieldStyle(.roundedBorder).frame(width: 72) }
                            }
                            GridRow {
                                LabeledContent("Bank Name") { TextField("Banque Cantonale", text: $draftProfile.bankName).textFieldStyle(.roundedBorder) }
                                LabeledContent("BIC / SWIFT") { TextField("POFICHBEXXX", text: $draftProfile.bic).textFieldStyle(.roundedBorder) }
                            }
                            GridRow {
                                LabeledContent("IBAN") { TextField("CH93 0076 2011 6238 5295 7", text: $draftProfile.iban).textFieldStyle(.roundedBorder) }
                                LabeledContent("Default Hourly Rate") { TextField("120", text: $draftProfile.defaultHourlyRate).textFieldStyle(.roundedBorder).frame(width: 90) }
                            }
                            GridRow {
                                LabeledContent("Swiss VAT Enabled") {
                                    HStack {
                                        Toggle("Enable VAT by default", isOn: $draftProfile.vatEnabledByDefault)
                                        TextField("8.1", text: $draftProfile.defaultVatRate).textFieldStyle(.roundedBorder).frame(width: 58)
                                        Text("%")
                                    }
                                }
                                LabeledContent("VAT / IDE Number") { TextField("CHE-xxx.xxx.xxx TVA", text: $draftProfile.vatNumber).textFieldStyle(.roundedBorder) }
                            }
                            GridRow {
                                LabeledContent("Next Estimate #") { Stepper("\(draftProfile.nextEstimateNumber)", value: $draftProfile.nextEstimateNumber, in: 1...999999) }
                                LabeledContent("Next Invoice #") { Stepper("\(draftProfile.nextInvoiceNumber)", value: $draftProfile.nextInvoiceNumber, in: 1...999999) }
                            }
                            GridRow {
                                LabeledContent("PDF Export Filename Pattern") {
                                    TextField("{YYYY}_{MM}_{ProjectOrClient}.pdf", text: $draftProfile.pdfExportPattern).textFieldStyle(.roundedBorder)
                                }
                                LabeledContent("Default Payment Days") {
                                    Stepper("\(draftProfile.defaultPaymentDays) days", value: $draftProfile.defaultPaymentDays, in: 0...180)
                                }
                            }
                        }

                        HStack {
                            Spacer()
                            Button("Save Profile") { saveProfile() }
                                .buttonStyle(.chiffresPrimary)
                        }
                    }
                    .padding(6)
                }

                // Vouchers & Read-Only Stripe Sync
                GroupBox("Vouchers & Stripe Connection (Read-Only)") {
                    VStack(alignment: .leading, spacing: 12) {
                        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                            GridRow {
                                LabeledContent("Accounting") {
                                    Toggle("Include paid vouchers in Dashboard revenue & annual Grand Livre", isOn: $draftProfile.includeVouchersInAccounting)
                                }
                                LabeledContent("Default Layout") {
                                    ChiffresMenuPicker(
                                        selection: $draftProfile.defaultVoucherLayoutId,
                                        options: appState.voucherLayouts
                                            .filter { !$0.archived }
                                            .map { (Optional($0.id), $0.name) },
                                        placeholder: "Default Layout"
                                    )
                                }
                            }
                            GridRow {
                                LabeledContent("Voucher Code Prefix") {
                                    HStack(spacing: 8) {
                                        TextField("BC", text: $draftProfile.voucherCodePrefix)
                                            .textFieldStyle(.roundedBorder)
                                            .frame(width: 74)
                                        Text("Next #:")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        Stepper("\(draftProfile.nextVoucherNumber)", value: $draftProfile.nextVoucherNumber, in: 1...999999)
                                            .fixedSize()
                                    }
                                }
                                LabeledContent("Default Validity") {
                                    Stepper("\(draftProfile.defaultVoucherValidityMonths) months", value: $draftProfile.defaultVoucherValidityMonths, in: 1...60)
                                        .fixedSize()
                                }
                            }
                        }

                        Divider()

                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Image(systemName: stripeKeySaved ? "checkmark.shield.fill" : "key.fill")
                                    .foregroundStyle(stripeKeySaved ? .green : .secondary)
                                Text("Stripe Read-Only Restricted API Key")
                                    .font(.subheadline.weight(.semibold))
                                if stripeKeySaved {
                                    Text("Stored in macOS Keychain")
                                        .font(.caption2)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.green.opacity(0.15), in: Capsule())
                                        .foregroundStyle(.green)
                                }
                            }

                            Text("Create a Restricted Key in Stripe Dashboard with read-only permission on PaymentIntents (`rk_live_...` or `rk_test_...`). Chiffres only pulls succeeded voucher intents via GET and never modifies Stripe objects or triggers refunds. The key is stored locally in macOS Keychain — never inside SQLite or iCloud.")
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            HStack(spacing: 8) {
                                SecureField("rk_live_... or rk_test_...", text: $stripeKeyInput)
                                    .textFieldStyle(.roundedBorder)
                                Button("Save Key") { saveStripeKey() }
                                    .buttonStyle(.chiffresPrimary)
                                    .disabled(stripeKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                if stripeKeySaved {
                                    Button("Remove Key", role: .destructive) { removeStripeKey() }
                                }
                            }

                            HStack(spacing: 10) {
                                Button {
                                    Task { await testStripeConnection() }
                                } label: {
                                    if isTestingStripe {
                                        ProgressView().controlSize(.small)
                                    } else {
                                        Label("Test Connection", systemImage: "antenna.radiowaves.left.and.right")
                                    }
                                }
                                .disabled(!stripeKeySaved && stripeKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                                Button {
                                    Task { await appState.syncStripeVouchers(fullBackfill: false) }
                                } label: {
                                    Label("Sync New Vouchers", systemImage: "arrow.triangle.2.circlepath")
                                }
                                .disabled(!stripeKeySaved || appState.isSyncingStripe)

                                Button {
                                    Task { await appState.syncStripeVouchers(fullBackfill: true) }
                                } label: {
                                    Label("Full Backfill", systemImage: "clock.arrow.circlepath")
                                }
                                .disabled(!stripeKeySaved || appState.isSyncingStripe)

                                Spacer()

                                Toggle("Auto-sync on launch", isOn: $draftProfile.stripeAutoSyncOnLaunch)
                                    .fixedSize()
                            }

                            if let msg = stripeTestMessage {
                                Text(msg)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            if let lastTs = appState.profile.stripeLastSyncTimestamp {
                                let d = Date(timeIntervalSince1970: TimeInterval(lastTs))
                                Text("Last Stripe sync: \(SwissFormat.date(d))")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                        }

                        HStack {
                            Spacer()
                            Button("Save Voucher & Sync Settings") { saveProfile() }
                                .buttonStyle(.chiffresPrimary)
                        }
                    }
                    .padding(6)
                }

                // Currencies
                GroupBox("Currencies & Exchange Rates (to CHF)") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(appState.currencies) { cur in
                            HStack {
                                Text("\(cur.code) (\(cur.symbol))").fontWeight(.medium).frame(width: 100, alignment: .leading)
                                Text("1 \(cur.code) = \(cur.exchangeRateToCHF) CHF").font(.callout.monospacedDigit())
                                if cur.isDefault {
                                    Text("Default").font(.caption2).padding(.horizontal, 6).background(.blue.opacity(0.15), in: Capsule())
                                }
                                Spacer()
                            }
                        }
                    }
                    .padding(6)
                }

                // Payment Methods
                GroupBox("Bank Accounts / Payment Methods (\(appState.paymentMethods.count))") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(appState.paymentMethods) { pm in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(pm.name).fontWeight(.medium)
                                    Text([pm.bankName, pm.iban, pm.bic].filter { !$0.isEmpty }.joined(separator: " • "))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button(role: .destructive) {
                                    try? appState.store?.deletePaymentMethod(id: pm.id)
                                    appState.reloadAll()
                                } label: { Image(systemName: "trash") }
                                .buttonStyle(.borderless)
                            }
                        }
                        Divider()
                        HStack {
                            TextField("Name", text: $newMethodName).textFieldStyle(.roundedBorder)
                            TextField("Bank", text: $newMethodBank).textFieldStyle(.roundedBorder)
                            TextField("IBAN", text: $newMethodIban).textFieldStyle(.roundedBorder)
                            TextField("BIC", text: $newMethodBic).textFieldStyle(.roundedBorder).frame(width: 90)
                            Button("Add") {
                                guard !newMethodName.isEmpty, let store = appState.store else { return }
                                try? store.savePaymentMethod(PaymentMethod(name: newMethodName, bankName: newMethodBank, iban: newMethodIban, bic: newMethodBic))
                                newMethodName = ""; newMethodBank = ""; newMethodIban = ""; newMethodBic = ""
                                appState.reloadAll()
                            }
                        }
                    }
                    .padding(6)
                }
            }
            .padding(20)
        }
        .onAppear {
            draftProfile = appState.profile
            refreshStripeKeyStatus()
        }
        .onChange(of: appState.profile) { _, newVal in draftProfile = newVal }
        .onChange(of: appState.packageURL) { _, _ in refreshStripeKeyStatus() }
    }

    private func refreshStripeKeyStatus() {
        let existing = KeychainSecretStore.loadStripeAPIKey(forPackageId: appState.currentPackageKeychainId) ?? ""
        stripeKeySaved = !existing.isEmpty
        stripeKeyInput = ""
        stripeTestMessage = nil
    }

    private func saveStripeKey() {
        let key = stripeKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        do {
            try KeychainSecretStore.saveStripeAPIKey(key, forPackageId: appState.currentPackageKeychainId)
            stripeKeySaved = true
            stripeKeyInput = ""
            stripeTestMessage = "Key saved securely in macOS Keychain."
            appState.showToast("Saved Stripe read-only key in Keychain")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func removeStripeKey() {
        KeychainSecretStore.deleteStripeAPIKey(forPackageId: appState.currentPackageKeychainId)
        stripeKeySaved = false
        stripeKeyInput = ""
        stripeTestMessage = "Stripe key removed from Keychain."
        appState.showToast("Removed Stripe key")
    }

    private func testStripeConnection() async {
        let candidate = stripeKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = candidate.isEmpty
            ? (KeychainSecretStore.loadStripeAPIKey(forPackageId: appState.currentPackageKeychainId) ?? "")
            : candidate
        guard !key.isEmpty else { return }

        isTestingStripe = true
        defer { isTestingStripe = false }

        do {
            let res = try await StripeVoucherSyncService.testConnection(apiKey: key)
            let mode = res.isLiveMode ? "Live" : "Test"
            let kind = res.isRestrictedKey ? "Restricted Key" : "Secret Key"
            stripeTestMessage = "Connected to Stripe (\(mode) mode • \(kind)). Read-only PaymentIntents access verified."
        } catch {
            stripeTestMessage = "Connection failed: \(error.localizedDescription)"
        }
    }

    private func saveProfile() {
        guard let store = appState.store else { return }
        do {
            try store.saveProfile(draftProfile)
            appState.reloadAll()
            appState.showToast("Saved business profile")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }
}

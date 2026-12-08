import Foundation
import GRDB
import ChiffresCore

// MARK: - Migration Preview & Report Models

public enum MigrationEntityKind: String, CaseIterable, Identifiable, Sendable, Hashable {
    case profileAndSettings
    case clients
    case projects
    case catalogItems
    case estimates
    case invoices
    case payments
    case followUpsAndLogs

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .profileAndSettings: return "Profile, Currencies & Assets"
        case .clients: return "Clients"
        case .projects: return "Projects"
        case .catalogItems: return "Catalog Items"
        case .estimates: return "Estimates"
        case .invoices: return "Invoices"
        case .payments: return "Payments"
        case .followUpsAndLogs: return "Archived Reminders & Logs"
        }
    }
}

public struct MigrationConflictItem: Identifiable, Sendable, Hashable {
    public let id: String // externalId (e.g. "Invoice/UUID")
    public let entityKind: String
    public let kind: MigrationEntityKind
    public let displayTitle: String
    public let reason: String

    public init(id: String, entityKind: String, kind: MigrationEntityKind = .clients, displayTitle: String, reason: String) {
        self.id = id
        self.entityKind = entityKind
        self.kind = kind
        self.displayTitle = displayTitle
        self.reason = reason
    }
}

public struct MigrationEntityCounts: Sendable, Hashable {
    public var toInsert: Int = 0
    public var toUpdate: Int = 0
    public var unchanged: Int = 0
    public var skippedLocallyModified: Int = 0
}

public struct MigrationDryRunPreview: Sendable {
    public let sourceURL: URL
    public let clients: MigrationEntityCounts
    public let projects: MigrationEntityCounts
    public let catalogItems: MigrationEntityCounts
    public let estimates: MigrationEntityCounts
    public let invoices: MigrationEntityCounts
    public let payments: MigrationEntityCounts
    public let historicalFollowUps: MigrationEntityCounts
    public let conflicts: [MigrationConflictItem]
    public let hasLogoAsset: Bool
    public let hasSignatureAsset: Bool

    public var totalNew: Int {
        clients.toInsert + projects.toInsert + catalogItems.toInsert + estimates.toInsert + invoices.toInsert + payments.toInsert + historicalFollowUps.toInsert
    }

    public var totalUpdates: Int {
        clients.toUpdate + projects.toUpdate + catalogItems.toUpdate + estimates.toUpdate + invoices.toUpdate + payments.toUpdate + historicalFollowUps.toUpdate
    }

    public var totalUnchanged: Int {
        clients.unchanged + projects.unchanged + catalogItems.unchanged + estimates.unchanged + invoices.unchanged + payments.unchanged + historicalFollowUps.unchanged
    }

    public func counts(for kind: MigrationEntityKind) -> MigrationEntityCounts {
        switch kind {
        case .clients: return clients
        case .projects: return projects
        case .catalogItems: return catalogItems
        case .estimates: return estimates
        case .invoices: return invoices
        case .payments: return payments
        case .followUpsAndLogs: return historicalFollowUps
        case .profileAndSettings: return MigrationEntityCounts()
        }
    }

    public func totals(for selected: Set<MigrationEntityKind>) -> (new: Int, updates: Int, unchanged: Int, conflicts: Int) {
        let kinds: [MigrationEntityKind] = [.clients, .projects, .catalogItems, .estimates, .invoices, .payments, .followUpsAndLogs]
        var n = 0, u = 0, un = 0
        for k in kinds where selected.contains(k) {
            let c = counts(for: k)
            n += c.toInsert
            u += c.toUpdate
            un += c.unchanged
        }
        let conf = conflicts.filter { selected.contains($0.kind) }.count
        return (n, u, un, conf)
    }
}

public struct MigrationValidationDiscrepancy: Identifiable, Sendable {
    public let id: String
    public let documentKind: DocumentKind
    public let documentNumber: String
    public let expectedGT: Decimal
    public let computedChiffres: Decimal
}

public struct MigrationApplyReport: Sendable {
    public let insertedClients: Int
    public let updatedClients: Int
    public let insertedProjects: Int
    public let updatedProjects: Int
    public let insertedEstimates: Int
    public let updatedEstimates: Int
    public let insertedInvoices: Int
    public let updatedInvoices: Int
    public let insertedPayments: Int
    public let updatedPayments: Int
    public let importedFrozenPDFs: Int
    public let extractedLogo: Bool
    public let extractedSignature: Bool
    public let skippedConflicts: Int
    public let totalDiscrepancies: [MigrationValidationDiscrepancy]
    public let nextEstimateNumber: Int
    public let nextInvoiceNumber: Int
}

// MARK: - Idempotent GrandTotal Migrator

public enum GrandTotalMigrator {
    private static let sourceTag = "grandtotal"

    /// Inspects a `.grandtotal` package against the current Chiffres database without writing anything.
    public static func preview(from bundleURL: URL, store: ChiffresStore) throws -> MigrationDryRunPreview {
        let snapshot = try GrandTotalReplayer.loadSnapshot(from: bundleURL)
        let assets = GrandTotalReplayer.extractLayoutAssets(snapshot: snapshot)

        return try store.database.dbQueue.read { db in
            var clientCounts = MigrationEntityCounts()
            var projectCounts = MigrationEntityCounts()
            var catalogCounts = MigrationEntityCounts()
            var estimateCounts = MigrationEntityCounts()
            var invoiceCounts = MigrationEntityCounts()
            var paymentCounts = MigrationEntityCounts()
            var followUpCounts = MigrationEntityCounts()
            var conflicts: [MigrationConflictItem] = []

            let existingClients = Dictionary(uniqueKeysWithValues: try Client.fetchAll(db).compactMap { c in c.externalId.map { ($0, c) } })
            let existingProjects = Dictionary(uniqueKeysWithValues: try Project.fetchAll(db).compactMap { p in p.externalId.map { ($0, p) } })
            let existingCatalog = Dictionary(uniqueKeysWithValues: try CatalogItem.fetchAll(db).compactMap { c in c.externalId.map { ($0, c) } })
            let existingDocs = Dictionary(uniqueKeysWithValues: try Document.fetchAll(db).compactMap { d in d.externalId.map { ($0, d) } })
            let existingPayments = Dictionary(uniqueKeysWithValues: try Payment.fetchAll(db).compactMap { p in p.externalId.map { ($0, p) } })
            let existingFollowUps = Set(try HistoricalFollowUp.fetchAll(db).compactMap(\.externalId))

            for e in snapshot.all("Client") {
                let hash = clientContentHash(entity: e)
                if let cur = existingClients[e.refKey] {
                    if cur.externalHash == hash {
                        clientCounts.unchanged += 1
                    } else if cur.locallyModified {
                        clientCounts.skippedLocallyModified += 1
                        conflicts.append(MigrationConflictItem(id: e.refKey, entityKind: "Client", kind: .clients, displayTitle: cur.displayName, reason: "Modified in both GrandTotal and Chiffres"))
                    } else {
                        clientCounts.toUpdate += 1
                    }
                } else {
                    clientCounts.toInsert += 1
                }
            }

            for e in snapshot.all("Project") {
                if let cur = existingProjects[e.refKey] {
                    if cur.externalHash == e.contentHash {
                        projectCounts.unchanged += 1
                    } else if cur.locallyModified {
                        projectCounts.skippedLocallyModified += 1
                        conflicts.append(MigrationConflictItem(id: e.refKey, entityKind: "Project", kind: .projects, displayTitle: cur.name, reason: "Modified in both GrandTotal and Chiffres"))
                    } else {
                        projectCounts.toUpdate += 1
                    }
                } else {
                    projectCounts.toInsert += 1
                }
            }

            for e in snapshot.all("CatalogItem") {
                if let cur = existingCatalog[e.refKey] {
                    if cur.externalHash == e.contentHash { catalogCounts.unchanged += 1 }
                    else if cur.locallyModified { catalogCounts.skippedLocallyModified += 1 }
                    else { catalogCounts.toUpdate += 1 }
                } else {
                    catalogCounts.toInsert += 1
                }
            }

            for e in snapshot.all("Estimate") {
                let hash = compositeDocumentHash(entity: e, snapshot: snapshot)
                if let cur = existingDocs[e.refKey] {
                    if cur.externalHash == hash {
                        estimateCounts.unchanged += 1
                    } else if cur.locallyModified {
                        estimateCounts.skippedLocallyModified += 1
                        conflicts.append(MigrationConflictItem(id: e.refKey, entityKind: "Estimate", kind: .estimates, displayTitle: "Estimate \(cur.number)", reason: "Modified in both GrandTotal and Chiffres"))
                    } else {
                        estimateCounts.toUpdate += 1
                    }
                } else {
                    estimateCounts.toInsert += 1
                }
            }

            for e in snapshot.all("Invoice") {
                let hash = compositeDocumentHash(entity: e, snapshot: snapshot)
                if let cur = existingDocs[e.refKey] {
                    if cur.externalHash == hash {
                        invoiceCounts.unchanged += 1
                    } else if cur.locallyModified {
                        invoiceCounts.skippedLocallyModified += 1
                        conflicts.append(MigrationConflictItem(id: e.refKey, entityKind: "Invoice", kind: .invoices, displayTitle: "Invoice \(cur.number)", reason: "Modified in both GrandTotal and Chiffres"))
                    } else {
                        invoiceCounts.toUpdate += 1
                    }
                } else {
                    invoiceCounts.toInsert += 1
                }
            }

            for e in snapshot.all("Payment") {
                if let cur = existingPayments[e.refKey] {
                    if cur.externalHash == e.contentHash { paymentCounts.unchanged += 1 }
                    else if cur.locallyModified { paymentCounts.skippedLocallyModified += 1 }
                    else { paymentCounts.toUpdate += 1 }
                } else {
                    paymentCounts.toInsert += 1
                }
            }

            for e in snapshot.all("FollowUp") {
                if existingFollowUps.contains(e.refKey) { followUpCounts.unchanged += 1 }
                else { followUpCounts.toInsert += 1 }
            }

            return MigrationDryRunPreview(
                sourceURL: bundleURL,
                clients: clientCounts,
                projects: projectCounts,
                catalogItems: catalogCounts,
                estimates: estimateCounts,
                invoices: invoiceCounts,
                payments: paymentCounts,
                historicalFollowUps: followUpCounts,
                conflicts: conflicts,
                hasLogoAsset: assets.logoPDF != nil,
                hasSignatureAsset: assets.signaturePDF != nil
            )
        }
    }

    /// Runs an idempotent full or selective import / sync from `GT.grandtotal` into the target package & store.
    public static func apply(
        from bundleURL: URL,
        package: ChiffresPackage?,
        store: ChiffresStore,
        overwriteExternalIds: Set<String> = [],
        includedKinds: Set<MigrationEntityKind> = Set(MigrationEntityKind.allCases),
        forceUpdateUnchanged: Bool = false
    ) throws -> MigrationApplyReport {
        let snapshot = try GrandTotalReplayer.loadSnapshot(from: bundleURL)

        var extractedLogo = false
        var extractedSignature = false
        var logoRelPath: String? = nil
        var signatureRelPath: String? = nil

        if includedKinds.contains(.profileAndSettings), let package {
            let assets = GrandTotalReplayer.extractLayoutAssets(snapshot: snapshot)
            if let logo = assets.logoPDF {
                logoRelPath = try package.writeAsset(data: logo, relativePath: "assets/logo.pdf")
                extractedLogo = true
            }
            if let sig = assets.signaturePDF {
                signatureRelPath = try package.writeAsset(data: sig, relativePath: "assets/signature.pdf")
                extractedSignature = true
            }
        }

        var currencyByRef: [String: (code: String, symbol: String, rate: Decimal, isDefault: Bool)] = [:]
        for c in snapshot.all("Currency") {
            let code = (c.string("name") ?? "CHF").uppercased()
            let sym = c.string("symbol") ?? code
            let rate = c.decimal("rate") > 0 ? c.decimal("rate") : 1
            currencyByRef[c.refKey] = (code, sym, rate, c.bool("isDefault"))
        }

        let clientGroupByRef: [String: String] = Dictionary(uniqueKeysWithValues: snapshot.all("ClientGroup").map {
            ($0.refKey, $0.string("name") ?? "National")
        })

        let languageByRef: [String: DocumentLanguage] = Dictionary(uniqueKeysWithValues: snapshot.all("Language").compactMap { lang in
            let code = (lang.string("languageCode") ?? lang.string("code") ?? lang.string("name") ?? "").lowercased()
            let mapped: DocumentLanguage
            if code.hasPrefix("en") || code.contains("english") || code.contains("anglais") {
                mapped = .en
            } else if code.hasPrefix("de") || code.contains("deutsch") || code.contains("allemand") || code.contains("german") {
                mapped = .de
            } else if code.hasPrefix("fr") || code.contains("fran") || code.contains("french") {
                mapped = .fr
            } else {
                return nil
            }
            return (lang.refKey, mapped)
        })

        let customValuesByRef: [String: String] = Dictionary(uniqueKeysWithValues: snapshot.all("CustomValue").map {
            ($0.refKey, $0.string("value") ?? "")
        })

        var insertedClients = 0, updatedClients = 0
        var insertedProjects = 0, updatedProjects = 0
        var insertedEstimates = 0, updatedEstimates = 0
        var insertedInvoices = 0, updatedInvoices = 0
        var insertedPayments = 0, updatedPayments = 0
        var importedFrozenPDFs = 0
        var skippedConflicts = 0
        var discrepancies: [MigrationValidationDiscrepancy] = []
        var nextEstNum = 1
        var nextInvNum = 1

        try store.database.dbQueue.write { db in
            // 1. Currencies
            if includedKinds.contains(.profileAndSettings) {
                for (ref, info) in currencyByRef {
                    let rec = CurrencyRecord(
                        code: info.code,
                        symbol: info.symbol,
                        exchangeRateToCHF: info.rate,
                        isDefault: info.isDefault,
                        externalId: ref
                    )
                    try rec.save(db)
                }
            }

            // 2. Layouts lookup by GT externalId + real DB IDs (for FK safety)
            let existingLayouts = try LayoutTemplate.fetchAll(db)
            let validLayoutIds = Set(existingLayouts.map(\.id))
            var layoutIdByGTRef: [String: String] = [:]
            for l in existingLayouts {
                if let ext = l.externalId { layoutIdByGTRef[ext] = l.id }
            }
            if includedKinds.contains(.profileAndSettings), logoRelPath != nil || signatureRelPath != nil {
                for var layout in existingLayouts {
                    var cfg = layout.config
                    if let logoRelPath { cfg.logoAssetRelPath = logoRelPath }
                    if let signatureRelPath { cfg.signatureAssetRelPath = signatureRelPath }
                    layout.config = cfg
                    try layout.save(db)
                }
            }

            // 3. Profile & Payment Methods
            let gtProfile = snapshot.all("Profile").first
            var bankName = "BCF - Banque Cantonale de Fribourg"
            if let gtProfile, let cvRef = gtProfile.firstRef("customValues"), let cv = customValuesByRef[cvRef], !cv.isEmpty {
                bankName = cv
            }

            let existingPMs = try PaymentMethod.fetchAll(db)
            var validPaymentMethodIds = Set(existingPMs.map(\.id))
            var pmByExt = Dictionary(uniqueKeysWithValues: existingPMs.compactMap { pm in pm.externalId.map { ($0, pm) } })
            var paymentMethodIdByGTRef: [String: String] = pmByExt.mapValues(\.id)

            if includedKinds.contains(.profileAndSettings) {
                for pt in snapshot.all("PaymentType") {
                    let name = pt.string("name") ?? "Default"
                    if pt.string("type") == "GTEstimate" { continue }
                    let existing = pmByExt[pt.refKey]
                    let note = GrandTotalReplayer.extractPaymentTypeNote(entity: pt) ?? ""
                    let pm = PaymentMethod(
                        id: existing?.id ?? UUID().uuidString,
                        name: name,
                        bankName: name == "BCF" ? bankName : (note.isEmpty ? name : note),
                        iban: name == "BCF" ? (gtProfile?.string("iban") ?? "") : "",
                        bic: name == "BCF" ? (gtProfile?.string("bic") ?? "") : "",
                        instructions: note,
                        isDefault: pt.bool("isDefault"),
                        externalId: pt.refKey
                    )
                    try pm.save(db)
                    paymentMethodIdByGTRef[pt.refKey] = pm.id
                    validPaymentMethodIds.insert(pm.id)
                    pmByExt[pt.refKey] = pm
                }

                if let p = gtProfile {
                    var profile = try BusinessProfile.fetchOne(db) ?? BusinessProfile()
                    if profile.firstName.isEmpty || profile.externalId == p.refKey {
                        profile.firstName = p.string("firstName") ?? profile.firstName
                        profile.lastName = p.string("lastName") ?? profile.lastName
                        profile.organization = p.string("organization") ?? profile.organization
                        profile.address = normalizeMultilineText(p.string("address")) ?? profile.address
                        profile.zip = p.string("zip") ?? profile.zip
                        profile.city = p.string("city") ?? profile.city
                        profile.state = p.string("state") ?? profile.state
                        let rawCC = (p.string("countryCode") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        profile.countryCode = rawCC.isEmpty ? "CH" : rawCC
                        profile.email = p.string("email") ?? profile.email
                        if let phone = normalizedPhone(p), !phone.isEmpty {
                            profile.phone = phone
                        }
                        if let web = (p.string("website") ?? p.string("url"))?.trimmingCharacters(in: .whitespacesAndNewlines), !web.isEmpty {
                            profile.website = web
                        }
                        profile.iban = p.string("iban") ?? profile.iban
                        profile.bic = p.string("bic") ?? profile.bic
                        profile.bankName = bankName
                        if let estRef = p.firstRef("estimateLayout"), let lid = layoutIdByGTRef[estRef], validLayoutIds.contains(lid) {
                            profile.defaultEstimateLayoutId = lid
                        }
                        if let invRef = p.firstRef("layout"), let lid = layoutIdByGTRef[invRef], validLayoutIds.contains(lid) {
                            profile.defaultInvoiceLayoutId = lid
                        }
                        profile.externalId = p.refKey
                    }
                    if let logoRelPath { profile.logoAssetRelPath = logoRelPath }
                    if let signatureRelPath { profile.signatureAssetRelPath = signatureRelPath }
                    try profile.save(db)
                }
            }

            // 4. Clients
            let allExistingClients = try Client.fetchAll(db)
            var validClientIds = Set(allExistingClients.map(\.id))
            let existingClients = Dictionary(uniqueKeysWithValues: allExistingClients.compactMap { c in c.externalId.map { ($0, c) } })
            var clientIdByGTRef: [String: String] = existingClients.mapValues(\.id)

            if includedKinds.contains(.clients) {
                for e in snapshot.all("Client") {
                    let hash = clientContentHash(entity: e)
                    if let cur = existingClients[e.refKey] {
                        if cur.externalHash == hash && !forceUpdateUnchanged { continue }
                        if cur.locallyModified && !overwriteExternalIds.contains(e.refKey) {
                            skippedConflicts += 1
                            continue
                        }
                        updatedClients += 1
                    } else {
                        insertedClients += 1
                    }

                    let id = existingClients[e.refKey]?.id ?? UUID().uuidString
                    let firstName = (e.string("firstName") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let lastName = (e.string("lastName") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let rawOrg = (e.string("organization") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let rawName = (e.string("name") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let org: String
                    if !rawOrg.isEmpty {
                        org = rawOrg
                    } else if firstName.isEmpty && lastName.isEmpty {
                        org = rawName
                    } else {
                        org = ""
                    }

                    let address = normalizeMultilineText(e.string("address") ?? e.string("street")) ?? ""
                    let zip = (e.string("zip") ?? e.string("postalCode") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let city = (e.string("city") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let rawCountry = (e.string("countryCode") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let countryCode = rawCountry.isEmpty ? "CH" : rawCountry
                    let email = (e.string("email") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let phone = normalizedPhone(e) ?? ""
                    let notes = normalizeMultilineText(e.string("notes")) ?? ""

                    let curCode = e.firstRef("currency").flatMap { currencyByRef[$0]?.code } ?? "CHF"
                    let lang = e.firstRef("language").flatMap { languageByRef[$0] } ?? .fr
                    let payDays = e.int("payInterval").flatMap { $0 > 0 ? $0 : nil } ?? 30
                    let rateVal = e.decimal("rate")

                    let mappedPM = e.firstRef("paymentType").flatMap { paymentMethodIdByGTRef[$0] }.flatMap { validPaymentMethodIds.contains($0) ? $0 : nil }
                    let mappedEstLayout = e.firstRef("estimateLayout").flatMap { layoutIdByGTRef[$0] }.flatMap { validLayoutIds.contains($0) ? $0 : nil }
                    let mappedInvLayout = e.firstRef("layout").flatMap { layoutIdByGTRef[$0] }.flatMap { validLayoutIds.contains($0) ? $0 : nil }

                    let client = Client(
                        id: id,
                        clientNumber: (e.string("clientID") ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                        organization: org,
                        firstName: firstName,
                        lastName: lastName,
                        salutation: (e.string("salutation") ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                        title: (e.string("title") ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                        address: address,
                        zip: zip,
                        city: city,
                        countryCode: countryCode,
                        email: email,
                        phone: phone,
                        defaultCurrencyCode: curCode,
                        defaultLanguage: lang,
                        defaultPaymentDays: payDays,
                        defaultHourlyRate: rateVal > 0 ? rateVal : nil,
                        defaultPaymentMethodId: mappedPM,
                        defaultEstimateLayoutId: mappedEstLayout,
                        defaultInvoiceLayoutId: mappedInvLayout,
                        clientGroup: e.firstRef("clientGroup").flatMap { clientGroupByRef[$0] } ?? "National",
                        notes: notes,
                        archived: e.bool("archived"),
                        createdAt: e.date("dateCreation") ?? Date(),
                        updatedAt: Date(),
                        externalSource: sourceTag,
                        externalId: e.refKey,
                        externalHash: hash,
                        locallyModified: false
                    )
                    try client.save(db)
                    clientIdByGTRef[e.refKey] = id
                    validClientIds.insert(id)
                }
            }

            // 5. Projects
            let allExistingProjects = try Project.fetchAll(db)
            var validProjectIds = Set(allExistingProjects.map(\.id))
            let existingProjects = Dictionary(uniqueKeysWithValues: allExistingProjects.compactMap { p in p.externalId.map { ($0, p) } })
            var projectIdByGTRef: [String: String] = existingProjects.mapValues(\.id)
            var projectClientByGTRef: [String: String] = existingProjects.mapValues(\.clientId)

            for e in snapshot.all("Project") {
                let clientRef = e.firstRef("contact") ?? e.firstRef("parentDocument")
                guard let cRef = clientRef,
                      let mappedClientId = clientIdByGTRef[cRef],
                      validClientIds.contains(mappedClientId) else { continue }
                projectClientByGTRef[e.refKey] = mappedClientId

                guard includedKinds.contains(.projects) else { continue }

                if let cur = existingProjects[e.refKey] {
                    if cur.externalHash == e.contentHash && !forceUpdateUnchanged { continue }
                    if cur.locallyModified && !overwriteExternalIds.contains(e.refKey) {
                        skippedConflicts += 1
                        continue
                    }
                    updatedProjects += 1
                } else {
                    insertedProjects += 1
                }

                let id = existingProjects[e.refKey]?.id ?? UUID().uuidString
                let proj = Project(
                    id: id,
                    clientId: mappedClientId,
                    name: e.string("name") ?? "Untitled Project",
                    notes: e.string("notes") ?? "",
                    defaultCurrencyCode: e.firstRef("currency").flatMap { currencyByRef[$0]?.code },
                    defaultHourlyRate: nil,
                    archived: e.bool("archived"),
                    createdAt: e.date("dateCreation") ?? Date(),
                    updatedAt: Date(),
                    externalSource: sourceTag,
                    externalId: e.refKey,
                    externalHash: e.contentHash,
                    locallyModified: false
                )
                try proj.save(db)
                projectIdByGTRef[e.refKey] = id
                validProjectIds.insert(id)
            }

            // 6. Catalog Items
            if includedKinds.contains(.catalogItems) {
                let existingCatalog = Dictionary(uniqueKeysWithValues: try CatalogItem.fetchAll(db).compactMap { c in c.externalId.map { ($0, c) } })
                for e in snapshot.all("CatalogItem") {
                    if let cur = existingCatalog[e.refKey] {
                        if cur.externalHash == e.contentHash && !forceUpdateUnchanged { continue }
                        if cur.locallyModified && !overwriteExternalIds.contains(e.refKey) { continue }
                    }
                    let id = existingCatalog[e.refKey]?.id ?? UUID().uuidString
                    let curCode = e.firstRef("currency").flatMap { currencyByRef[$0]?.code } ?? "CHF"
                    let qty = e.decimal("quantity") > 0 ? e.decimal("quantity") : 1
                    let price = e.decimal("unitPrice") > 0 ? e.decimal("unitPrice") : e.decimal("rate")
                    let item = CatalogItem(
                        id: id,
                        title: e.string("name") ?? "Catalog Item",
                        notes: InlineMarkup.normalize(normalizeMultilineText(e.string("notes")) ?? ""),
                        quantity: qty,
                        unit: (e.string("unit") ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                        unitPrice: price,
                        currencyCode: curCode,
                        archived: e.bool("archived"),
                        createdAt: e.date("dateCreation") ?? Date(),
                        externalSource: sourceTag,
                        externalId: e.refKey,
                        externalHash: e.contentHash,
                        locallyModified: false
                    )
                    try item.save(db)
                }
            }

            // 7. Documents (Estimates first, then Invoices)
            let allExistingDocs = try Document.fetchAll(db)
            var validDocumentIds = Set(allExistingDocs.map(\.id))
            let existingDocs = Dictionary(uniqueKeysWithValues: allExistingDocs.compactMap { d in d.externalId.map { ($0, d) } })
            var docIdByGTRef: [String: String] = existingDocs.mapValues(\.id)

            let fallbackEstimateLayoutId: String? =
                validLayoutIds.contains(DefaultLayouts.devisId)
                ? DefaultLayouts.devisId
                : existingLayouts.first(where: { !$0.archived && $0.documentKind == .estimate })?.id
                  ?? existingLayouts.first(where: { $0.documentKind == .estimate })?.id
            let fallbackInvoiceLayoutId: String? =
                validLayoutIds.contains(DefaultLayouts.factureId)
                ? DefaultLayouts.factureId
                : existingLayouts.first(where: { !$0.archived && $0.documentKind == .invoice })?.id
                  ?? existingLayouts.first(where: { $0.documentKind == .invoice })?.id

            var gtPaymentsByInvRef: [String: [GrandTotalEntity]] = [:]
            for p in snapshot.all("Payment") {
                if let invRef = p.firstRef("parentDocument") {
                    gtPaymentsByInvRef[invRef, default: []].append(p)
                }
            }

            var sourceEstimateRefByInvoiceRef: [String: String] = [:]
            for est in snapshot.all("Estimate") {
                for deriv in est.refs("derivates") where deriv.hasPrefix("Invoice/") {
                    sourceEstimateRefByInvoiceRef[deriv] = est.refKey
                }
            }

            func importDocuments(kind: DocumentKind, gtKind: String) throws {
                for e in snapshot.all(gtKind) {
                    let compHash = compositeDocumentHash(entity: e, snapshot: snapshot)
                    if let cur = existingDocs[e.refKey] {
                        if cur.externalHash == compHash && !forceUpdateUnchanged { continue }
                        if cur.locallyModified && !overwriteExternalIds.contains(e.refKey) {
                            skippedConflicts += 1
                            continue
                        }
                        if kind == .estimate { updatedEstimates += 1 } else { updatedInvoices += 1 }
                    } else {
                        if kind == .estimate { insertedEstimates += 1 } else { insertedInvoices += 1 }
                    }

                    let docId = existingDocs[e.refKey]?.id ?? UUID().uuidString

                    let projectRef = e.firstRef("parentDocument").flatMap { $0.hasPrefix("Project/") ? $0 : nil }
                    let rawProjectId = projectRef.flatMap { projectIdByGTRef[$0] }
                    let projectId = rawProjectId.flatMap { validProjectIds.contains($0) ? $0 : nil }

                    let clientRef = e.firstRef("contact")
                    let rawClientId = clientRef.flatMap { clientIdByGTRef[$0] } ?? projectRef.flatMap { projectClientByGTRef[$0] }
                    let clientId = rawClientId.flatMap { validClientIds.contains($0) ? $0 : nil }

                    let curInfo = e.firstRef("currency").flatMap { currencyByRef[$0] }
                    let curCode = curInfo?.code ?? "CHF"
                    let rateToCHF = curInfo?.rate ?? 1

                    let number = e.string("name") ?? ""
                    let issueDate = e.date("dateSent") ?? e.date("dateCreation") ?? Date()
                    let sentDate = e.date("dateSent")
                    let dueDate = e.date("dateDue")
                    let payDays = e.int("payInterval").flatMap { $0 > 0 ? $0 : nil } ?? 30
                    let docDiscount = e.decimal("discount")

                    var frozenPdfRelPath: String? = existingDocs[e.refKey]?.frozenPdfRelPath
                    if let package, let ssRef = e.firstRef("storage"), let ssEntity = snapshot.entity(ref: ssRef),
                       let pdfData = GrandTotalReplayer.readSendablePDF(storageEntity: ssEntity) {
                        let rel = "pdfs/migrated/\(gtKind.lowercased())-\(e.uuid).pdf"
                        frozenPdfRelPath = try package.writeAsset(data: pdfData, relativePath: rel)
                        importedFrozenPDFs += 1
                    }

                    let builtItems = buildDocumentItems(documentId: docId, childRefs: e.refs("childs"), snapshot: snapshot)
                    let calc = PricingEngine.calculate(
                        items: builtItems,
                        documentDiscountPercent: docDiscount,
                        vatEnabled: false,
                        vatRate: 0,
                        roundToFiveCentimes: PricingEngine.shouldRoundToFiveCentimes(currencyCode: curCode)
                    )

                    let status: DocumentStatus
                    let isLocked: Bool
                    if kind == .estimate {
                        let cm = e.string("completeMode") ?? "0"
                        let hasDerivates = !(e.refs("derivates").isEmpty)
                        if sentDate == nil && number.isEmpty {
                            status = .draft
                            isLocked = false
                        } else if hasDerivates {
                            status = .validated
                            isLocked = true
                        } else if cm == "2" {
                            status = .declined
                            isLocked = true
                        } else {
                            status = .sent
                            isLocked = true
                        }
                    } else {
                        let gtPays = gtPaymentsByInvRef[e.refKey] ?? []
                        let paidTotal = gtPays.reduce(Decimal.zero) { $0 + $1.decimal("amount") }.rounded(scale: 2)
                        if sentDate == nil && number.isEmpty {
                            status = .draft
                            isLocked = false
                        } else if !gtPays.isEmpty && (calc.grandTotal == 0 || (calc.grandTotal - paidTotal) <= Decimal(string: "0.01")!) {
                            status = .paid
                            isLocked = true
                        } else if paidTotal > 0 {
                            status = .partiallyPaid
                            isLocked = true
                        } else {
                            status = .sent
                            isLocked = true
                        }
                    }

                    let sourceEstRef = e.firstRef("source").flatMap { $0.hasPrefix("Estimate/") ? $0 : nil } ?? sourceEstimateRefByInvoiceRef[e.refKey]
                    let rawSourceEstimateId = sourceEstRef.flatMap { docIdByGTRef[$0] }
                    let sourceEstimateId = rawSourceEstimateId.flatMap { validDocumentIds.contains($0) ? $0 : nil }

                    let mappedLayoutId = e.firstRef("layout").flatMap { layoutIdByGTRef[$0] }.flatMap { validLayoutIds.contains($0) ? $0 : nil }
                    let gtLayoutId = mappedLayoutId ?? (kind == .estimate ? fallbackEstimateLayoutId : fallbackInvoiceLayoutId)

                    let rawPMId = e.firstRef("paymentType").flatMap { paymentMethodIdByGTRef[$0] }
                    let paymentMethodId = rawPMId.flatMap { validPaymentMethodIds.contains($0) ? $0 : nil }

                    let docLang = e.firstRef("language").flatMap { languageByRef[$0] } ?? .fr

                    let doc = Document(
                        id: docId,
                        kind: kind,
                        number: number,
                        title: e.string("lead") ?? "",
                        notes: e.string("notes") ?? "",
                        status: status,
                        isLocked: isLocked,
                        clientId: clientId,
                        projectId: projectId,
                        layoutId: gtLayoutId,
                        paymentMethodId: paymentMethodId,
                        sourceEstimateId: sourceEstimateId,
                        issueDate: issueDate,
                        sentDate: sentDate,
                        dueDate: dueDate,
                        paymentDays: payDays,
                        currencyCode: curCode,
                        exchangeRateToCHF: rateToCHF,
                        vatEnabled: false,
                        vatRate: Decimal(string: "8.1") ?? 8.1,
                        documentDiscountPercent: docDiscount,
                        language: docLang,
                        frozenPdfRelPath: frozenPdfRelPath,
                        cachedSubtotal: calc.subtotalBeforeDocDiscount,
                        cachedDiscount: calc.documentDiscountAmount,
                        cachedTax: calc.vatAmount,
                        cachedTotal: calc.grandTotal,
                        cachedPaid: 0,
                        cachedBalance: calc.grandTotal,
                        archived: e.bool("archived"),
                        createdAt: e.date("dateCreation") ?? issueDate,
                        updatedAt: Date(),
                        externalSource: sourceTag,
                        externalId: e.refKey,
                        externalHash: compHash,
                        locallyModified: false
                    )
                    try doc.save(db)
                    docIdByGTRef[e.refKey] = docId
                    validDocumentIds.insert(docId)

                    try DocumentItem.filter(Column("documentId") == docId).deleteAll(db)
                    for parent in builtItems where parent.parentItemId == nil {
                        try parent.insert(db)
                    }
                    for child in builtItems where child.parentItemId != nil {
                        try child.insert(db)
                    }

                    if let rawCached = e.string("cachedCost"), !rawCached.isEmpty {
                        let expected = Decimal.parse(rawCached)
                        if expected > 0 && abs(expected - calc.grandTotal) > Decimal(string: "0.05")! {
                            discrepancies.append(MigrationValidationDiscrepancy(
                                id: docId,
                                documentKind: kind,
                                documentNumber: number.isEmpty ? "(draft)" : number,
                                expectedGT: expected,
                                computedChiffres: calc.grandTotal
                            ))
                        }
                    }
                }
            }

            if includedKinds.contains(.estimates) {
                try importDocuments(kind: .estimate, gtKind: "Estimate")
            }
            if includedKinds.contains(.invoices) {
                try importDocuments(kind: .invoice, gtKind: "Invoice")
            }

            // 8. Payments
            if includedKinds.contains(.payments) {
                let existingPayments = Dictionary(uniqueKeysWithValues: try Payment.fetchAll(db).compactMap { p in p.externalId.map { ($0, p) } })
                var touchedInvoiceIds = Set<String>()

                for e in snapshot.all("Payment") {
                    guard let invRef = e.firstRef("parentDocument"),
                          let docId = docIdByGTRef[invRef],
                          validDocumentIds.contains(docId) else { continue }
                    if let cur = existingPayments[e.refKey] {
                        if cur.externalHash == e.contentHash && !forceUpdateUnchanged { continue }
                        if cur.locallyModified && !overwriteExternalIds.contains(e.refKey) {
                            skippedConflicts += 1
                            continue
                        }
                        updatedPayments += 1
                    } else {
                        insertedPayments += 1
                    }

                    let curInfo = e.firstRef("currency").flatMap { currencyByRef[$0] }
                    let pmName = e.firstRef("paymentType").flatMap { snapshot.entity(ref: $0)?.string("name") } ?? "BCF"
                    let pay = Payment(
                        id: existingPayments[e.refKey]?.id ?? UUID().uuidString,
                        documentId: docId,
                        paymentDate: e.date("dateCreation") ?? Date(),
                        amount: e.decimal("amount"),
                        currencyCode: curInfo?.code ?? "CHF",
                        exchangeRateToCHF: curInfo?.rate ?? 1,
                        paymentMethodName: pmName,
                        reference: e.string("name") ?? "",
                        notes: "",
                        createdAt: e.date("dateCreation") ?? Date(),
                        externalSource: sourceTag,
                        externalId: e.refKey,
                        externalHash: e.contentHash,
                        locallyModified: false
                    )
                    try pay.save(db)
                    touchedInvoiceIds.insert(docId)
                }

                for docId in touchedInvoiceIds {
                    guard var doc = try Document.fetchOne(db, id: docId) else { continue }
                    let pays = try Payment.filter(Column("documentId") == docId).fetchAll(db)
                    let paid = pays.reduce(Decimal.zero) { $0 + $1.amountDecimal }.rounded(scale: 2)
                    let balance = max(Decimal.zero, (doc.totalDecimal - paid).rounded(scale: 2))
                    doc.cachedPaid = paid.exactString
                    doc.cachedBalance = balance.exactString
                    if doc.totalDecimal > 0 && balance <= Decimal(string: "0.01")! {
                        doc.status = .paid
                        doc.isLocked = true
                    } else if paid > 0 {
                        doc.status = .partiallyPaid
                        doc.isLocked = true
                    }
                    try doc.save(db)
                }
            }

            // 9. Historical Follow-Ups & 10. Transcript Audit Logs
            if includedKinds.contains(.followUpsAndLogs) {
                let existingFups = Set(try HistoricalFollowUp.fetchAll(db).compactMap(\.externalId))
                let fupTypeNames = Dictionary(uniqueKeysWithValues: snapshot.all("FollowUpType").map { ($0.refKey, $0.string("name") ?? "Rappel") })
                for e in snapshot.all("FollowUp") {
                    guard !existingFups.contains(e.refKey) else { continue }
                    let rawDocId = e.firstRef("parentDocument").flatMap { docIdByGTRef[$0] }
                    let docId = rawDocId.flatMap { validDocumentIds.contains($0) ? $0 : nil }
                    var pdfRel: String? = nil
                    if let package, let ssRef = e.firstRef("storage"), let ssEntity = snapshot.entity(ref: ssRef),
                       let pdfData = GrandTotalReplayer.readSendablePDF(storageEntity: ssEntity) {
                        pdfRel = try package.writeAsset(data: pdfData, relativePath: "pdfs/migrated/followup-\(e.uuid).pdf")
                    }
                    let fup = HistoricalFollowUp(
                        documentId: docId,
                        number: e.string("name") ?? "",
                        kindName: e.firstRef("followUpType").flatMap { fupTypeNames[$0] } ?? "Rappel",
                        sentDate: e.date("dateSent"),
                        dueDate: e.date("dateDue"),
                        frozenPdfRelPath: pdfRel,
                        externalId: e.refKey
                    )
                    try fup.insert(db)
                }

                let existingLogs = Set(try DocumentAuditLog.fetchAll(db).compactMap(\.externalId))
                for t in snapshot.all("Transcript") {
                    guard !existingLogs.contains(t.refKey) else { continue }
                    let num = t.string("name") ?? ""
                    let kindStr = (t.string("type") ?? "").lowercased()
                    let docKind: DocumentKind = kindStr.contains("offre") || kindStr.contains("devis") ? .estimate : .invoice
                    let matchedDoc = try Document
                        .filter(Column("kind") == docKind.rawValue && Column("number") == num)
                        .fetchOne(db)

                    let log = DocumentAuditLog(
                        documentId: matchedDoc?.id,
                        documentNumber: num,
                        timestamp: t.date("date") ?? Date(),
                        action: t.string("operation") ?? "Transcript",
                        details: "Imported from GrandTotal (\(t.string("type") ?? ""))",
                        externalId: t.refKey
                    )
                    try log.insert(db)
                }
            }

            // 11. Advance profile sequence counters safely
            var profile = try BusinessProfile.fetchOne(db) ?? BusinessProfile()
            if includedKinds.contains(.estimates) || includedKinds.contains(.invoices) {
                let maxEst = try Document.filter(Column("kind") == DocumentKind.estimate.rawValue).fetchAll(db)
                    .compactMap { Int($0.number) }.max() ?? 0
                let maxInv = try Document.filter(Column("kind") == DocumentKind.invoice.rawValue).fetchAll(db)
                    .compactMap { Int($0.number) }.max() ?? 0
                profile.nextEstimateNumber = max(profile.nextEstimateNumber, maxEst + 1)
                profile.nextInvoiceNumber = max(profile.nextInvoiceNumber, maxInv + 1)
                try profile.save(db)
            }
            nextEstNum = profile.nextEstimateNumber
            nextInvNum = profile.nextInvoiceNumber
        }

        return MigrationApplyReport(
            insertedClients: insertedClients,
            updatedClients: updatedClients,
            insertedProjects: insertedProjects,
            updatedProjects: updatedProjects,
            insertedEstimates: insertedEstimates,
            updatedEstimates: updatedEstimates,
            insertedInvoices: insertedInvoices,
            updatedInvoices: updatedInvoices,
            insertedPayments: insertedPayments,
            updatedPayments: updatedPayments,
            importedFrozenPDFs: importedFrozenPDFs,
            extractedLogo: extractedLogo,
            extractedSignature: extractedSignature,
            skippedConflicts: skippedConflicts,
            totalDiscrepancies: discrepancies,
            nextEstimateNumber: nextEstNum,
            nextInvoiceNumber: nextInvNum
        )
    }

    // MARK: - Helpers

    /// Versioned hash for Client mapping so previously-migrated clients (missing phone/notes/language)
    /// are automatically detected as safe updates on re-import.
    private static func clientContentHash(entity: GrandTotalEntity) -> String {
        "client-v2:\(entity.contentHash)"
    }

    private static func normalizedPhone(_ entity: GrandTotalEntity) -> String? {
        for key in ["phoneNumber", "phone", "mobile", "telephone"] {
            if let raw = entity.string(key)?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
                return raw
            }
        }
        return nil
    }

    private static func normalizeMultilineText(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let normalized = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return normalized
    }

    private static func compositeDocumentHash(entity: GrandTotalEntity, snapshot: GrandTotalSnapshot) -> String {
        var parts = [entity.contentHash]
        for ref in entity.refs("childs") {
            if let child = snapshot.entity(ref: ref) {
                parts.append(child.contentHash)
                for subRef in child.refs("childs") {
                    if let sub = snapshot.entity(ref: subRef) {
                        parts.append(sub.contentHash)
                    }
                }
            }
        }
        return parts.joined(separator: "|")
    }

    private static func buildDocumentItems(
        documentId: String,
        childRefs: [String],
        snapshot: GrandTotalSnapshot
    ) -> [DocumentItem] {
        var items: [DocumentItem] = []

        for (idx, ref) in childRefs.enumerated() {
            guard let child = snapshot.entity(ref: ref) else { continue }
            switch child.kind {
            case "Cost":
                items.append(mapCost(child, documentId: documentId, parentItemId: nil, sortOrder: idx))

            case "Group":
                let groupId = UUID().uuidString
                let groupRate = child.decimal("rate")
                let groupItem = DocumentItem(
                    id: groupId,
                    documentId: documentId,
                    parentItemId: nil,
                    sortOrder: idx,
                    kind: .group,
                    title: (child.string("name") ?? "").trimmingCharacters(in: .whitespaces),
                    notes: InlineMarkup.normalize(child.string("notes") ?? ""),
                    quantity: 0,
                    unit: "",
                    unitPrice: groupRate,
                    createdAt: child.date("dateCreation") ?? Date(),
                    externalSource: sourceTag,
                    externalId: child.refKey,
                    externalHash: child.contentHash
                )
                items.append(groupItem)

                for (subIdx, subRef) in child.refs("childs").enumerated() {
                    guard let subEntity = snapshot.entity(ref: subRef), subEntity.kind == "Cost" else { continue }
                    items.append(mapCost(subEntity, documentId: documentId, parentItemId: groupId, sortOrder: subIdx))
                }

            case "Title":
                items.append(DocumentItem(
                    documentId: documentId,
                    sortOrder: idx,
                    kind: .title,
                    title: child.string("name") ?? "",
                    notes: "",
                    quantity: 0,
                    unitPrice: 0,
                    createdAt: child.date("dateCreation") ?? Date(),
                    externalSource: sourceTag,
                    externalId: child.refKey,
                    externalHash: child.contentHash
                ))

            case "SubTotal":
                items.append(DocumentItem(
                    documentId: documentId,
                    sortOrder: idx,
                    kind: .subtotal,
                    title: child.string("name") ?? "Sous-total",
                    notes: "",
                    quantity: 0,
                    unitPrice: 0,
                    createdAt: child.date("dateCreation") ?? Date(),
                    externalSource: sourceTag,
                    externalId: child.refKey,
                    externalHash: child.contentHash
                ))

            case "DynamicCost":
                let plugin = child.string("pluginIdentifier") ?? ""
                let mode: DynamicPercentageMode = plugin.hasSuffix("+") ? .add : .subtract
                let rangeStr = child.string("rangeType") ?? "1"
                let scope: DynamicPercentageScope = rangeStr == "0" ? .documentSoFar : .precedingSection
                let pct = child.decimal("quantity")
                items.append(DocumentItem(
                    documentId: documentId,
                    sortOrder: idx,
                    kind: .dynamicCost,
                    title: child.string("name") ?? "",
                    notes: InlineMarkup.normalize(child.string("notes") ?? ""),
                    quantity: pct,
                    unit: "%",
                    unitPrice: child.decimal("unitPrice"),
                    percentage: pct,
                    percentageMode: mode,
                    percentageScope: scope,
                    isOptional: child.bool("optional"),
                    createdAt: child.date("dateCreation") ?? Date(),
                    externalSource: sourceTag,
                    externalId: child.refKey,
                    externalHash: child.contentHash
                ))

            case "Note":
                items.append(DocumentItem(
                    documentId: documentId,
                    sortOrder: idx,
                    kind: .note,
                    title: child.string("name") ?? "",
                    notes: InlineMarkup.normalize(child.string("notes") ?? ""),
                    quantity: 0,
                    unitPrice: 0,
                    createdAt: child.date("dateCreation") ?? Date(),
                    externalSource: sourceTag,
                    externalId: child.refKey,
                    externalHash: child.contentHash
                ))

            case "PageBreak":
                items.append(DocumentItem(
                    documentId: documentId,
                    sortOrder: idx,
                    kind: .pageBreak,
                    title: "",
                    notes: "",
                    quantity: 0,
                    unitPrice: 0,
                    createdAt: Date(),
                    externalSource: sourceTag,
                    externalId: child.refKey,
                    externalHash: child.contentHash
                ))

            default:
                break
            }
        }
        return items
    }

    private static func mapCost(_ entity: GrandTotalEntity, documentId: String, parentItemId: String?, sortOrder: Int) -> DocumentItem {
        let qty = entity.decimal("quantity")
        let unit = entity.string("unit") ?? ""
        let price = entity.decimal("unitPrice")
        let dur: Int? = (unit == "h") ? Int((qty.doubleValue * 3600.0).rounded()) : nil

        return DocumentItem(
            documentId: documentId,
            parentItemId: parentItemId,
            sortOrder: sortOrder,
            kind: .cost,
            title: (entity.string("name") ?? "").trimmingCharacters(in: .whitespaces),
            notes: InlineMarkup.normalize(entity.string("notes") ?? ""),
            quantity: qty,
            unit: unit,
            durationSeconds: dur,
            unitPrice: price,
            discountPercent: entity.decimal("discount"),
            isOptional: entity.bool("optional"),
            createdAt: entity.date("dateCreation") ?? Date(),
            externalSource: sourceTag,
            externalId: entity.refKey,
            externalHash: entity.contentHash
        )
    }
}

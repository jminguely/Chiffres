import Foundation
import GRDB

// MARK: - Stripe API Models (Read-Only)

public struct StripePaymentIntentDTO: Codable, Sendable, Equatable {
    public let id: String
    public let status: String
    public let amount: Int
    public let amount_received: Int
    public let currency: String
    public let created: Int
    public let description: String?
    public let metadata: [String: String]?

    public init(
        id: String,
        status: String,
        amount: Int,
        amount_received: Int,
        currency: String = "chf",
        created: Int,
        description: String? = nil,
        metadata: [String: String]? = nil
    ) {
        self.id = id
        self.status = status
        self.amount = amount
        self.amount_received = amount_received
        self.currency = currency
        self.created = created
        self.description = description
        self.metadata = metadata
    }
}

public struct StripePaymentIntentListResponse: Codable, Sendable {
    public let data: [StripePaymentIntentDTO]
    public let has_more: Bool
}

public struct StripeErrorEnvelope: Codable, Sendable {
    public struct StripeErrorDetail: Codable, Sendable {
        public let message: String?
        public let type: String?
        public let code: String?
    }
    public let error: StripeErrorDetail?
}

// MARK: - Sync Result & Error

public struct StripeConnectionTestResult: Sendable {
    public let isLiveMode: Bool
    public let isRestrictedKey: Bool
    public let reachable: Bool
    public let sampleIntentCount: Int
}

public struct StripeVoucherSyncReport: Sendable {
    public let fetchedIntentCount: Int
    public let ignoredNonSucceededCount: Int
    public let ignoredNonVoucherCount: Int
    public let insertedVouchersCount: Int
    public let existingSkippedCount: Int
    public let discrepancyCount: Int
    public let syncedAt: Date
}

public enum StripeSyncError: LocalizedError, Sendable {
    case missingAPIKey
    case invalidResponse
    case httpError(statusCode: Int, message: String)

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "No Stripe API key configured. Add a read-only Restricted Key (rk_live_... or rk_test_...) in Settings → Stripe."
        case .invalidResponse:
            return "Received an invalid response from the Stripe API."
        case .httpError(let code, let message):
            return "Stripe API error (\(code)): \(message)"
        }
    }
}

// MARK: - Read-Only Stripe Voucher Sync Service

/// Strictly read-only client for pulling gift vouchers stored in Stripe PaymentIntent metadata.
/// Uses `GET /v1/payment_intents` only — never modifies Stripe objects or triggers refunds.
public enum StripeVoucherSyncService {
    public static let apiVersion = "2025-01-27.acacia"
    private static let baseURL = "https://api.stripe.com/v1/payment_intents"

    /// Verifies that the configured Stripe API key can read PaymentIntents.
    public static func testConnection(apiKey: String) async throws -> StripeConnectionTestResult {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw StripeSyncError.missingAPIKey }

        var comps = URLComponents(string: baseURL)!
        comps.queryItems = [URLQueryItem(name: "limit", value: "1")]
        let list = try await performReadOnlyGET(url: comps.url!, apiKey: key)

        return StripeConnectionTestResult(
            isLiveMode: key.contains("_live_"),
            isRestrictedKey: key.hasPrefix("rk_"),
            reachable: true,
            sampleIntentCount: list.data.count
        )
    }

    /// Pulls PaymentIntents from Stripe (paginated) and idempotently imports succeeded voucher intents into Chiffres.
    /// - Parameters:
    ///   - apiKey: Read-only Stripe Restricted Key (`rk_live_...` / `rk_test_...`) or Secret Key.
    ///   - store: Target `ChiffresStore`.
    ///   - fullBackfill: When `true`, scans all historical intents; when `false`, pulls incrementally since the last sync (with a 24h overlap buffer).
    public static func sync(
        apiKey: String,
        store: ChiffresStore,
        fullBackfill: Bool = false
    ) async throws -> StripeVoucherSyncReport {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw StripeSyncError.missingAPIKey }

        let profile = try store.fetchProfile()
        let createdGte: Int?
        if fullBackfill {
            createdGte = nil
        } else if let lastTs = profile.stripeLastSyncTimestamp {
            // Overlap by 24h to safely catch delayed TWINT/card settlements without missing anything
            createdGte = max(0, lastTs - 86_400)
        } else {
            createdGte = nil
        }

        var allIntents: [StripePaymentIntentDTO] = []
        var startingAfter: String? = nil
        var safetyPages = 0

        while safetyPages < 100 {
            safetyPages += 1
            var comps = URLComponents(string: baseURL)!
            var items = [URLQueryItem(name: "limit", value: "100")]
            if let createdGte {
                items.append(URLQueryItem(name: "created[gte]", value: String(createdGte)))
            }
            if let startingAfter {
                items.append(URLQueryItem(name: "starting_after", value: startingAfter))
            }
            comps.queryItems = items

            let page = try await performReadOnlyGET(url: comps.url!, apiKey: key)
            allIntents.append(contentsOf: page.data)

            if page.has_more, let lastId = page.data.last?.id {
                startingAfter = lastId
            } else {
                break
            }
        }

        return try importIntents(allIntents, into: store)
    }

    /// Pure, deterministic importer mapping Stripe `PaymentIntent` DTOs into `Voucher` records.
    /// Idempotent by `stripePaymentIntentId` (`pi_...`) — existing vouchers keep their local status & redemption state.
    public static func importIntents(
        _ intents: [StripePaymentIntentDTO],
        into store: ChiffresStore,
        now: Date = Date()
    ) throws -> StripeVoucherSyncReport {
        var ignoredNonSucceeded = 0
        var ignoredNonVoucher = 0
        var insertedCount = 0
        var existingSkipped = 0
        var discrepancyCount = 0

        // Sort oldest-first so auto-allocated sequential codes (BC-YYYY-0001...) follow chronological purchase order
        let chronological = intents.sorted { $0.created < $1.created }

        try store.database.dbQueue.write { db in
            let profile = try BusinessProfile.fetchOne(db) ?? BusinessProfile()
            let existingIds = Set(try Voucher.fetchAll(db).compactMap(\.stripePaymentIntentId))

            // Build unambiguous email -> clientId lookup for auto-linking Stripe buyers to existing clients
            let allClients = try Client.fetchAll(db)
            var emailBuckets: [String: [String]] = [:]
            for client in allClients {
                let normalized = client.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if !normalized.isEmpty {
                    emailBuckets[normalized, default: []].append(client.id)
                }
            }
            let uniqueClientIdByEmail: [String: String] = emailBuckets.compactMapValues { ids in
                ids.count == 1 ? ids[0] : nil
            }

            for intent in chronological {
                // 1. Ignore abandoned/incomplete intents (e.g. requires_payment_method)
                guard intent.status.lowercased() == "succeeded" else {
                    ignoredNonSucceeded += 1
                    continue
                }

                let meta = intent.metadata ?? [:]
                let customerEmail = (meta["customerEmail"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let customerName = (meta["customerName"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

                // 2. Ignore non-voucher intents without metadata.customerEmail
                guard !customerEmail.isEmpty else {
                    ignoredNonVoucher += 1
                    continue
                }

                // 3. Idempotency check: never overwrite locally managed voucher status, code, or redemption state
                if existingIds.contains(intent.id) {
                    try db.execute(
                        sql: "UPDATE vouchers SET stripeSyncedAt = ? WHERE stripePaymentIntentId = ?",
                        arguments: [now, intent.id]
                    )
                    existingSkipped += 1
                    continue
                }

                // 4. Parse metadata & cross-check amount_received as source of truth
                let deliveryRaw = (meta["deliveryType"] ?? "print-at-home").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let deliveryType: VoucherDeliveryType = (deliveryRaw == "printed") ? .printed : .printAtHome

                let typeRaw = (meta["voucherType"] ?? "amount").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let voucherType: VoucherType = (typeRaw == "service") ? .service : .amount

                let rawShippingStr = meta["shippingFee"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let shippingFee: Decimal
                if !rawShippingStr.isEmpty {
                    shippingFee = Decimal.parse(rawShippingStr).rounded(scale: 2)
                } else {
                    shippingFee = (deliveryType == .printed) ? 2 : 0
                }

                // Source of truth: amount_received (rappen -> CHF)
                let receivedMinor = intent.amount_received > 0 ? intent.amount_received : intent.amount
                let amountPaidCHF = (Decimal(receivedMinor) / Decimal(100)).rounded(scale: 2)
                let verifiedNetValueCHF = max(Decimal.zero, (amountPaidCHF - shippingFee).rounded(scale: 2))

                let metaOrigRaw = meta["originalAmount"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let metaOrigDecimal: Decimal? = metaOrigRaw.isEmpty ? nil : Decimal.parse(metaOrigRaw).rounded(scale: 2)
                let hasDiscrepancy: Bool
                if let metaOrigDecimal {
                    hasDiscrepancy = abs(verifiedNetValueCHF - metaOrigDecimal) > Decimal(string: "0.01")!
                } else {
                    hasDiscrepancy = false
                }
                if hasDiscrepancy { discrepancyCount += 1 }

                let serviceId = (meta["serviceId"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let serviceName = (meta["serviceName"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let serviceOrigStr = (meta["serviceOriginalPrice"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let serviceVoucherStr = (meta["serviceVoucherPrice"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let recipient = (meta["destinataire"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

                let purchaseDate = Date(timeIntervalSince1970: TimeInterval(intent.created))
                let validUntil = Calendar.current.date(
                    byAdding: .month,
                    value: max(1, profile.defaultVoucherValidityMonths),
                    to: purchaseDate
                )
                let code = try ChiffresStore.allocateVoucherCode(db: db, forDate: purchaseDate)

                let matchedClientId = uniqueClientIdByEmail[customerEmail.lowercased()]

                let voucher = Voucher(
                    code: code,
                    clientId: matchedClientId,
                    source: .stripe,
                    status: .pending,
                    voucherType: voucherType,
                    deliveryType: deliveryType,
                    buyerName: customerName,
                    buyerEmail: customerEmail,
                    recipientName: recipient,
                    serviceId: serviceId,
                    serviceName: serviceName,
                    serviceOriginalPriceCHF: serviceOrigStr.isEmpty ? nil : Decimal.parse(serviceOrigStr),
                    serviceVoucherPriceCHF: serviceVoucherStr.isEmpty ? nil : Decimal.parse(serviceVoucherStr),
                    voucherValueCHF: verifiedNetValueCHF,
                    shippingFeeCHF: shippingFee,
                    amountPaidCHF: amountPaidCHF,
                    metadataOriginalAmountCHF: metaOrigDecimal,
                    hasAmountDiscrepancy: hasDiscrepancy,
                    isPaid: true,
                    currencyCode: intent.currency.uppercased(),
                    purchaseDate: purchaseDate,
                    validUntil: validUntil,
                    layoutId: try ChiffresStore.resolveValidVoucherLayoutId(
                        db,
                        candidates: [profile.defaultVoucherLayoutId, DefaultVoucherLayouts.a5LandscapeId]
                    ),
                    language: .fr,
                    notes: "",
                    stripePaymentIntentId: intent.id,
                    stripeDescription: intent.description ?? "",
                    stripeSyncedAt: now,
                    createdAt: purchaseDate,
                    updatedAt: now
                )
                try voucher.insert(db)
                insertedCount += 1
            }

            // Update last sync timestamp on profile
            var updatedProfile = try BusinessProfile.fetchOne(db) ?? BusinessProfile()
            updatedProfile.stripeLastSyncTimestamp = Int(now.timeIntervalSince1970)
            try updatedProfile.save(db)
        }

        return StripeVoucherSyncReport(
            fetchedIntentCount: intents.count,
            ignoredNonSucceededCount: ignoredNonSucceeded,
            ignoredNonVoucherCount: ignoredNonVoucher,
            insertedVouchersCount: insertedCount,
            existingSkippedCount: existingSkipped,
            discrepancyCount: discrepancyCount,
            syncedAt: now
        )
    }

    private static func performReadOnlyGET(url: URL, apiKey: String) async throws -> StripePaymentIntentListResponse {
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        req.setValue(apiVersion, forHTTPHeaderField: "Stripe-Version")
        req.timeoutInterval = 30

        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw StripeSyncError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            let errMsg = (try? JSONDecoder().decode(StripeErrorEnvelope.self, from: data))?.error?.message
                ?? HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
            throw StripeSyncError.httpError(statusCode: http.statusCode, message: errMsg)
        }
        return try JSONDecoder().decode(StripePaymentIntentListResponse.self, from: data)
    }
}

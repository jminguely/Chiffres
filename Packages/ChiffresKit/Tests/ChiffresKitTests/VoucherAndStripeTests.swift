import Foundation
import Testing
import PDFKit
@testable import ChiffresCore
@testable import ChiffresPDF

@Suite("Vouchers, Read-Only Stripe Sync & Voucher PDF")
struct VoucherAndStripeTests {

    @Test("Stripe read-only sync parses service/amount intents, cross-checks amount_received, ignores abandoned intents, and stays idempotent")
    func stripeVoucherSyncAndIdempotency() throws {
        let db = try ChiffresDatabase.inMemory()
        let store = ChiffresStore(database: db)

        let ts1 = Int(SwissFormat.parseISODay("2026-06-10")!.timeIntervalSince1970)
        let ts2 = Int(SwissFormat.parseISODay("2026-06-12")!.timeIntervalSince1970)
        let ts3 = Int(SwissFormat.parseISODay("2026-06-14")!.timeIntervalSince1970)

        let intents: [StripePaymentIntentDTO] = [
            // 1. Service voucher with printed delivery (+2 CHF shipping) -> 96 + 2 = 98 CHF (9800 rappen)
            StripePaymentIntentDTO(
                id: "pi_service_001",
                status: "succeeded",
                amount: 9800,
                amount_received: 9800,
                currency: "chf",
                created: ts1,
                description: "Bon cadeau Atelier Lumière — Massage sur-mesure · Acheteur : Marie Dupont (marie@example.ch) · Destinataire : Paul · Livraison : par courrier",
                metadata: [
                    "customerName": "Marie Dupont",
                    "customerEmail": "marie@example.ch",
                    "destinataire": "Paul",
                    "deliveryType": "printed",
                    "originalAmount": "96",
                    "shippingFee": "2",
                    "voucherType": "service",
                    "serviceId": "massage-sur-mesure-60",
                    "serviceName": "Massage sur-mesure",
                    "serviceOriginalPrice": "120",
                    "serviceVoucherPrice": "96"
                ]
            ),
            // 2. Older amount intent (missing voucherType -> defaults to amount)
            StripePaymentIntentDTO(
                id: "pi_amount_002",
                status: "succeeded",
                amount: 10000,
                amount_received: 10000,
                currency: "chf",
                created: ts2,
                description: "Bon cadeau Atelier Lumière · Acheteur : Lucas Rochat (lucas@example.ch)",
                metadata: [
                    "customerName": "Lucas Rochat",
                    "customerEmail": "lucas@example.ch",
                    "destinataire": "",
                    "deliveryType": "print-at-home",
                    "originalAmount": "100",
                    "shippingFee": "0"
                ]
            ),
            // 3. Discrepancy check: metadata claims 100, Stripe actually received 80 CHF
            StripePaymentIntentDTO(
                id: "pi_mismatch_003",
                status: "succeeded",
                amount: 8000,
                amount_received: 8000,
                currency: "chf",
                created: ts3,
                metadata: [
                    "customerName": "Claire Martin",
                    "customerEmail": "claire@example.ch",
                    "originalAmount": "100",
                    "shippingFee": "0"
                ]
            ),
            // 4. Abandoned intent -> MUST be ignored
            StripePaymentIntentDTO(
                id: "pi_abandoned_004",
                status: "requires_payment_method",
                amount: 10000,
                amount_received: 0,
                currency: "chf",
                created: ts3,
                metadata: [
                    "customerName": "Ghost Buyer",
                    "customerEmail": "ghost@example.ch"
                ]
            ),
            // 5. Unrelated Stripe charge without customerEmail -> MUST be ignored
            StripePaymentIntentDTO(
                id: "pi_nonvoucher_005",
                status: "succeeded",
                amount: 5000,
                amount_received: 5000,
                currency: "chf",
                created: ts3,
                metadata: [:]
            )
        ]

        // First import
        let report1 = try StripeVoucherSyncService.importIntents(intents, into: store)
        #expect(report1.fetchedIntentCount == 5)
        #expect(report1.ignoredNonSucceededCount == 1)
        #expect(report1.ignoredNonVoucherCount == 1)
        #expect(report1.insertedVouchersCount == 3)
        #expect(report1.existingSkippedCount == 0)
        #expect(report1.discrepancyCount == 1)

        let vouchers = try store.fetchVouchers()
        #expect(vouchers.count == 3)

        let v1 = try #require(vouchers.first(where: { $0.stripePaymentIntentId == "pi_service_001" }))
        #expect(v1.code == "BC-2026-0001")
        #expect(v1.voucherType == .service)
        #expect(v1.serviceName == "Massage sur-mesure")
        #expect(v1.deliveryType == .printed)
        #expect(v1.voucherValueDecimal == 96)
        #expect(v1.shippingFeeDecimal == 2)
        #expect(v1.amountPaidDecimal == 98)
        #expect(v1.hasAmountDiscrepancy == false)
        #expect(v1.status == .pending)

        let v2 = try #require(vouchers.first(where: { $0.stripePaymentIntentId == "pi_amount_002" }))
        #expect(v2.voucherType == .amount)
        #expect(v2.voucherValueDecimal == 100)

        let v3 = try #require(vouchers.first(where: { $0.stripePaymentIntentId == "pi_mismatch_003" }))
        #expect(v3.hasAmountDiscrepancy == true)
        #expect(v3.voucherValueDecimal == 80) // Trusted amount_received over metadata!
        #expect(v3.metadataOriginalAmountDecimal == 100)

        // Tick v1 as Used (Redeemed)
        let redeemedV1 = try store.toggleVoucherRedeemed(id: v1.id, used: true, note: "Used at studio")
        #expect(redeemedV1.isUsed == true)
        #expect(redeemedV1.redeemedAt != nil)

        // Second sync MUST be 100% idempotent and preserve local redeemed status!
        let report2 = try StripeVoucherSyncService.importIntents(intents, into: store)
        #expect(report2.insertedVouchersCount == 0)
        #expect(report2.existingSkippedCount == 3)

        let reloadedV1 = try #require(try store.fetchVoucher(id: v1.id))
        #expect(reloadedV1.status == .redeemed)
        #expect(reloadedV1.code == "BC-2026-0001")
        #expect(reloadedV1.redemptionNotes == "Used at studio")
    }

    @Test("Optional per-package accounting toggle includes/excludes paid vouchers from Dashboard & Grand Livre")
    func voucherAccountingToggle() throws {
        let db = try ChiffresDatabase.inMemory()
        let store = ChiffresStore(database: db)

        let purchaseDate = SwissFormat.parseISODay("2026-07-15")!
        let v1 = try store.createManualVoucher(voucherType: .amount, valueCHF: 150, buyerName: "Alice", recipientName: "Bob", purchaseDate: purchaseDate)
        var vRejected = try store.createManualVoucher(voucherType: .amount, valueCHF: 200, buyerName: "Refunded", purchaseDate: purchaseDate)
        vRejected.status = .rejected
        try store.saveVoucher(vRejected)

        // Default: includeVouchersInAccounting == false
        let dashOff = try store.computeDashboard(year: 2026)
        #expect(dashOff.ytdIncomeCHF == 0)
        #expect(dashOff.activeVouchersCount == 1)
        #expect(dashOff.activeVouchersCHF == 150)

        let glOff = try GrandLivreEngine.generateReport(store: store, year: 2026)
        #expect(glOff.totalIncomeCHF == 0)

        // Enable toggle
        var profile = try store.fetchProfile()
        profile.includeVouchersInAccounting = true
        try store.saveProfile(profile)

        let dashOn = try store.computeDashboard(year: 2026)
        #expect(dashOn.ytdIncomeCHF == 150) // Rejected voucher excluded!

        let glOn = try GrandLivreEngine.generateReport(store: store, year: 2026)
        #expect(glOn.totalIncomeCHF == 150)
        #expect(glOn.entries.count == 1)
        #expect(glOn.entries.first?.reference == v1.code)
        #expect(glOn.entries.first?.categoryName == "Bons cadeaux (Recettes)")
    }

    @Test("VoucherPDFRenderer generates valid A5 Landscape and A4 Portrait PDFs")
    func voucherPDFRendering() throws {
        let profile = BusinessProfile(
            firstName: "Camille",
            lastName: "",
            organization: "Atelier Lumière",
            address: "Rue du Lac 12",
            zip: "1000",
            city: "Lausanne",
            email: "bonjour@example.ch",
            phone: "+41 79 000 00 00",
            website: "example.ch"
        )
        let now = SwissFormat.parseISODay("2026-12-04")!
        let valid = SwissFormat.parseISODay("2027-12-04")!

        let serviceVoucher = Voucher(
            code: "BC-2026-0001",
            source: .stripe,
            status: .issued,
            voucherType: .service,
            deliveryType: .printed,
            buyerName: "Marie Dupont",
            buyerEmail: "marie@example.ch",
            recipientName: "Paul",
            serviceName: "Massage sur-mesure (60 min)",
            voucherValueCHF: 96,
            shippingFeeCHF: 2,
            amountPaidCHF: 98,
            purchaseDate: now,
            validUntil: valid,
            language: .fr
        )

        var a5Cfg = DefaultVoucherLayouts.seedTemplates()[0].config
        a5Cfg.brandTitle = "Atelier Lumière"
        a5Cfg.brandSubtitle = "Massages & Bien-être"

        let a5Data = VoucherPDFRenderer.renderPDFData(context: VoucherRenderContext(voucher: serviceVoucher, profile: profile, layout: a5Cfg))
        let a5Doc = try #require(PDFDocument(data: a5Data))
        #expect(a5Doc.pageCount == 1)
        let a5Bounds = try #require(a5Doc.page(at: 0)?.bounds(for: .mediaBox))
        #expect(abs(a5Bounds.width - 595.28) < 1.0)
        #expect(abs(a5Bounds.height - 419.53) < 1.0)

        var a4Cfg = DefaultVoucherLayouts.seedTemplates()[1].config
        a4Cfg.brandTitle = "Atelier Lumière"
        a4Cfg.brandSubtitle = "Massages & Bien-être"
        let a4Data = VoucherPDFRenderer.renderPDFData(context: VoucherRenderContext(voucher: serviceVoucher, profile: profile, layout: a4Cfg))
        let a4Doc = try #require(PDFDocument(data: a4Data))
        #expect(a4Doc.pageCount == 1)
        let a4Bounds = try #require(a4Doc.page(at: 0)?.bounds(for: .mediaBox))
        #expect(abs(a4Bounds.height - 841.89) < 1.0)
    }

    @Test("Voucher clientId linking, fallback matching by buyer/recipient, and Stripe auto-link")
    func voucherClientLinkingAndMatching() throws {
        let db = try ChiffresDatabase.inMemory()
        let store = ChiffresStore(database: db)

        let marie = Client(firstName: "Marie", lastName: "Dupont", email: "Marie@Example.ch")
        let paul = Client(firstName: "Paul", lastName: "Martin", email: "paul@example.ch")
        try store.saveClient(marie, markLocallyModified: false)
        try store.saveClient(paul, markLocallyModified: false)

        // 1. Explicit clientId link via createManualVoucher
        let explicit = try store.createManualVoucher(
            clientId: marie.id,
            buyerName: "Someone Else",
            buyerEmail: "other@example.ch",
            recipientName: "Paul Martin"
        )
        #expect(explicit.clientId == marie.id)
        #expect(explicit.clientMatchRole(for: marie) == .linked)
        // Explicit link isolates voucher from other clients even if recipientName matches
        #expect(explicit.clientMatchRole(for: paul) == nil)

        // 2. Fallback matching on unlinked voucher (email, buyerName, recipientName)
        let unlinkedEmail = Voucher(buyerName: "Other", buyerEmail: "marie@example.ch", recipientName: "Paul Martin")
        #expect(unlinkedEmail.clientMatchRole(for: marie) == .buyer)
        #expect(unlinkedEmail.clientMatchRole(for: paul) == .recipient)

        let unlinkedDiacritic = Voucher(buyerName: "  márié   dupont ", buyerEmail: "")
        #expect(unlinkedDiacritic.clientMatchRole(for: marie) == .buyer)
        #expect(unlinkedDiacritic.clientMatchRole(for: paul) == nil)

        // 3. Stripe sync auto-links unambiguous client email
        let intent = StripePaymentIntentDTO(
            id: "pi_client_link_1",
            status: "succeeded",
            amount: 10000,
            amount_received: 10000,
            created: 1_765_000_000,
            metadata: [
                "customerEmail": "MARIE@example.ch",
                "customerName": "Marie Dupont",
                "voucherType": "amount",
                "deliveryType": "print-at-home"
            ]
        )
        let report = try StripeVoucherSyncService.importIntents([intent], into: store)
        #expect(report.insertedVouchersCount == 1)
        let synced = try store.fetchVouchers().first(where: { $0.stripePaymentIntentId == "pi_client_link_1" })
        #expect(synced?.clientId == marie.id)
    }
}

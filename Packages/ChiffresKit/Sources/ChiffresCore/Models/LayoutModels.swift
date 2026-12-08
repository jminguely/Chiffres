import Foundation
import GRDB

// MARK: - Layout Template

public enum LayoutFooterMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case swissQRAndBank = "swiss_qr_bank"
    case fullSwissQRBill = "full_swiss_qr_bill"
    case estimateSignature = "estimate_signature"
    case bankOnly = "bank_only"
    case none

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .swissQRAndBank: return "Compact Swiss QR + Bank Details"
        case .fullSwissQRBill: return "Full Swiss QR-Bill (105 mm SIX)"
        case .estimateSignature: return "Estimate Signature Block"
        case .bankOnly: return "Bank Details Only"
        case .none: return "None"
        }
    }
}

public struct CGVArticle: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var heading: String
    public var body: String

    public init(id: String = UUID().uuidString, heading: String, body: String) {
        self.id = id
        self.heading = heading
        self.body = body
    }
}

public struct LayoutConfig: Codable, Hashable, Sendable {
    // Page geometry (A4 default in points: 595.28 x 841.89)
    public var pageWidthPt: Double
    public var pageHeightPt: Double
    public var marginTopMm: Double
    public var marginBottomMm: Double
    public var marginLeftMm: Double
    public var marginRightMm: Double

    // Typography & palette
    public var fontFamily: String
    public var baseFontSizePt: Double
    public var titleFontSizePt: Double
    public var notesFontSizePt: Double
    public var smallFontSizePt: Double
    public var textColorHex: String
    public var mutedColorHex: String
    public var ruleColorHex: String

    // Header & address placement
    public var showLogo: Bool
    public var logoSizeMm: Double
    public var logoAssetRelPath: String?
    public var dateBlockXMm: Double
    public var recipientXMm: Double
    public var recipientYMm: Double
    public var documentHeaderYMm: Double

    // Line-item table
    public var showQuantityColumn: Bool
    public var showUnitPriceColumn: Bool
    public var quantityColumnWidthMm: Double
    public var unitPriceColumnWidthMm: Double
    public var priceColumnWidthMm: Double
    public var serviceColumnTitleFR: String
    public var serviceColumnTitleEN: String
    public var serviceColumnTitleDE: String

    // Footer & payment / signature
    public var footerMode: LayoutFooterMode
    public var showVatExemptionNotice: Bool
    public var signatureAssetRelPath: String?
    public var signatureWidthMm: Double
    public var signatureApprovalTextFR: String
    public var signatureApprovalTextEN: String
    public var signatureApprovalTextDE: String

    // CGV Annex
    public var showCGVAnnex: Bool
    public var cgvTitle: String
    public var cgvColumns: Int
    public var cgvFontSizePt: Double
    public var cgvArticles: [CGVArticle]

    // Unified Free-Form Visual Canvas (optional for backward compatibility)
    public var canvas: LayoutCanvas?

    public init(
        pageWidthPt: Double = 595.28,
        pageHeightPt: Double = 841.89,
        marginTopMm: Double = 24,
        marginBottomMm: Double = 22,
        marginLeftMm: Double = 21,
        marginRightMm: Double = 21,
        fontFamily: String = "Helvetica Neue",
        baseFontSizePt: Double = 9.5,
        titleFontSizePt: Double = 10.0,
        notesFontSizePt: Double = 9.2,
        smallFontSizePt: Double = 8.5,
        textColorHex: String = "#111111",
        mutedColorHex: String = "#444444",
        ruleColorHex: String = "#222222",
        showLogo: Bool = true,
        logoSizeMm: Double = 16.5,
        logoAssetRelPath: String? = "assets/logo.pdf",
        dateBlockXMm: Double = 118,
        recipientXMm: Double = 118,
        recipientYMm: Double = 58,
        documentHeaderYMm: Double = 95,
        showQuantityColumn: Bool = false,
        showUnitPriceColumn: Bool = false,
        quantityColumnWidthMm: Double = 20,
        unitPriceColumnWidthMm: Double = 24,
        priceColumnWidthMm: Double = 24,
        serviceColumnTitleFR: String = "Description",
        serviceColumnTitleEN: String = "Description",
        serviceColumnTitleDE: String = "Beschreibung",
        footerMode: LayoutFooterMode = .swissQRAndBank,
        showVatExemptionNotice: Bool = true,
        signatureAssetRelPath: String? = "assets/signature.pdf",
        signatureWidthMm: Double = 46,
        signatureApprovalTextFR: String = "Par sa signature, le client approuve les tarifs de l’offre {number} et confirme avoir lu et accepté les conditions générales de prestation de services.",
        signatureApprovalTextEN: String = "By signing below, the client approves estimate {number} and confirms having read and accepted the general terms and conditions of service.",
        signatureApprovalTextDE: String = "Mit seiner Unterschrift genehmigt der Kunde die Offerte {number} und bestätigt, die allgemeinen Geschäftsbedingungen gelesen und akzeptiert zu haben.",
        showCGVAnnex: Bool = true,
        cgvTitle: String = "Conditions générales de prestation de services",
        cgvColumns: Int = 2,
        cgvFontSizePt: Double = 6.9,
        cgvArticles: [CGVArticle] = DefaultCGV.frenchArticles,
        canvas: LayoutCanvas? = nil
    ) {
        self.pageWidthPt = pageWidthPt
        self.pageHeightPt = pageHeightPt
        self.marginTopMm = marginTopMm
        self.marginBottomMm = marginBottomMm
        self.marginLeftMm = marginLeftMm
        self.marginRightMm = marginRightMm
        self.fontFamily = fontFamily
        self.baseFontSizePt = baseFontSizePt
        self.titleFontSizePt = titleFontSizePt
        self.notesFontSizePt = notesFontSizePt
        self.smallFontSizePt = smallFontSizePt
        self.textColorHex = textColorHex
        self.mutedColorHex = mutedColorHex
        self.ruleColorHex = ruleColorHex
        self.showLogo = showLogo
        self.logoSizeMm = logoSizeMm
        self.logoAssetRelPath = logoAssetRelPath
        self.dateBlockXMm = dateBlockXMm
        self.recipientXMm = recipientXMm
        self.recipientYMm = recipientYMm
        self.documentHeaderYMm = documentHeaderYMm
        self.showQuantityColumn = showQuantityColumn
        self.showUnitPriceColumn = showUnitPriceColumn
        self.quantityColumnWidthMm = quantityColumnWidthMm
        self.unitPriceColumnWidthMm = unitPriceColumnWidthMm
        self.priceColumnWidthMm = priceColumnWidthMm
        self.serviceColumnTitleFR = serviceColumnTitleFR
        self.serviceColumnTitleEN = serviceColumnTitleEN
        self.serviceColumnTitleDE = serviceColumnTitleDE
        self.footerMode = footerMode
        self.showVatExemptionNotice = showVatExemptionNotice
        self.signatureAssetRelPath = signatureAssetRelPath
        self.signatureWidthMm = signatureWidthMm
        self.signatureApprovalTextFR = signatureApprovalTextFR
        self.signatureApprovalTextEN = signatureApprovalTextEN
        self.signatureApprovalTextDE = signatureApprovalTextDE
        self.showCGVAnnex = showCGVAnnex
        self.cgvTitle = cgvTitle
        self.cgvColumns = cgvColumns
        self.cgvFontSizePt = cgvFontSizePt
        self.cgvArticles = cgvArticles
        self.canvas = canvas
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = LayoutConfig()
        self.pageWidthPt = try c.decodeIfPresent(Double.self, forKey: .pageWidthPt) ?? d.pageWidthPt
        self.pageHeightPt = try c.decodeIfPresent(Double.self, forKey: .pageHeightPt) ?? d.pageHeightPt
        self.marginTopMm = try c.decodeIfPresent(Double.self, forKey: .marginTopMm) ?? d.marginTopMm
        self.marginBottomMm = try c.decodeIfPresent(Double.self, forKey: .marginBottomMm) ?? d.marginBottomMm
        self.marginLeftMm = try c.decodeIfPresent(Double.self, forKey: .marginLeftMm) ?? d.marginLeftMm
        self.marginRightMm = try c.decodeIfPresent(Double.self, forKey: .marginRightMm) ?? d.marginRightMm
        self.fontFamily = try c.decodeIfPresent(String.self, forKey: .fontFamily) ?? d.fontFamily
        self.baseFontSizePt = try c.decodeIfPresent(Double.self, forKey: .baseFontSizePt) ?? d.baseFontSizePt
        self.titleFontSizePt = try c.decodeIfPresent(Double.self, forKey: .titleFontSizePt) ?? d.titleFontSizePt
        self.notesFontSizePt = try c.decodeIfPresent(Double.self, forKey: .notesFontSizePt) ?? d.notesFontSizePt
        self.smallFontSizePt = try c.decodeIfPresent(Double.self, forKey: .smallFontSizePt) ?? d.smallFontSizePt
        self.textColorHex = try c.decodeIfPresent(String.self, forKey: .textColorHex) ?? d.textColorHex
        self.mutedColorHex = try c.decodeIfPresent(String.self, forKey: .mutedColorHex) ?? d.mutedColorHex
        self.ruleColorHex = try c.decodeIfPresent(String.self, forKey: .ruleColorHex) ?? d.ruleColorHex
        self.showLogo = try c.decodeIfPresent(Bool.self, forKey: .showLogo) ?? d.showLogo
        self.logoSizeMm = try c.decodeIfPresent(Double.self, forKey: .logoSizeMm) ?? d.logoSizeMm
        self.logoAssetRelPath = try c.decodeIfPresent(String.self, forKey: .logoAssetRelPath) ?? d.logoAssetRelPath
        self.dateBlockXMm = try c.decodeIfPresent(Double.self, forKey: .dateBlockXMm) ?? d.dateBlockXMm
        self.recipientXMm = try c.decodeIfPresent(Double.self, forKey: .recipientXMm) ?? d.recipientXMm
        self.recipientYMm = try c.decodeIfPresent(Double.self, forKey: .recipientYMm) ?? d.recipientYMm
        self.documentHeaderYMm = try c.decodeIfPresent(Double.self, forKey: .documentHeaderYMm) ?? d.documentHeaderYMm
        self.showQuantityColumn = try c.decodeIfPresent(Bool.self, forKey: .showQuantityColumn) ?? d.showQuantityColumn
        self.showUnitPriceColumn = try c.decodeIfPresent(Bool.self, forKey: .showUnitPriceColumn) ?? d.showUnitPriceColumn
        self.quantityColumnWidthMm = try c.decodeIfPresent(Double.self, forKey: .quantityColumnWidthMm) ?? d.quantityColumnWidthMm
        self.unitPriceColumnWidthMm = try c.decodeIfPresent(Double.self, forKey: .unitPriceColumnWidthMm) ?? d.unitPriceColumnWidthMm
        self.priceColumnWidthMm = try c.decodeIfPresent(Double.self, forKey: .priceColumnWidthMm) ?? d.priceColumnWidthMm
        self.serviceColumnTitleFR = try c.decodeIfPresent(String.self, forKey: .serviceColumnTitleFR) ?? d.serviceColumnTitleFR
        self.serviceColumnTitleEN = try c.decodeIfPresent(String.self, forKey: .serviceColumnTitleEN) ?? d.serviceColumnTitleEN
        self.serviceColumnTitleDE = try c.decodeIfPresent(String.self, forKey: .serviceColumnTitleDE) ?? d.serviceColumnTitleDE
        self.footerMode = try c.decodeIfPresent(LayoutFooterMode.self, forKey: .footerMode) ?? d.footerMode
        self.showVatExemptionNotice = try c.decodeIfPresent(Bool.self, forKey: .showVatExemptionNotice) ?? d.showVatExemptionNotice
        self.signatureAssetRelPath = try c.decodeIfPresent(String.self, forKey: .signatureAssetRelPath) ?? d.signatureAssetRelPath
        self.signatureWidthMm = try c.decodeIfPresent(Double.self, forKey: .signatureWidthMm) ?? d.signatureWidthMm
        self.signatureApprovalTextFR = try c.decodeIfPresent(String.self, forKey: .signatureApprovalTextFR) ?? d.signatureApprovalTextFR
        self.signatureApprovalTextEN = try c.decodeIfPresent(String.self, forKey: .signatureApprovalTextEN) ?? d.signatureApprovalTextEN
        self.signatureApprovalTextDE = try c.decodeIfPresent(String.self, forKey: .signatureApprovalTextDE) ?? d.signatureApprovalTextDE
        self.showCGVAnnex = try c.decodeIfPresent(Bool.self, forKey: .showCGVAnnex) ?? d.showCGVAnnex
        self.cgvTitle = try c.decodeIfPresent(String.self, forKey: .cgvTitle) ?? d.cgvTitle
        self.cgvColumns = try c.decodeIfPresent(Int.self, forKey: .cgvColumns) ?? d.cgvColumns
        self.cgvFontSizePt = try c.decodeIfPresent(Double.self, forKey: .cgvFontSizePt) ?? d.cgvFontSizePt
        self.cgvArticles = try c.decodeIfPresent([CGVArticle].self, forKey: .cgvArticles) ?? d.cgvArticles
        self.canvas = try c.decodeIfPresent(LayoutCanvas.self, forKey: .canvas)
    }

    public func resolvedCanvas(kind: DocumentKind) -> LayoutCanvas {
        canvas ?? LayoutCanvasSynthesizer.fromDocumentLayout(self, kind: kind)
    }

    public func serviceColumnTitle(for language: DocumentLanguage) -> String {
        switch language {
        case .fr: return serviceColumnTitleFR
        case .en: return serviceColumnTitleEN
        case .de: return serviceColumnTitleDE
        }
    }

    public func signatureApprovalText(for language: DocumentLanguage, number: String) -> String {
        let template: String
        switch language {
        case .fr: template = signatureApprovalTextFR
        case .en: template = signatureApprovalTextEN
        case .de: template = signatureApprovalTextDE
        }
        return template.replacingOccurrences(of: "{number}", with: number)
    }
}

public struct LayoutTemplate: Codable, Hashable, Sendable, Identifiable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "layouts"

    public var id: String
    public var name: String
    public var documentKind: DocumentKind
    public var isDefault: Bool
    public var archived: Bool
    public var configJson: String
    public var createdAt: Date
    public var updatedAt: Date
    public var externalId: String?

    public init(
        id: String = UUID().uuidString,
        name: String,
        documentKind: DocumentKind,
        isDefault: Bool = false,
        archived: Bool = false,
        config: LayoutConfig = LayoutConfig(),
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        externalId: String? = nil
    ) {
        self.id = id
        self.name = name
        self.documentKind = documentKind
        self.isDefault = isDefault
        self.archived = archived
        self.configJson = (try? String(data: JSONEncoder().encode(config), encoding: .utf8)) ?? "{}"
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.externalId = externalId
    }

    public var config: LayoutConfig {
        get {
            guard let data = configJson.data(using: .utf8),
                  let decoded = try? JSONDecoder().decode(LayoutConfig.self, from: data)
            else {
                return LayoutConfig()
            }
            return decoded
        }
        set {
            if let data = try? JSONEncoder().encode(newValue),
               let str = String(data: data, encoding: .utf8) {
                configJson = str
            }
        }
    }
}

// MARK: - Default 5 Swiss Templates + CGV

public enum DefaultLayouts {
    public static let devisId = "layout-devis"
    public static let factureId = "layout-facture"
    public static let factureSansConditionId = "layout-facture-sans-condition"
    public static let factureHoraireId = "layout-facture-horaire"
    public static let factureHoraireSansConditionId = "layout-facture-horaire-sans-condition"

    public static func seedTemplates() -> [LayoutTemplate] {
        let devis = LayoutTemplate(
            id: devisId,
            name: "Devis",
            documentKind: .estimate,
            isDefault: true,
            config: LayoutConfig(
                showQuantityColumn: false,
                showUnitPriceColumn: false,
                serviceColumnTitleFR: "Détails des services",
                serviceColumnTitleEN: "Service Details",
                serviceColumnTitleDE: "Leistungsübersicht",
                footerMode: .estimateSignature,
                showVatExemptionNotice: false,
                showCGVAnnex: true
            ),
            externalId: "Layout/7DA7E694-C234-422E-B170-54F1DE6F15B9"
        )

        let facture = LayoutTemplate(
            id: factureId,
            name: "Facture",
            documentKind: .invoice,
            isDefault: true,
            config: LayoutConfig(
                showQuantityColumn: false,
                showUnitPriceColumn: false,
                footerMode: .swissQRAndBank,
                showVatExemptionNotice: true,
                showCGVAnnex: true
            ),
            externalId: "Layout/B0E8B06E-DC92-4D83-BE0F-11F88737A634"
        )

        let factureSansCond = LayoutTemplate(
            id: factureSansConditionId,
            name: "Facture (sans condition)",
            documentKind: .invoice,
            isDefault: false,
            config: LayoutConfig(
                showQuantityColumn: false,
                showUnitPriceColumn: false,
                footerMode: .swissQRAndBank,
                showVatExemptionNotice: true,
                showCGVAnnex: false
            ),
            externalId: "Layout/2849F370-20E9-4B03-A124-0D00B5E4F7DD"
        )

        let factureHoraire = LayoutTemplate(
            id: factureHoraireId,
            name: "Facture Horaire",
            documentKind: .invoice,
            isDefault: false,
            config: LayoutConfig(
                showQuantityColumn: true,
                showUnitPriceColumn: true,
                footerMode: .swissQRAndBank,
                showVatExemptionNotice: true,
                showCGVAnnex: true
            ),
            externalId: "Layout/0158063C-FD0F-4404-BA86-A101E44DAB12"
        )

        let factureHoraireSansCond = LayoutTemplate(
            id: factureHoraireSansConditionId,
            name: "Facture Horaire (sans condition)",
            documentKind: .invoice,
            isDefault: false,
            config: LayoutConfig(
                showQuantityColumn: true,
                showUnitPriceColumn: true,
                footerMode: .swissQRAndBank,
                showVatExemptionNotice: false,
                showCGVAnnex: false
            ),
            externalId: "Layout/1989DE25-4669-4259-9860-C45F14CA6FE7"
        )

        return [devis, facture, factureSansCond, factureHoraire, factureHoraireSansCond]
    }
}

public enum DefaultCGV {
    public static let frenchArticles: [CGVArticle] = [
        CGVArticle(
            id: "cgv-1",
            heading: "ART. 1. PRIX ET CONTENU DE LA PRESTATION",
            body: "Les prix et les délais sont valables 3 mois après émission du présent devis. Ils sont fermes et non révisables au moment de la commande. La prestation comprend tout ce qui est listé dans le tableau «Détails des services». De façon corollaire, elle ne comprend pas ce qui n’est pas explicité dans ce même tableau. Toute prestation ne figurant pas dans la présente proposition fera l’objet d’un devis complémentaire gratuit."
        ),
        CGVArticle(
            id: "cgv-2",
            heading: "ART. 2. BON DE COMMANDE ET DÉBUT DES TRAVAUX",
            body: "La signature du devis par le signataire (le client) implique l’adhésion sans réserve aux présentes conditions et fait office de bon de commande. Aucun travail ne débutera sans que le devis ait été signé et retourné au prestataire. – L’ensemble des clauses et conditions est réputé connu et expressément accepté par le client au moment de l’acceptation du devis et même si celui-ci n’a pas formellement apposé sa signature sur les présentes conditions générales de prestation de services. En conséquence, le fait d’accepter le devis du prestataire emporte acceptation pleine et entière des présentes conditions générales de prestation de services.\nToute annulation de commande demandée par le client ne peut être prise en considération une fois le devis accepté."
        ),
        CGVArticle(
            id: "cgv-3",
            heading: "ART. 3. ÉLÉMENTS ET PRESTATIONS EXTÉRIEURS",
            body: "Les éventuels éléments tels que textes, polices typographiques, photographies ou illustrations issues de banques d’images qui seraient à inclure dans les réalisations détaillées par le présent devis sont à fournir par le client ou par la société mandataire. Ces éléments ne sont en aucun cas compris dans les prix indiqués sauf mention contraire. – Le règlement des frais d’impression, d’hébergement (ou autres achats de licences liés à l’exploitation du site) se fera par le client directement auprès des fournisseurs et prestataires extérieurs. Si toutefois, pour des raisons de rapidité, le prestataire devait acquérir une licence durant la phase de production, ces frais seront reportés sur la facture finale."
        ),
        CGVArticle(
            id: "cgv-4",
            heading: "ART. 4. TARIFS",
            body: "Les tarifs des interventions sont exprimés en CHF et non soumis à la TVA. Ils peuvent évoluer à tout moment en fonction de la politique tarifaire du moment. Le prix de vente retenu correspond à celui accepté sur le devis. Les tarifs applicables sont ceux communiqués au client sur le devis."
        ),
        CGVArticle(
            id: "cgv-5",
            heading: "ART. 5. DÉLAIS, LIVRAISON ET PUBLICATION DU TRAVAIL",
            body: "Les délais ou dates de livraison, qu’ils soient fermes ou non, doivent être stipulés par écrit. À défaut, le prestataire ne saurait être responsable d’un délai imposé par le client non accepté par lui. – Si la collaboration du client est nécessaire à la prestation ou convenue à l’avance, en cas d’attente, le délai sera prolongé d’autant de temps que le client n’aura pas répondu à cet engagement. – Dans le cas d’un retard occasionné par des modifications de la part du client ou des problèmes liés à des produits tiers (logiciels, informatiques…) le délai ou la date de livraison se verront repoussés en conséquence. – Le prestataire ne peut être tenu responsable du non-respect des délais dans tous les cas de force majeure tels que pannes informatiques et autres éléments qui ne sont pas directement de son fait. – Si durant le processus de création et de validation du projet, le client ne donne aucune nouvelle durant un délai de 14 jours sans avoir prévenu par email au préalable, le projet sera considéré comme terminé et une facture sera émise sur la base du temps de travail effectué."
        ),
        CGVArticle(
            id: "cgv-6",
            heading: "ART. 6. MODALITÉS DE PAIEMENT",
            body: "Paiements par virement bancaire. Le paiement est requis dès la livraison du projet et dans un délai maximum de 30 jours nets suivant la date d’émission de la facture, sur le compte IBAN indiqué sur la facture.\nEn cas de non-respect des délais, le prestataire se réserve le droit de facturer, pour les rappels, un intérêt moratoire ainsi que des frais de retard. (réf. CO art. 104, CO art. 106)"
        ),
        CGVArticle(
            id: "cgv-7",
            heading: "ART. 7. RÉCLAMATIONS",
            body: "Le client devra vérifier les livrables remis par le prestataire dans un délai de 14 jours à compter de la date de livraison. Si la prestation comporte des erreurs, le client devra adresser sa réclamation par écrit durant cette même période. Les réclamations se limiteront à des corrections et améliorations à apporter aux livrables. En aucun cas il ne pourra s’agir d’une refonte majeure. Les modifications demandées par le client après validation seront facturées en plus du devis, au tarif en vigueur à la signature du devis. Les demandes de dédommagement de la part du client sont exclues. Passé le délai de 14 jours à compter de la date de livraison, toutes les corrections, adaptations ou mises à jour seront facturées en plus du devis."
        ),
        CGVArticle(
            id: "cgv-8",
            heading: "ART. 8. PROPRIÉTÉS DES RÉALISATIONS",
            body: "La totalité des réalisations et des droits s’y rapportant, objet de la présente commande, demeure la propriété exclusive du prestataire tant que les factures émises ne sont pas payées en totalité par le client, à concurrence du montant global de la commande et des avenants éventuels conclus au cours de la prestation. De façon corollaire, le client deviendra propriétaire de fait des réalisations et des droits cédés à compter du règlement final et soldant de toutes les factures émises dans le cadre de la prestation."
        ),
        CGVArticle(
            id: "cgv-9",
            heading: "ART. 9. COPYRIGHT ET MENTIONS COMMERCIALES",
            body: "Sauf en cas de mention contraire explicite du client, le prestataire se réserve la possibilité d’inclure dans les réalisations, lorsque le support le permet, une mention commerciale discrète indiquant sa contribution."
        ),
        CGVArticle(
            id: "cgv-10",
            heading: "ART. 10. DROIT DE PUBLICITÉ",
            body: "Sauf mention contraire explicite du client, notifiée par email, le prestataire se réserve le droit de mentionner ses réalisations pour le client dans le cadre de ses démarches de prospection commerciale, de communication externe et de publicité. Cette autorisation s’étend aux éléments constitutifs de la réalisation, comprenant sans restriction la présentation publique des contenus textuels et iconographiques."
        ),
        CGVArticle(
            id: "cgv-11",
            heading: "ART. 11. RESPONSABILITÉ",
            body: "Le prestataire ne peut être tenu responsable des erreurs dues à des informations incorrectes, incomplètes ou non remises à temps par le client.\nLe prestataire ne peut être tenu responsable des dommages occasionnés par des virus ou de la perte de données. Sa responsabilité ne peut être engagée à la suite de toute action ou recours de tiers concernant les contenus fournis et diffusés par le client. Le client prend l’entière responsabilité des éléments qu’il fournit.\nLe client s’engage à contrôler le produit livré. Après 14 jours, le produit est considéré comme accepté par le client."
        ),
        CGVArticle(
            id: "cgv-12",
            heading: "ART. 12. FOR JURIDIQUE",
            body: "En cas d’échec d’une procédure amiable, tout litige découlant des présentes conditions générales de prestation de services est soumis au droit suisse et relève de la compétence des tribunaux du siège du prestataire."
        )
    ]
}

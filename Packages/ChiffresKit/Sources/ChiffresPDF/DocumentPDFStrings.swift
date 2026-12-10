import Foundation
import ChiffresCore

/// Localized PDF text strings for French (default), English, and German documents.
public struct DocumentPDFStrings: Sendable {
    public let estimateTitle: String
    public let invoiceTitle: String
    public let quantityHeader: String
    public let unitPriceHeader: String
    public let priceHeader: String
    public let subtotalLabel: String
    public let discountLabel: String
    public let vatLabel: String
    public let totalLabel: String
    public let vatExemptNotice: String
    public let dueDateFormat: String
    public let payableFormat: String
    public let bankLabel: String
    public let ibanLabel: String
    public let bicLabel: String
    public let placeDateLabel: String
    public let clientSignatureLabel: String
    public let datePrefixFormat: String

    public static func forLanguage(_ lang: DocumentLanguage) -> DocumentPDFStrings {
        switch lang {
        case .fr:
            return DocumentPDFStrings(
                estimateTitle: "Offre",
                invoiceTitle: "Facture",
                quantityHeader: "Quantité",
                unitPriceHeader: "Prix unitaire",
                priceHeader: "Prix",
                subtotalLabel: "Sous-total",
                discountLabel: "Rabais",
                vatLabel: "TVA",
                totalLabel: "Total",
                vatExemptNotice: "Les montants indiqués ne sont pas soumis à la TVA",
                dueDateFormat: "Échéance : %@",
                payableFormat: "Payable à %d jours",
                bankLabel: "Banque:",
                ibanLabel: "IBAN:",
                bicLabel: "BIC/SWIFT:",
                placeDateLabel: "Lieu/Date:",
                clientSignatureLabel: "Nom et signature du client:",
                datePrefixFormat: "%@, le %@"
            )
        case .en:
            return DocumentPDFStrings(
                estimateTitle: "Estimate",
                invoiceTitle: "Invoice",
                quantityHeader: "Qty",
                unitPriceHeader: "Unit Price",
                priceHeader: "Amount",
                subtotalLabel: "Subtotal",
                discountLabel: "Discount",
                vatLabel: "VAT",
                totalLabel: "Total",
                vatExemptNotice: "Amounts shown are not subject to VAT",
                dueDateFormat: "Due date: %@",
                payableFormat: "Due within %d days",
                bankLabel: "Bank:",
                ibanLabel: "IBAN:",
                bicLabel: "BIC/SWIFT:",
                placeDateLabel: "Place/Date:",
                clientSignatureLabel: "Client name and signature:",
                datePrefixFormat: "%@, %@"
            )
        case .de:
            return DocumentPDFStrings(
                estimateTitle: "Offerte",
                invoiceTitle: "Rechnung",
                quantityHeader: "Menge",
                unitPriceHeader: "Einzelpreis",
                priceHeader: "Betrag",
                subtotalLabel: "Zwischensumme",
                discountLabel: "Rabatt",
                vatLabel: "MwSt.",
                totalLabel: "Total",
                vatExemptNotice: "Die angegebenen Beträge unterliegen nicht der MwSt.",
                dueDateFormat: "Fällig am: %@",
                payableFormat: "Zahlbar innert %d Tagen",
                bankLabel: "Bank:",
                ibanLabel: "IBAN:",
                bicLabel: "BIC/SWIFT:",
                placeDateLabel: "Ort/Datum:",
                clientSignatureLabel: "Name und Unterschrift Kunde:",
                datePrefixFormat: "%@, den %@"
            )
        }
    }
}

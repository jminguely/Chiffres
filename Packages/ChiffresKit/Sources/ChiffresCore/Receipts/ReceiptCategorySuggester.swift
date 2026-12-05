import Foundation

public enum ReceiptCategorySuggester {
    /// Suggests the most likely expense category based on historical expenses for the same supplier
    /// and a fallback list of Swiss freelance vendor keywords.
    public static func suggestCategory(
        supplierHint: String,
        categories: [ExpenseCategory],
        historicalExpenses: [Expense]
    ) -> String? {
        let active = categories.filter { !$0.archived }
        guard !active.isEmpty else { return nil }
        let activeIds = Set(active.map(\.id))

        let normHint = supplierHint
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))

        // 1. Historical supplier match (strongest signal)
        var scoresByCat: [String: Int] = [:]
        for exp in historicalExpenses where activeIds.contains(exp.categoryId) {
            let normLabel = exp.label
                .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard normLabel.count >= 3 else { continue }
            if normHint.contains(normLabel) {
                scoresByCat[exp.categoryId, default: 0] += 3
            } else {
                let firstWord = normLabel.split(separator: " ").first.map(String.init) ?? ""
                if firstWord.count >= 4 && normHint.contains(firstWord) {
                    scoresByCat[exp.categoryId, default: 0] += 1
                }
            }
        }
        if let top = scoresByCat.max(by: { $0.value < $1.value }) {
            return top.key
        }

        // 2. Swiss freelance keyword rules mapped to default category IDs
        let keywordMap: [(keywords: [String], catId: String)] = [
            (["infomaniak", "apple.com/bill", "icloud", "github", "adobe", "figma", "openai", "anthropic", "aws", "cloudflare", "hetzner", "vercel", "notion", "linear", "1password", "hosting", "saas", "domain"], "cat-software"),
            (["digitec", "galaxus", "interdiscount", "fnac", "apple store", "brack", "hardware", "macbook", "iphone"], "cat-hardware"),
            (["swisscom", "sunrise", "salt", "wingo", "yallo", "telecom", "internet", "mobile"], "cat-telecom"),
            (["cff", "sbb", "ffs", "tpf", "tl ", "tpg", "uber", "parking", "shell", "bp ", "agrola", "migrol", "coop pronto", "essence", "carburant", "train", "billet"], "cat-transport"),
            (["avs", "ahv", "suva", "mobiliere", "axa", "helvetia", "vaudoise", "css", "helsana", "assurance", "versicherung", "caisse de compensation"], "cat-insurance"),
            (["bcf", "ubs", "raiffeisen", "postfinance", "bcv", "stripe", "frais bancaires", "bank"], "cat-bank"),
            (["poste", "post.ch", "papeterie", "office", "ikea", "jumbo", "fournitures"], "cat-office"),
            (["restaurant", "cafe", "bistro", "brasserie", "hotel", "repas", "migros", "coop", "manor", "bakery", "boulangerie"], "cat-representation"),
            (["payot", "orell", "amazon", "formation", "cours", "conference", "book", "livre"], "cat-training")
        ]

        for entry in keywordMap where activeIds.contains(entry.catId) {
            if entry.keywords.contains(where: { normHint.contains($0) }) {
                return entry.catId
            }
        }

        return active.first(where: { $0.id == "cat-other" })?.id ?? active.first?.id
    }
}

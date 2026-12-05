import Foundation
import ChiffresCore

/// Lightweight staging item written by the Share Extension into the shared App Group container.
/// The main iOS app flushes staged items into `.chiffres/receipts/` and `.chiffres/inbox/` on launch/foreground.
public struct StagedShareReceipt: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var createdAt: Date
    public var expenseDate: Date
    public var label: String
    public var amountCHF: String
    public var originalAmount: String?
    public var originalCurrency: String?
    public var categoryId: String?
    public var notes: String
    public var status: ExpenseStatus
    public var originalFilename: String
    public var stagedFileName: String
    public var mimeType: String

    public init(
        id: String = UUID().uuidString,
        createdAt: Date = Date(),
        expenseDate: Date = Date(),
        label: String,
        amountCHF: String = "0",
        originalAmount: String? = nil,
        originalCurrency: String? = nil,
        categoryId: String? = nil,
        notes: String = "",
        status: ExpenseStatus = .needsReview,
        originalFilename: String,
        stagedFileName: String,
        mimeType: String = "application/pdf"
    ) {
        self.id = id
        self.createdAt = createdAt
        self.expenseDate = expenseDate
        self.label = label
        self.amountCHF = amountCHF
        self.originalAmount = originalAmount
        self.originalCurrency = originalCurrency
        self.categoryId = categoryId
        self.notes = notes
        self.status = status
        self.originalFilename = originalFilename
        self.stagedFileName = stagedFileName
        self.mimeType = mimeType
    }
}

public enum AppGroupStaging {
    public static let appGroupIdentifier = "group.ch.minguely.Chiffres"

    public static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier)
    }

    private static var stagingDirURL: URL? {
        guard let root = containerURL else { return nil }
        let dir = root.appendingPathComponent("SharedStaging", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    private static let encoder: JSONEncoder = {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted]
        enc.dateEncodingStrategy = .iso8601
        return enc
    }()

    private static let decoder: JSONDecoder = {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dec
    }()

    /// Persists a staged receipt PDF/image + metadata into the App Group container.
    @discardableResult
    public static func stageReceipt(
        fileData: Data,
        fileExtension: String,
        metadata: StagedShareReceipt
    ) throws -> StagedShareReceipt {
        guard let dir = stagingDirURL else {
            throw NSError(domain: "ChiffresStaging", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "App Group container unavailable."
            ])
        }
        var item = metadata
        let ext = fileExtension.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
        let finalExt = ext.isEmpty ? "pdf" : ext
        item.stagedFileName = "\(item.id).\(finalExt)"

        let fileURL = dir.appendingPathComponent(item.stagedFileName)
        let metaURL = dir.appendingPathComponent("\(item.id).json")
        try fileData.write(to: fileURL, options: .atomic)
        let jsonData = try encoder.encode(item)
        try jsonData.write(to: metaURL, options: .atomic)
        return item
    }

    public static func loadPendingItems() -> [(meta: StagedShareReceipt, fileData: Data)] {
        guard let dir = stagingDirURL else { return [] }
        let fm = FileManager.default
        let urls = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        var results: [(StagedShareReceipt, Data)] = []
        for url in urls where url.pathExtension.lowercased() == "json" {
            guard let jsonData = try? Data(contentsOf: url),
                  let meta = try? decoder.decode(StagedShareReceipt.self, from: jsonData) else { continue }
            let fileURL = dir.appendingPathComponent(meta.stagedFileName)
            guard let data = try? Data(contentsOf: fileURL) else { continue }
            results.append((meta, data))
        }
        return results.sorted { $0.0.createdAt < $1.0.createdAt }
    }

    public static func removeStagedItem(id: String, stagedFileName: String) {
        guard let dir = stagingDirURL else { return }
        try? FileManager.default.removeItem(at: dir.appendingPathComponent("\(id).json"))
        try? FileManager.default.removeItem(at: dir.appendingPathComponent(stagedFileName))
    }
}

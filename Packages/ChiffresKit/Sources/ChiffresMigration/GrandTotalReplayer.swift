import Foundation
import CryptoKit
import ChiffresCore

/// Represents a fully replayed entity state from GrandTotal's StorageKit event-sourced JSON files.
public struct GrandTotalEntity: Sendable {
    public let kind: String
    public let uuid: String
    public let fields: [String: GTValue]
    public let contentHash: String
    public let entityDirURL: URL

    public var refKey: String { "\(kind)/\(uuid)" }

    public func string(_ key: String) -> String? {
        fields[key]?.stringValue
    }

    public func bool(_ key: String) -> Bool {
        fields[key]?.boolValue ?? false
    }

    public func int(_ key: String) -> Int? {
        fields[key]?.intValue
    }

    public func decimal(_ key: String) -> Decimal {
        Decimal.parse(fields[key]?.stringValue)
    }

    public func date(_ key: String) -> Date? {
        guard let s = fields[key]?.stringValue else { return nil }
        return GrandTotalDateParser.parse(s)
    }

    public func refs(_ key: String) -> [String] {
        fields[key]?.arrayValue ?? []
    }

    public func firstRef(_ key: String) -> String? {
        refs(key).first
    }

    public func firstRefUUID(_ key: String) -> String? {
        firstRef(key)?.components(separatedBy: "/").last
    }
}

public enum GTValue: Sendable, Hashable {
    case string(String)
    case bool(Bool)
    case number(Double)
    case array([String])
    case null

    public var stringValue: String? {
        switch self {
        case .string(let s): return s
        case .number(let d):
            if d.rounded() == d && abs(d) < 1e15 { return String(Int64(d)) }
            return String(d)
        case .bool(let b): return b ? "1" : "0"
        case .array, .null: return nil
        }
    }

    public var boolValue: Bool? {
        switch self {
        case .bool(let b): return b
        case .number(let d): return d != 0
        case .string(let s): return s == "1" || s.lowercased() == "true"
        case .array, .null: return nil
        }
    }

    public var intValue: Int? {
        switch self {
        case .number(let d): return Int(d)
        case .string(let s): return Int(s)
        case .bool(let b): return b ? 1 : 0
        case .array, .null: return nil
        }
    }

    public var arrayValue: [String]? {
        switch self {
        case .array(let arr): return arr
        case .string(let s): return [s]
        default: return nil
        }
    }
}

public enum GrandTotalDateParser {
    public static func parse(_ string: String) -> Date? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let formats = [
            "yyyy-MM-dd'T'HH:mm:ss.SSSZ",
            "yyyy-MM-dd'T'HH:mm:ssZ",
            "yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX",
            "yyyy-MM-dd'T'HH:mm:ssXXXXX",
            "yyyy-MM-dd"
        ]
        for fmt in formats {
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.dateFormat = fmt
            if let date = df.date(from: trimmed) {
                return date
            }
        }
        return nil
    }
}

public struct GrandTotalSnapshot: Sendable {
    public let sourceURL: URL
    public let entitiesByKind: [String: [String: GrandTotalEntity]]

    public func all(_ kind: String) -> [GrandTotalEntity] {
        Array((entitiesByKind[kind] ?? [:]).values)
    }

    public func entity(kind: String, uuid: String) -> GrandTotalEntity? {
        entitiesByKind[kind]?[uuid]
    }

    public func entity(ref: String) -> GrandTotalEntity? {
        let parts = ref.split(separator: "/", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return nil }
        return entity(kind: parts[0], uuid: parts[1])
    }
}

/// Pure-Swift event-log replayer for `.grandtotal` StorageKit packages.
public enum GrandTotalReplayer {
    public static let supportedKinds = [
        "Profile", "Currency", "ClientGroup", "PaymentType", "Language",
        "CustomField", "CustomValue", "Layout", "LayoutStorage",
        "Client", "Project", "CatalogItem",
        "Estimate", "Invoice",
        "Cost", "Group", "Title", "SubTotal", "DynamicCost", "Note", "PageBreak",
        "Payment", "FollowUp", "FollowUpType", "Transcript", "SendableStorage"
    ]

    public static func loadSnapshot(from bundleURL: URL) throws -> GrandTotalSnapshot {
        let entitiesRoot = bundleURL.appendingPathComponent("Entities", isDirectory: true)
        let fm = FileManager.default
        guard fm.fileExists(atPath: entitiesRoot.path) else {
            throw NSError(
                domain: "ChiffresMigration",
                code: 100,
                userInfo: [NSLocalizedDescriptionKey: "Invalid GrandTotal package: missing Entities/ folder at \(bundleURL.path)"]
            )
        }

        var result: [String: [String: GrandTotalEntity]] = [:]

        for kind in supportedKinds {
            let kindURL = entitiesRoot.appendingPathComponent(kind, isDirectory: true)
            guard fm.fileExists(atPath: kindURL.path) else { continue }
            let uuidDirs = (try? fm.contentsOfDirectory(at: kindURL, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []

            var kindMap: [String: GrandTotalEntity] = [:]
            for uuidDir in uuidDirs {
                let isDir = (try? uuidDir.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                guard isDir else { continue }
                let uuid = uuidDir.lastPathComponent
                if let entity = try replayEntity(kind: kind, uuid: uuid, dirURL: uuidDir) {
                    kindMap[uuid] = entity
                }
            }
            result[kind] = kindMap
        }

        return GrandTotalSnapshot(sourceURL: bundleURL, entitiesByKind: result)
    }

    private static func replayEntity(kind: String, uuid: String, dirURL: URL) throws -> GrandTotalEntity? {
        let fm = FileManager.default
        let files = ((try? fm.contentsOfDirectory(atPath: dirURL.path)) ?? [])
            .filter { $0.hasSuffix(".json") }
            .sorted()
        guard !files.isEmpty else { return nil }

        var fields: [String: GTValue] = [:]
        var isDeleted = false
        var hashInput = Data()

        for filename in files {
            let fileURL = dirURL.appendingPathComponent(filename)
            let data = try Data(contentsOf: fileURL)
            hashInput.append(filename.data(using: .utf8) ?? Data())
            hashInput.append(data)

            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            if let typeStr = json["type"] as? String, typeStr == "delete" {
                isDeleted = true
                continue
            }
            guard let payload = json["payload"] as? [String: Any] else { continue }

            for (key, rawVal) in payload {
                guard let dict = rawVal as? [String: Any] else { continue }
                if let ordered = dict["orderedValues"] as? [String] {
                    fields[key] = .array(ordered)
                } else if dict["addedValues"] != nil || dict["removedValues"] != nil {
                    var current = fields[key]?.arrayValue ?? []
                    if let removed = dict["removedValues"] as? [String] {
                        current.removeAll { removed.contains($0) }
                    }
                    if let added = dict["addedValues"] as? [String] {
                        for item in added where !current.contains(item) {
                            current.append(item)
                        }
                    }
                    fields[key] = .array(current)
                } else if let val = dict["value"] {
                    fields[key] = parseValue(val)
                } else if dict.isEmpty {
                    fields[key] = .null
                }
            }
        }

        if isDeleted { return nil }

        let digest = SHA256.hash(data: hashInput)
        let hexHash = digest.map { String(format: "%02x", $0) }.joined()
        return GrandTotalEntity(kind: kind, uuid: uuid, fields: fields, contentHash: hexHash, entityDirURL: dirURL)
    }

    private static func parseValue(_ any: Any) -> GTValue {
        if let arr = any as? [String] { return .array(arr) }
        if let str = any as? String { return .string(str) }
        if let num = any as? NSNumber {
            // Distinguish Bool vs Number via CFBooleanGetTypeID
            if CFGetTypeID(num) == CFBooleanGetTypeID() {
                return .bool(num.boolValue)
            }
            return .number(num.doubleValue)
        }
        return .null
    }

    /// Reads a frozen PDF blob referenced by a `SendableStorage` entity.
    public static func readSendablePDF(storageEntity: GrandTotalEntity) -> Data? {
        guard let blobId = storageEntity.string("data"), !blobId.isEmpty else { return nil }
        let blobURL = storageEntity.entityDirURL
            .appendingPathComponent("Data", isDirectory: true)
            .appendingPathComponent(blobId)
        guard let data = try? Data(contentsOf: blobURL), data.starts(with: Data("%PDF".utf8)) else {
            return nil
        }
        return data
    }

    /// Extracts embedded vector PDF assets (logo & handwritten signature) from `LayoutStorage` binary plists.
    public static func extractLayoutAssets(snapshot: GrandTotalSnapshot) -> (logoPDF: Data?, signaturePDF: Data?) {
        var pdfBlobs: [Data] = []
        var seenHashes = Set<String>()

        for storage in snapshot.all("LayoutStorage") {
            guard let blobId = storage.string("data"), !blobId.isEmpty else { continue }
            let blobURL = storage.entityDirURL
                .appendingPathComponent("Data", isDirectory: true)
                .appendingPathComponent(blobId)
            guard let rawData = try? Data(contentsOf: blobURL),
                  let plist = try? PropertyListSerialization.propertyList(from: rawData, format: nil) as? [String: Any],
                  let objects = plist["$objects"] as? [Any]
            else { continue }

            for obj in objects {
                var candidate: Data? = nil
                if let d = obj as? Data, d.starts(with: Data("%PDF".utf8)) {
                    candidate = d
                } else if let dict = obj as? [String: Any], let d = dict["NS.data"] as? Data, d.starts(with: Data("%PDF".utf8)) {
                    candidate = d
                }
                if let pdf = candidate {
                    let h = SHA256.hash(data: pdf).map { String(format: "%02x", $0) }.joined()
                    if seenHashes.insert(h).inserted {
                        pdfBlobs.append(pdf)
                    }
                }
            }
        }

        // Smaller vector PDF (~14 KB) is the square logo; larger (~75 KB) is the signature vector graphic.
        let sorted = pdfBlobs.sorted { $0.count < $1.count }
        let logo = sorted.first
        let signature = sorted.count >= 2 ? sorted.last : nil
        return (logo, signature)
    }

    /// Extracts bank name / condition text stored inside a PaymentType NSKeyedArchiver blob.
    public static func extractPaymentTypeNote(entity: GrandTotalEntity) -> String? {
        guard let blobId = entity.string("conditions"), !blobId.isEmpty else { return nil }
        let blobURL = entity.entityDirURL
            .appendingPathComponent("Data", isDirectory: true)
            .appendingPathComponent(blobId)
        guard let rawData = try? Data(contentsOf: blobURL),
              let plist = try? PropertyListSerialization.propertyList(from: rawData, format: nil) as? [String: Any],
              let objects = plist["$objects"] as? [Any]
        else { return nil }

        let strings = objects.compactMap { $0 as? String }.filter {
            !$0.isEmpty && $0 != "$null" && !$0.hasPrefix("NS")
        }
        return strings.first
    }
}

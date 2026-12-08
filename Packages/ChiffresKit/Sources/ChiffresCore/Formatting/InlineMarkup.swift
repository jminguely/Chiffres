import Foundation

/// A contiguous span of inline-formatted text used in line item descriptions and catalog notes.
public struct InlineMarkupRun: Hashable, Sendable {
    public var text: String
    public var isBold: Bool
    public var isItalic: Bool
    public var isUnderline: Bool

    public init(
        text: String,
        isBold: Bool = false,
        isItalic: Bool = false,
        isUnderline: Bool = false
    ) {
        self.text = text
        self.isBold = isBold
        self.isItalic = isItalic
        self.isUnderline = isUnderline
    }

    public var isPlain: Bool {
        !isBold && !isItalic && !isUnderline
    }
}

/// Parses, normalizes, and serializes the clean inline HTML subset (`<b>`, `<i>`, `<u>`, `\n`)
/// used for line-item and catalog descriptions, while tolerantly cleaning legacy GrandTotal HTML.
public enum InlineMarkup {
    /// Parses raw markup (including legacy GrandTotal `<br>`, `<strong>`, `<em>`, `&amp;`, `&nbsp;`,
    /// malformed nesting, or stray HTML tags) into merged styled runs.
    public static func parse(_ raw: String) -> [InlineMarkupRun] {
        guard !raw.isEmpty else { return [] }

        var preprocessed = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "(?i)<br\\s*/?>\\n?", with: "\n", options: .regularExpression)
            .replacingOccurrences(of: "(?i)</(?:p|div|li)>\\n?(?=.)", with: "\n", options: .regularExpression)
            .replacingOccurrences(of: "(?i)<li(?:\\s[^>]*)?>\\s*(?!•)", with: "• ", options: .regularExpression)

        // Strip trailing block-closing tag if nothing remains after it
        preprocessed = preprocessed.replacingOccurrences(
            of: "(?i)</(?:p|div|li)>\\n?$",
            with: "",
            options: .regularExpression
        )

        var rawRuns: [InlineMarkupRun] = []
        var boldDepth = 0
        var italicDepth = 0
        var underlineDepth = 0

        var buffer = ""
        var idx = preprocessed.startIndex

        func flushBuffer() {
            guard !buffer.isEmpty else { return }
            let decoded = decodeEntities(buffer)
            buffer.removeAll(keepingCapacity: true)
            guard !decoded.isEmpty else { return }
            rawRuns.append(InlineMarkupRun(
                text: decoded,
                isBold: boldDepth > 0,
                isItalic: italicDepth > 0,
                isUnderline: underlineDepth > 0
            ))
        }

        while idx < preprocessed.endIndex {
            let ch = preprocessed[idx]
            if ch == "<", let tagResult = matchHTMLTag(in: preprocessed, from: idx) {
                flushBuffer()
                switch tagResult.tagName {
                case "b", "strong":
                    boldDepth += 1
                case "/b", "/strong":
                    boldDepth = max(0, boldDepth - 1)
                case "i", "em":
                    italicDepth += 1
                case "/i", "/em":
                    italicDepth = max(0, italicDepth - 1)
                case "u":
                    underlineDepth += 1
                case "/u":
                    underlineDepth = max(0, underlineDepth - 1)
                default:
                    // Ignore any unsupported HTML tag cleanly
                    break
                }
                idx = tagResult.nextIndex
            } else {
                buffer.append(ch)
                idx = preprocessed.index(after: idx)
            }
        }
        flushBuffer()

        return mergeAdjacent(rawRuns)
    }

    /// Serializes styled runs back into canonical markup (`<b>`, `<i>`, `<u>`, `\n`).
    public static func serialize(_ runs: [InlineMarkupRun]) -> String {
        let trimmedNewlines = splitBoundaryNewlines(from: mergeAdjacent(runs))
        let merged = mergeAdjacent(trimmedNewlines)
        guard !merged.isEmpty else { return "" }

        let needsEscaping = merged.contains {
            !$0.isPlain || $0.text.contains("<") || $0.text.contains(">")
        }

        var output = ""
        for run in merged {
            let body = needsEscaping ? escapeEntities(run.text) : run.text
            var prefix = ""
            var suffix = ""
            if run.isBold { prefix += "<b>"; suffix = "</b>" + suffix }
            if run.isItalic { prefix += "<i>"; suffix = "</i>" + suffix }
            if run.isUnderline { prefix += "<u>"; suffix = "</u>" + suffix }
            output += prefix + body + suffix
        }
        return output
    }

    /// Normalizes legacy or messy HTML into canonical clean markup.
    public static func normalize(_ raw: String) -> String {
        serialize(parse(raw))
    }

    /// Strips all markup and returns plain human-readable text (for compact single-line previews).
    public static func plainText(from raw: String) -> String {
        parse(raw).map(\.text).joined()
    }

    // MARK: - Internal Helpers

    private static func mergeAdjacent(_ runs: [InlineMarkupRun]) -> [InlineMarkupRun] {
        var result: [InlineMarkupRun] = []
        for run in runs where !run.text.isEmpty {
            if let last = result.last,
               last.isBold == run.isBold,
               last.isItalic == run.isItalic,
               last.isUnderline == run.isUnderline {
                result[result.count - 1].text += run.text
            } else {
                result.append(run)
            }
        }
        return result
    }

    /// Ensures styled spans never start or end on bare `\n` characters (e.g. `<b>Title\n</b>` -> `<b>Title</b>\n`).
    private static func splitBoundaryNewlines(from runs: [InlineMarkupRun]) -> [InlineMarkupRun] {
        var output: [InlineMarkupRun] = []
        for run in runs {
            if run.isPlain {
                output.append(run)
                continue
            }
            var start = run.text.startIndex
            var end = run.text.endIndex
            while start < end && run.text[start] == "\n" {
                start = run.text.index(after: start)
            }
            while end > start && run.text[run.text.index(before: end)] == "\n" {
                end = run.text.index(before: end)
            }
            if start > run.text.startIndex {
                output.append(InlineMarkupRun(text: String(run.text[run.text.startIndex..<start])))
            }
            if start < end {
                output.append(InlineMarkupRun(
                    text: String(run.text[start..<end]),
                    isBold: run.isBold,
                    isItalic: run.isItalic,
                    isUnderline: run.isUnderline
                ))
            }
            if end < run.text.endIndex {
                output.append(InlineMarkupRun(text: String(run.text[end..<run.text.endIndex])))
            }
        }
        return output
    }

    private struct TagMatch {
        let tagName: String
        let nextIndex: String.Index
    }

    private static func matchHTMLTag(in source: String, from ltIndex: String.Index) -> TagMatch? {
        let afterLT = source.index(after: ltIndex)
        guard afterLT < source.endIndex else { return nil }

        // Handle HTML comment <!-- ... -->
        if source[afterLT...].hasPrefix("!--") {
            if let closeRange = source.range(of: "-->", range: afterLT..<source.endIndex) {
                return TagMatch(tagName: "!--", nextIndex: closeRange.upperBound)
            }
            return nil
        }

        // Scan up to '>' on same line without encountering another '<'
        var cursor = afterLT
        var closeGT: String.Index?
        while cursor < source.endIndex {
            let ch = source[cursor]
            if ch == ">" {
                closeGT = cursor
                break
            }
            if ch == "<" || ch == "\n" {
                return nil
            }
            cursor = source.index(after: cursor)
        }
        guard let gt = closeGT else { return nil }

        let inside = source[afterLT..<gt].trimmingCharacters(in: .whitespaces)
        guard !inside.isEmpty else { return nil }

        // First token must be /?[A-Za-z][A-Za-z0-9]*
        var nameEnd = inside.startIndex
        var isClosing = false
        if inside[nameEnd] == "/" {
            isClosing = true
            nameEnd = inside.index(after: nameEnd)
        }
        guard nameEnd < inside.endIndex, inside[nameEnd].isASCII && inside[nameEnd].isLetter else {
            return nil
        }
        while nameEnd < inside.endIndex {
            let c = inside[nameEnd]
            if c.isASCII && (c.isLetter || c.isNumber) {
                nameEnd = inside.index(after: nameEnd)
            } else {
                break
            }
        }
        // Character right after tag name (if any) must be whitespace or '/'
        if nameEnd < inside.endIndex {
            let trailing = inside[nameEnd]
            guard trailing.isWhitespace || trailing == "/" else { return nil }
        }

        let rawName = inside[inside.startIndex..<nameEnd].lowercased()
        let normalizedName = isClosing ? "/\(rawName.dropFirst())" : rawName
        return TagMatch(tagName: normalizedName, nextIndex: source.index(after: gt))
    }

    private static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        return text
            .replacingOccurrences(of: "&nbsp;", with: " ", options: .caseInsensitive)
            .replacingOccurrences(of: "&#160;", with: " ")
            .replacingOccurrences(of: "&quot;", with: "\"", options: .caseInsensitive)
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'", options: .caseInsensitive)
            .replacingOccurrences(of: "&lt;", with: "<", options: .caseInsensitive)
            .replacingOccurrences(of: "&gt;", with: ">", options: .caseInsensitive)
            .replacingOccurrences(of: "&amp;", with: "&", options: .caseInsensitive)
    }

    private static func escapeEntities(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}

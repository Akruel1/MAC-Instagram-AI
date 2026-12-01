import Foundation

/// Lightweight Markdown block parser for chat rendering.
/// Inline spans use Foundation's Markdown; blocks are structured for SwiftUI layout.
/// HTML/script tags are stripped — never executed.
public struct MarkdownDocument: Equatable, Sendable {
    public enum Block: Equatable, Sendable {
        case heading(level: Int, text: String)
        case paragraph(String)
        case bulletedList([String])
        case numberedList([String])
        case codeBlock(language: String?, code: String)
        case blockQuote([String])
        case thematicBreak
        /// GitHub Flavored Markdown table (headers + body rows). Cells keep inline markdown.
        case table(headers: [String], alignments: [TableAlignment], rows: [[String]])
    }

    public enum TableAlignment: String, Equatable, Sendable {
        case left
        case center
        case right
    }

    public var blocks: [Block]

    public init(blocks: [Block]) {
        self.blocks = blocks
    }

    public static func parse(_ raw: String) -> MarkdownDocument {
        let sanitized = sanitize(raw)
        var blocks: [Block] = []
        let lines = sanitized.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")

        var index = 0
        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                index += 1
                continue
            }

            if trimmed.hasPrefix("```") {
                let language = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var codeLines: [String] = []
                index += 1
                while index < lines.count, !lines[index].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    codeLines.append(lines[index])
                    index += 1
                }
                if index < lines.count { index += 1 }
                blocks.append(.codeBlock(
                    language: language.isEmpty ? nil : language,
                    code: codeLines.joined(separator: "\n")
                ))
                continue
            }

            if let table = parseTable(lines: lines, start: index) {
                blocks.append(table.block)
                index = table.nextIndex
                continue
            }

            if trimmed == "---" || trimmed == "***" || trimmed == "___" {
                blocks.append(.thematicBreak)
                index += 1
                continue
            }

            if let heading = parseHeading(trimmed) {
                blocks.append(heading)
                index += 1
                continue
            }

            if trimmed.hasPrefix(">") {
                var quoteLines: [String] = []
                while index < lines.count {
                    let q = lines[index].trimmingCharacters(in: .whitespaces)
                    if q.hasPrefix(">") {
                        quoteLines.append(String(q.dropFirst()).trimmingCharacters(in: .whitespaces))
                        index += 1
                    } else if q.isEmpty, index + 1 < lines.count,
                              lines[index + 1].trimmingCharacters(in: .whitespaces).hasPrefix(">") {
                        quoteLines.append("")
                        index += 1
                    } else {
                        break
                    }
                }
                blocks.append(.blockQuote(quoteLines))
                continue
            }

            if isBullet(trimmed) {
                var items: [String] = []
                while index < lines.count, isBullet(lines[index].trimmingCharacters(in: .whitespaces)) {
                    items.append(bulletText(lines[index].trimmingCharacters(in: .whitespaces)))
                    index += 1
                }
                blocks.append(.bulletedList(items))
                continue
            }

            if isNumbered(trimmed) {
                var items: [String] = []
                while index < lines.count, isNumbered(lines[index].trimmingCharacters(in: .whitespaces)) {
                    items.append(numberedText(lines[index].trimmingCharacters(in: .whitespaces)))
                    index += 1
                }
                blocks.append(.numberedList(items))
                continue
            }

            var paragraphLines: [String] = [trimmed]
            index += 1
            while index < lines.count {
                let next = lines[index]
                let nextTrimmed = next.trimmingCharacters(in: .whitespaces)
                if nextTrimmed.isEmpty
                    || nextTrimmed.hasPrefix("```")
                    || nextTrimmed == "---" || nextTrimmed == "***" || nextTrimmed == "___"
                    || parseHeading(nextTrimmed) != nil
                    || nextTrimmed.hasPrefix(">")
                    || isBullet(nextTrimmed)
                    || isNumbered(nextTrimmed)
                    || looksLikeTableRow(nextTrimmed) {
                    break
                }
                paragraphLines.append(nextTrimmed)
                index += 1
            }
            blocks.append(.paragraph(paragraphLines.joined(separator: "\n")))
        }

        if blocks.isEmpty, !sanitized.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            blocks = [.paragraph(sanitized.trimmingCharacters(in: .whitespacesAndNewlines))]
        }
        return MarkdownDocument(blocks: blocks)
    }

    /// Strips HTML-like tags so model output cannot inject markup/scripts into the UI.
    public static func sanitize(_ raw: String) -> String {
        var result = raw
        // Remove script/style blocks entirely.
        let patterns = [
            #"(?is)<script\b[^>]*>.*?</script>"#,
            #"(?is)<style\b[^>]*>.*?</style>"#,
            #"(?i)<[^>]+>"#
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let range = NSRange(result.startIndex..<result.endIndex, in: result)
                result = regex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: "")
            }
        }
        return result
    }

    public static func isBlankForDisplay(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func parseHeading(_ line: String) -> Block? {
        guard line.hasPrefix("#") else { return nil }
        var level = 0
        for ch in line {
            if ch == "#" { level += 1 } else { break }
        }
        guard (1...6).contains(level) else { return nil }
        let rest = line.dropFirst(level)
        guard rest.first == " " || rest.isEmpty else { return nil }
        let text = rest.trimmingCharacters(in: .whitespaces)
        return .heading(level: level, text: text)
    }

    private static func looksLikeTableRow(_ line: String) -> Bool {
        line.contains("|") && !line.hasPrefix("```")
    }

    private static func parseTable(lines: [String], start: Int) -> (block: Block, nextIndex: Int)? {
        guard start + 1 < lines.count else { return nil }
        let headerLine = lines[start].trimmingCharacters(in: .whitespaces)
        let sepLine = lines[start + 1].trimmingCharacters(in: .whitespaces)
        guard looksLikeTableRow(headerLine), isTableSeparator(sepLine) else { return nil }

        let headers = splitTableCells(headerLine)
        guard !headers.isEmpty else { return nil }
        let alignments = parseAlignments(sepLine, columnCount: headers.count)

        var rows: [[String]] = []
        var index = start + 2
        while index < lines.count {
            let rowLine = lines[index].trimmingCharacters(in: .whitespaces)
            if rowLine.isEmpty || !looksLikeTableRow(rowLine) || isTableSeparator(rowLine) { break }
            var cells = splitTableCells(rowLine)
            if cells.count < headers.count {
                cells.append(contentsOf: Array(repeating: "", count: headers.count - cells.count))
            } else if cells.count > headers.count {
                cells = Array(cells.prefix(headers.count))
            }
            rows.append(cells)
            index += 1
        }
        return (.table(headers: headers, alignments: alignments, rows: rows), index)
    }

    private static func isTableSeparator(_ line: String) -> Bool {
        let cells = splitTableCells(line)
        guard !cells.isEmpty else { return false }
        return cells.allSatisfy { cell in
            let cleaned = cell.replacingOccurrences(of: ":", with: "").trimmingCharacters(in: .whitespaces)
            return !cleaned.isEmpty && cleaned.allSatisfy { $0 == "-" }
        }
    }

    private static func splitTableCells(_ line: String) -> [String] {
        var raw = line.trimmingCharacters(in: .whitespaces)
        if raw.hasPrefix("|") { raw.removeFirst() }
        if raw.hasSuffix("|") { raw.removeLast() }
        return raw.split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func parseAlignments(_ separator: String, columnCount: Int) -> [TableAlignment] {
        let cells = splitTableCells(separator)
        var alignments: [TableAlignment] = cells.map { cell in
            let trimmed = cell.trimmingCharacters(in: .whitespaces)
            let left = trimmed.hasPrefix(":")
            let right = trimmed.hasSuffix(":")
            if left && right { return .center }
            if right { return .right }
            return .left
        }
        while alignments.count < columnCount { alignments.append(.left) }
        if alignments.count > columnCount { alignments = Array(alignments.prefix(columnCount)) }
        return alignments
    }

    private static func isBullet(_ line: String) -> Bool {
        line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("+ ")
    }

    private static func bulletText(_ line: String) -> String {
        String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)
    }

    private static func isNumbered(_ line: String) -> Bool {
        guard let dot = line.firstIndex(of: ".") else { return false }
        let num = line[line.startIndex..<dot]
        guard !num.isEmpty, num.allSatisfy(\.isNumber) else { return false }
        let after = line[dot...].dropFirst()
        return after.first == " "
    }

    private static func numberedText(_ line: String) -> String {
        guard let dot = line.firstIndex(of: ".") else { return line }
        return line[line.index(after: dot)...].trimmingCharacters(in: .whitespaces)
    }
}

public enum ChatComposerKeyAction: Equatable, Sendable {
    case send
    case insertNewline
    case ignore
}

/// Pure keyboard policy for the chat composer (testable without AppKit).
public enum ChatComposerKeyPolicy: Sendable {
    public static func action(
        key: ChatComposerKey,
        modifiers: ChatComposerModifiers,
        draft: String,
        isBusy: Bool,
        isComposing: Bool
    ) -> ChatComposerKeyAction {
        if isComposing { return .ignore }
        switch key {
        case .escape:
            return .ignore
        case .return:
            if modifiers.contains(.shift) {
                return .insertNewline
            }
            if modifiers.contains(.command) || modifiers.isEmpty || modifiers == [.command] {
                let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                if isBusy || trimmed.isEmpty { return .ignore }
                return .send
            }
            return .ignore
        }
    }

    public static func canSubmit(draft: String, isBusy: Bool, isComposing: Bool) -> Bool {
        !isBusy && !isComposing && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public enum ChatComposerKey: Equatable, Sendable {
    case `return`
    case escape
}

public struct ChatComposerModifiers: OptionSet, Equatable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let shift = ChatComposerModifiers(rawValue: 1 << 0)
    public static let command = ChatComposerModifiers(rawValue: 1 << 1)
}

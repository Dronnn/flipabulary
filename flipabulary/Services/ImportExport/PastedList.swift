import Foundation

/// A list as it is copied out of a chat, a note or Quizlet, made into plain rows.
enum PastedList {
    static func rows(from text: String) -> String {
        var lines = CSVParser.stripBOM(text).components(separatedBy: .newlines)
        if let fenced = fenced(lines) { lines = fenced }
        if let table = markdownTable(lines) { return table }
        let isTable = startAtHeader(&lines)
        if !isTable, let pairs = pairs(lines) { return pairs }
        return lines.map(straightQuotes).joined(separator: "\n")
    }

    /// Chats put the table into a block of code and talk around it.
    private static func fenced(_ lines: [String]) -> [String]? {
        var blocks: [[String]] = [], current: [String]?
        for line in lines {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                if let block = current { blocks.append(block) }
                current = current == nil ? [] : nil
            } else {
                current?.append(line)
            }
        }
        // Cut off before the end.
        if let current { blocks.append(current) }
        blocks.removeAll { $0.allSatisfy { $0.allSatisfy(\.isWhitespace) } }
        guard let longest = blocks.max(by: { $0.count < $1.count }) else { return nil }
        // A long list comes in several blocks of the same form; a block of another form is talk.
        func form(_ block: [String]) -> (columns: Int, delimiter: CSVDelimiter) {
            let table = CSVParser.parse(straightQuotes(block.first { !$0.allSatisfy(\.isWhitespace) } ?? ""))
            return (table.rows.first?.count ?? 0, table.delimiter)
        }
        let wanted = form(longest)
        let header = longest.first { !$0.allSatisfy(\.isWhitespace) }
        var rows: [String] = []
        for block in blocks where form(block) == wanted {
            // The names of the columns once.
            rows += rows.isEmpty ? block : block.filter { $0 != header || !isHeader($0) }
        }
        return rows
    }

    private static func markdownTable(_ lines: [String]) -> String? {
        let rows = lines.map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.hasPrefix("|") && $0.dropFirst().contains("|") }
        guard rows.count > 1 else { return nil }
        return rows.compactMap { row -> String? in
            var cells = row.replacingOccurrences(of: "\\|", with: "\u{1}").components(separatedBy: "|").dropFirst().map { cell in
                cell.replacingOccurrences(of: "\u{1}", with: "|").replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespaces)
            }
            if row.hasSuffix("|") { cells.removeLast() }
            // The line under the names of the columns.
            guard !cells.allSatisfy({ !$0.isEmpty && $0.allSatisfy { "-: ".contains($0) } }) else { return nil }
            return cells.map { CSVWriter.escape($0.replacingOccurrences(of: "\t", with: " ")) }.joined(separator: ",")
        }.joined(separator: "\n")
    }

    private static func isHeader(_ line: String) -> Bool {
        let row = CSVParser.parse(straightQuotes(line)).rows.first ?? []
        guard (2...12).contains(row.count), row.allSatisfy({ $0.count <= 40 }) else { return false }
        let names = ImportField.columns(named: row)
        return names[.word] != nil && names[.translation] != nil
    }

    /// The words of the chat before our header and after the table. False without a header.
    private static func startAtHeader(_ lines: inout [String]) -> Bool {
        guard let start = lines.firstIndex(where: isHeader) else { return false }
        let delimiter = CSVParser.detectDelimiter(in: lines[start]).rawValue
        lines.removeFirst(start)
        // "Good luck!" is no word, the second line of a cell in quotes is one.
        var end = 0, inQuotes = false
        for (index, line) in lines.enumerated() {
            if inQuotes || line.contains(delimiter) { end = index + 1 }
            if !straightQuotes(line).count(where: { $0 == "\"" }).isMultiple(of: 2) { inQuotes.toggle() }
        }
        // A quote that never ends is a slip.
        if inQuotes { end = (lines.lastIndex { $0.contains(delimiter) } ?? 0) + 1 }
        lines = Array(lines.prefix(end))
        return true
    }

    /// "1. ladder - лестница", also with a longer dash, a colon or an equals sign.
    private static func pairs(_ lines: [String]) -> String? {
        let lines = lines.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard !lines.isEmpty, !lines.contains(where: { $0.contains("\t") || $0.hasPrefix("\"") }) else { return nil }
        let clean = lines.map { $0.replacingOccurrences(of: #"^(\d+[.)]|[-*•–—])\s+"#, with: "", options: .regularExpression) }
        for separator in [#"\s+[-–—=]\s+"#, #"\s*:\s+"#] {
            let split = clean.map { line -> String? in
                guard let range = line.range(of: separator, options: .regularExpression), range.lowerBound > line.startIndex, range.upperBound < line.endIndex else { return nil }
                return line[..<range.lowerBound] + "\t" + line[range.upperBound...]
            }
            // A few words in between may have no translation, but not half of them.
            if split.compactMap({ $0 }).count * 10 >= clean.count * 7 { return zip(split, clean).map { $0 ?? $1 + "\t" }.joined(separator: "\n") }
        }
        // Signs before the words go, the rest is read like a file.
        return clean == lines ? nil : clean.joined(separator: "\n")
    }

    /// Phones and chats turn "ladder" into “ladder”; only quotes around a whole value are changed.
    private static func straightQuotes(_ line: String) -> String {
        guard line.range(of: #"^\s*[“„«].*[”“»]\s*[,;\t]\s*[“„«]"#, options: .regularExpression) != nil else { return line }
        return line
            .replacingOccurrences(of: #"(^|[,;\t])\s*[“„«]"#, with: "$1\"", options: .regularExpression)
            .replacingOccurrences(of: #"[”“»]\s*(?=[,;\t]|$)"#, with: "\"", options: .regularExpression)
    }
}

extension ImportExportService {
    /// `name`: of the new stack.
    static func parsePasted(_ text: String, name: String) throws -> ImportPlan {
        var plan = try parseCSV(data: Data(PastedList.rows(from: text).utf8), fileName: L10n.text("Pasted text"))
        if !plan.usesDeckNames { plan.newStackName = String(name.prefix(60)) }
        return plan
    }
}

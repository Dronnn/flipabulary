import Foundation

enum CSVDelimiter: Character, CaseIterable, Sendable {
    case comma = ","
    case tab = "\t"
    case semicolon = ";"
    case pipe = "|"

    var displayName: String {
        switch self {
        case .comma: "comma"
        case .tab: "tab"
        case .semicolon: "semicolon"
        case .pipe: "pipe"
        }
    }
}

struct CSVTable: Equatable, Sendable {
    var rows: [[String]]
    var delimiter: CSVDelimiter
}

enum CSVParser {
    static func parse(_ text: String, delimiter known: CSVDelimiter? = nil) -> CSVTable {
        let cleaned = stripBOM(text)
        let delimiter = known ?? detectDelimiter(in: cleaned)
        return CSVTable(rows: parseRows(cleaned, delimiter: delimiter.rawValue), delimiter: delimiter)
    }

    static func stripBOM(_ text: String) -> String {
        text.hasPrefix("\u{feff}") ? String(text.dropFirst()) : text
    }

    static func detectDelimiter(in text: String) -> CSVDelimiter {
        let lines = firstRows(of: text)
        // A tab is never part of a text, commas are: "Hund<tab>dog, hound, pooch".
        if !lines.isEmpty, lines.allSatisfy({ countDelimiter("\t", in: String($0)) > 0 }) { return .tab }
        var best = (delimiter: CSVDelimiter.comma, count: 0)
        for candidate in CSVDelimiter.allCases {
            let count = lines.reduce(0) { $0 + countDelimiter(candidate.rawValue, in: String($1)) }
            if count > best.count { best = (candidate, count) }
        }
        return best.delimiter
    }

    /// A field in quotes can have several lines, as cells copied out of a spreadsheet.
    private static func firstRows(of text: String, limit: Int = 8) -> [Substring] {
        var rows: [Substring] = [], start = text.startIndex, inQuotes = false, atStartOfField = true
        var index = text.startIndex
        while index < text.endIndex, rows.count < limit {
            let character = text[index]
            if character == "\"" {
                // Two quotes inside of a field end and open it again.
                if inQuotes { inQuotes = false } else if atStartOfField || (index > start && text[text.index(before: index)] == "\"") { inQuotes = true }
                atStartOfField = false
            } else if character.isNewline, !inQuotes {
                if start < index { rows.append(text[start..<index]) }
                start = text.index(after: index)
                atStartOfField = true
            } else {
                atStartOfField = !inQuotes && CSVDelimiter.allCases.contains { $0.rawValue == character }
            }
            index = text.index(after: index)
        }
        // A quote that never ends is an inch or a slip.
        if inQuotes { return Array(text.split(whereSeparator: \.isNewline).prefix(limit)) }
        if rows.count < limit, start < text.endIndex { rows.append(text[start...]) }
        return rows
    }

    private static func countDelimiter(_ delimiter: Character, in line: String) -> Int {
        var count = 0
        var inQuotes = false
        var index = line.startIndex
        while index < line.endIndex {
            let character = line[index]
            if character == "\"" {
                let next = line.index(after: index)
                if inQuotes, next < line.endIndex, line[next] == "\"" {
                    index = line.index(after: next)
                    continue
                }
                inQuotes.toggle()
            } else if character == delimiter, !inQuotes {
                count += 1
            }
            index = line.index(after: index)
        }
        return count
    }

    static func parseRows(_ text: String, delimiter: Character) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var openingQuote = text.startIndex
        var index = text.startIndex

        func endField() {
            row.append(field)
            field = ""
        }

        func endRow() {
            endField()
            rows.append(row)
            row = []
        }

        /// A quote without a proper closing one is part of the text. Read on from it; otherwise this one field
        /// would swallow the rows after it.
        func rereadOpeningQuoteAsText() {
            inQuotes = false
            field = "\""
            index = text.index(after: openingQuote)
        }

        /// A closing quote is followed, maybe after spaces, by the next field, the next row or the end.
        func closesField(at position: String.Index) -> Bool {
            guard let next = text[position...].first(where: { $0 != " " }) else { return true }
            return next == delimiter || next.isNewline
        }

        while true {
            if index == text.endIndex {
                guard inQuotes else { break }
                rereadOpeningQuoteAsText()
                continue
            }
            let character = text[index]
            if inQuotes {
                if character == "\"" {
                    let next = text.index(after: index)
                    if next < text.endIndex, text[next] == "\"" {
                        field.append("\"")
                        index = text.index(after: next)
                        continue
                    }
                    if closesField(at: next) {
                        inQuotes = false
                    } else {
                        rereadOpeningQuoteAsText()
                        continue
                    }
                } else {
                    field.append(character)
                }
            } else if character == "\"", field.allSatisfy({ $0 == " " }) {
                field = ""
                inQuotes = true
                openingQuote = index
            } else if character == delimiter {
                endField()
            } else if character == "\n" || character == "\r\n" {
                // Swift treats CRLF as one Character, including CSVWriter's row separator.
                endRow()
            } else if character == "\r" {
                let next = text.index(after: index)
                if next < text.endIndex, text[next] == "\n" {
                    index = next
                }
                endRow()
            } else {
                field.append(character)
            }
            index = text.index(after: index)
        }

        if !field.isEmpty || !row.isEmpty {
            endRow()
        }
        return rows.filter { row in
            row.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }
    }
}

enum CSVWriter {
    static func write(rows: [[String]]) -> String {
        rows.map { row in
            row.map(escape).joined(separator: ",")
        }.joined(separator: "\r\n") + "\r\n"
    }

    static func data(rows: [[String]]) -> Data {
        let text = write(rows: rows)
        var data = Data([0xEF, 0xBB, 0xBF])
        data.append(Data(text.utf8))
        return data
    }

    static func escape(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains(where: \.isNewline) || value.hasPrefix(" ") || value.hasSuffix(" ") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }
}

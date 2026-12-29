import Foundation

enum CSVDelimiter: Character, CaseIterable, Sendable {
    case comma = ","
    case tab = "\t"
    case semicolon = ";"
    case pipe = "|"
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

    /// Counted in the first rows by the same rules that read the file: signs inside of quotes do not count.
    static func detectDelimiter(in text: String) -> CSVDelimiter {
        var counts: [[Character: Int]] = [[:]]
        _ = scan(String(text.prefix(100_000)), delimiters: CSVDelimiter.allCases.map(\.rawValue), limit: 8) { sign in
            if let sign { counts[counts.count - 1][sign, default: 0] += 1 } else { counts.append([:]) }
        }
        counts.removeLast()
        // A tab is never part of a text, commas are: "Hund<tab>dog, hound, pooch".
        if !counts.isEmpty, counts.allSatisfy({ $0["\t"] != nil }) { return .tab }
        var best = (delimiter: CSVDelimiter.comma, count: 0)
        for candidate in CSVDelimiter.allCases {
            let count = counts.reduce(0) { $0 + $1[candidate.rawValue, default: 0] }
            if count > best.count { best = (candidate, count) }
        }
        return best.delimiter
    }

    static func parseRows(_ text: String, delimiter: Character) -> [[String]] { scan(text, delimiters: [delimiter]) }

    /// - Parameter found: every delimiter, and nil at the end of a row that is not empty.
    private static func scan(
        _ text: String, delimiters: [Character], limit: Int = .max, found: (Character?) -> Void = { _ in }
    ) -> [[String]] {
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
            if row.contains(where: { !$0.allSatisfy(\.isWhitespace) }) {
                rows.append(row)
                found(nil)
            }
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
            return delimiters.contains(next) || next.isNewline
        }

        while rows.count < limit {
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
            } else if delimiters.contains(character) {
                found(character)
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

        if !field.isEmpty || !row.isEmpty { endRow() }
        return rows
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

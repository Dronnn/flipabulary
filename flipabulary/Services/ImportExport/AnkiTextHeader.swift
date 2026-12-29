import Foundation

/// The lines at the top of a text file made for Anki or by it: "#separator:tab", "#html:true", "#tags column:3".
struct AnkiTextHeader {
    private(set) var delimiter: CSVDelimiter?
    private(set) var isHTML: Bool?
    private var names: [String]?
    /// Counted from 0. Those of the note itself hold no words.
    private var tagColumn: Int?, deckColumn: Int?, otherColumns: Set<Int> = []

    /// Nil when there is none; otherwise the text begins with the first word.
    static func take(from text: inout String) -> AnkiTextHeader? {
        let lines = CSVParser.stripBOM(text).split(maxSplits: 12, omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        let known = lines.prefix(12).prefix { $0.range(of: #"^#[a-z ]+:"#, options: .regularExpression) != nil }
        guard known.contains(where: { $0.hasPrefix("#separator:") || $0.hasPrefix("#html:") }), let last = known.last else { return nil }
        var header = AnkiTextHeader()
        known.forEach { header.read($0) }
        text = String(last.base[last.endIndex...].drop { $0.isNewline })
        return header
    }

    private mutating func read(_ line: Substring) {
        let parts = line.dropFirst().split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2 else { return }
        let value = parts[1], column = Int(value.trimmingCharacters(in: .whitespaces)).map { $0 - 1 }
        switch parts[0] {
        case "separator":
            delimiter = switch value.trimmingCharacters(in: .whitespaces).lowercased() {
            case "tab", "\\t", "": .tab
            case "comma", ",": .comma
            case "semicolon", ";": .semicolon
            case "pipe", "|": .pipe
            default: nil
            }
        case "html": isHTML = value.trimmingCharacters(in: .whitespaces).lowercased() == "true"
        case "columns": names = CSVParser.parseRows(value, delimiter: (delimiter ?? CSVParser.detectDelimiter(in: value)).rawValue).first
        case "tags column": tagColumn = column
        case "deck column": deckColumn = column
        case "guid column", "notetype column": column.map { _ = otherColumns.insert($0) }
        default: break
        }
    }

    /// By their names; otherwise the first two columns that hold a field are the word and its translation.
    func columns(in count: Int) -> [ImportField: Int] {
        var columns = names.map { ImportField.columns(named: $0, looseMatch: true) } ?? [:]
        if columns[.word] == nil || columns[.translation] == nil {
            let taken = otherColumns.union([tagColumn, deckColumn].compactMap { $0 })
            let free = (0..<count).filter { !taken.contains($0) }
            columns = [:]
            if let word = free.first { columns[.word] = word }
            if free.count > 1 { columns[.translation] = free[1] }
        }
        columns[.tags] = tagColumn ?? columns[.tags]
        columns[.stack] = deckColumn
        return columns
    }
}

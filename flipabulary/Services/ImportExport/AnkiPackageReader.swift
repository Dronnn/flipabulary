import Foundation
import SQLite3

enum AnkiPackageReader {
    static func parse(data: Data, fileName: String) throws -> ImportPlan {
        let archive: ZIPArchiveReader
        do {
            archive = try ZIPArchiveReader(data: data)
        } catch {
            throw ImportExportError.unsupportedArchive
        }

        if archive.contains("collection.anki21b") {
            throw ImportExportError.modernAnki
        }

        guard let collectionName = ["collection.anki21", "collection.anki2"].first(where: archive.contains) else {
            throw ImportExportError.invalidAnki
        }

        let collectionData: Data
        do {
            collectionData = try archive.data(for: collectionName)
        } catch {
            throw ImportExportError.unsupportedArchive
        }

        let temporaryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("flipabulary-import-\(UUID().uuidString).sqlite")
        try collectionData.write(to: temporaryURL, options: .atomic)
        defer { try? FileManager.default.removeItem(at: temporaryURL) }

        let database: SQLiteDatabase
        do {
            database = try SQLiteDatabase(path: temporaryURL.path)
        } catch {
            throw ImportExportError.invalidAnki
        }

        guard let row = try database.rows("SELECT decks, models FROM col LIMIT 1").first,
              let decksJSON = row[safe: 0] ?? nil,
              let modelsJSON = row[safe: 1] ?? nil,
              let decksObject = decodeJSONObject(decksJSON),
              let models = decodeJSONObject(modelsJSON) else {
            throw ImportExportError.invalidAnki
        }

        let deckNames = decksObject.compactMapValues { ($0 as? [String: Any])?["name"] as? String }
        let fieldNames = models.compactMapValues { model in
            ((model as? [String: Any])?["flds"] as? [[String: Any]])?.compactMap { $0["name"] as? String }
        }
        let noteRows: [[String?]]
        do {
            func notes(deck: String) throws -> [[String?]] {
                try database.rows("""
                    SELECT DISTINCT n.id, n.mid, n.flds, n.tags, \(deck) AS home
                    FROM notes n
                    JOIN cards c ON c.nid = n.id
                    ORDER BY n.id, home
                    """)
            }
            // A note goes to every deck that has a card of it. "odid" is the home deck of a card that is now in a
            // temporary filtered deck; files made by other programs may not have it.
            noteRows = try (try? notes(deck: "CASE WHEN c.odid != 0 THEN c.odid ELSE c.did END")) ?? notes(deck: "c.did")
        } catch {
            throw ImportExportError.invalidAnki
        }

        var decksByID: [String: [ImportedCard]] = [:]
        var deckOrder: [String] = []
        var skipped = 0

        for note in noteRows {
            guard let mid = note[safe: 1] ?? nil,
                  let fieldsValue = note[safe: 2] ?? nil,
                  let deckID = note[safe: 4] ?? nil else {
                skipped += 1
                continue
            }
            let tags = (note[safe: 3] ?? nil)?
                .split(whereSeparator: \.isWhitespace)
                .map(String.init) ?? []
            let fieldList = fieldsValue.components(separatedBy: "\u{1f}").map { HTMLText.clean($0) }
            let names = fieldNames[mid] ?? []

            guard let card = makeCard(
                fields: fieldList,
                fieldNames: names,
                tags: tags
            ) else {
                skipped += 1
                continue
            }

            if decksByID[deckID] == nil { deckOrder.append(deckID) }
            decksByID[deckID, default: []].append(card)
        }

        var usedNames = Set<String>()
        let importedDecks = deckOrder.compactMap { id -> ImportedDeck? in
            guard let cards = decksByID[id], !cards.isEmpty else { return nil }
            let name = ImportedDeck.stackName(for: displayDeckName(deckNames[id] ?? ""), avoiding: &usedNames)
            return ImportedDeck(name: name, all: cards)
        }
        guard !importedDecks.isEmpty else {
            throw ImportExportError.noValidRows
        }

        return ImportPlan(
            format: .anki,
            sourceName: fileName,
            decks: importedDecks,
            skippedRows: skipped + importedDecks.reduce(0) { $0 + $1.untranslated.count },
            usesDeckNames: true
        )
    }

    private static func makeCard(
        fields: [String],
        fieldNames: [String],
        tags: [String]
    ) -> ImportedCard? {
        guard !fields.isEmpty else { return nil }

        let columns = ImportField.columns(named: fieldNames, looseMatch: true)
        let named = Set(columns.values)
        /// A field without a telling name is used in the order of the note: first the word, then the translation.
        func fallback(excluding other: Int?) -> Int? {
            fields.indices.first { $0 != other && !named.contains($0) } ?? fields.indices.first { $0 != other }
        }
        guard let wordIndex = columns[.word] ?? fallback(excluding: columns[.translation]) else { return nil }
        // An example is no translation: such a word waits for one.
        let translationIndex = columns[.translation] ?? fields.indices.first { $0 != wordIndex && !named.contains($0) }

        func value(_ index: Int?) -> String? {
            guard let index, fields.indices.contains(index) else { return nil }
            let value = fields[index]
            return value.isEmpty ? nil : value
        }

        guard let word = value(wordIndex) else { return nil }
        let card = ImportedCard(
            word: word,
            translation: value(translationIndex) ?? "",
            example: value(columns[.example]),
            translatedExample: value(columns[.translatedExample]),
            phonetic: value(columns[.phonetic]),
            partOfSpeech: value(columns[.partOfSpeech]),
            tags: ImportedCard.cleanTags(tags)
        )
        return card.fitsCardLimits ? card : nil
    }

    private static func decodeJSONObject(_ string: String) -> [String: Any]? {
        guard let data = string.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    private static func displayDeckName(_ raw: String) -> String {
        let cleaned = raw
            .replacingOccurrences(of: "::", with: " · ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? L10n.text("Imported deck") : cleaned
    }

}

enum HTMLText {
    private static let formatting = "a|b|big|blockquote|br|center|code|div|em|font|h[1-6]|hr|i|img|li|mark|ol|p|pre|s|small|span|strike|strong|sub|sup|table|tbody|td|th|tr|tt|u|ul"

    /// - Parameter onlyFormatting: for texts that are perhaps no HTML at all. "Array<String>" stays as it is.
    static func clean(_ raw: String, onlyFormatting: Bool = false) -> String {
        var text = raw
        // Most texts have nothing of it, and a big file has many thousands of them.
        guard text.contains(where: { "<&[{".contains($0) }) else { return tidy(text) }
        text = text.replacingOccurrences(of: "(?is)<(script|style)[^>]*>.*?</\\1>", with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: "(?i)<br\\s*/?>", with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "(?i)</(div|p|li|tr|h[1-6])>", with: "\n", options: .regularExpression)
        // Formatting inside a word must not split it.
        text = text.replacingOccurrences(of: "(?i)</?(b|i|u|s|em|strong|span|font|mark|small|sub|sup|a)(\\s[^>]*)?>", with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: onlyFormatting ? "(?i)</?(\(formatting))(\\s[^>]*)?/?>" : "<[^>]+>", with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: "\\[sound:[^\\]]+\\]", with: " ", options: .regularExpression)
        text = stripCloze(text)
        return tidy(decodeEntities(text))
    }

    /// "<div>", and nothing else.
    static func tagAlone(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.range(of: "^</?[A-Za-z][A-Za-z0-9]*>$", options: .regularExpression) == nil ? nil : text
    }

    /// One space, one line break, nothing around.
    private static func tidy(_ raw: String) -> String {
        var text = raw
        text = text.replacingOccurrences(of: "[\\t ]+", with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: " *\\n *", with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "\\n{2,}", with: "\n", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func stripCloze(_ text: String) -> String {
        text.replacingOccurrences(
            of: "\\{\\{c\\d+::([^{}]*?)(?:::[^{}]*?)?\\}\\}",
            with: "$1",
            options: .regularExpression
        )
    }

    private static func decodeEntities(_ text: String) -> String {
        let entities = [
            "&nbsp;": " ",
            "&iquest;": "¿",
            "&iexcl;": "¡",
            "&lt;": "<",
            "&gt;": ">",
            "&quot;": "\"",
            "&#39;": "'",
            "&apos;": "'",
            "&mdash;": "—",
            "&ndash;": "–",
            "&hellip;": "…",
            "&rsquo;": "’",
            "&lsquo;": "‘",
            "&ldquo;": "“",
            "&rdquo;": "”",
            "&eacute;": "é",
            "&egrave;": "è",
            "&agrave;": "à",
            "&ccedil;": "ç",
            "&uuml;": "ü",
            "&ouml;": "ö",
            "&auml;": "ä",
            "&szlig;": "ß",
            "&ntilde;": "ñ",
            "&aacute;": "á",
            "&iacute;": "í",
            "&oacute;": "ó",
            "&uacute;": "ú"
        ]
        var result = text
        for (entity, replacement) in entities {
            result = result.replacingOccurrences(of: entity, with: replacement)
        }
        // Last, so that "&amp;lt;" stays the text "&lt;".
        return result.replacingOccurrences(of: "&amp;", with: "&")
    }
}

private final class SQLiteDatabase {
    private var handle: OpaquePointer?

    init(path: String) throws {
        guard sqlite3_open_v2(path, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            if let handle { sqlite3_close(handle) }
            throw ImportExportError.invalidAnki
        }
    }

    deinit {
        if let handle { sqlite3_close(handle) }
    }

    func rows(_ sql: String) throws -> [[String?]] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else {
            throw ImportExportError.invalidAnki
        }
        defer { sqlite3_finalize(statement) }

        var rows: [[String?]] = []
        while true {
            let result = sqlite3_step(statement)
            if result == SQLITE_DONE { break }
            guard result == SQLITE_ROW else { throw ImportExportError.invalidAnki }
            let count = sqlite3_column_count(statement)
            var row: [String?] = []
            for index in 0..<count {
                row.append(sqlite3_column_text(statement, index).map { String(cString: $0) })
            }
            rows.append(row)
        }
        return rows
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

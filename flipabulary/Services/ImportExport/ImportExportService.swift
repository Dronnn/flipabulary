import Foundation

enum ImportExportService {
    // MARK: Import

    static func parseCSV(data: Data, fileName: String) throws -> ImportPlan {
        guard var text = decodeText(data) else {
            throw ImportExportError.unreadableFile
        }
        let anki = AnkiTextHeader.take(from: &text)
        // Our own file is known by its first line: many tags hold more ";" than there are commas.
        let isOwnFile = CSVParser.stripBOM(text).hasPrefix(exportHeader.joined(separator: ","))
        let table = CSVParser.parse(text, delimiter: isOwnFile ? .comma : anki?.delimiter)
        guard !table.rows.isEmpty else {
            throw ImportExportError.invalidCSV
        }

        let (columns, hasHeader) = anki.map { ($0.columns(in: table.rows[0].count), false) } ?? detectColumns(in: table.rows[0])
        // Our own file holds plain text: cleaning HTML out of it would change words such as "<div>" or "&amp;".
        let isOwn = table.rows[0] == exportHeader, isPlainText = isOwn || anki?.isHTML == false
        let dataRows = hasHeader ? Array(table.rows.dropFirst()) : table.rows
        let baseName = defaultStackName(from: fileName)

        var decks: [String: [ImportedCard]] = [:]
        var order: [String] = []
        var skipped = 0

        for row in dataRows {
            guard let card = makeCard(from: row, columns: columns, isOwn: isOwn, isPlainText: isPlainText, isHTML: anki?.isHTML == true, tagSeparators: anki == nil ? (isPlainText ? ";" : ",;|") : "") else {
                skipped += 1
                continue
            }
            let deckName: String
            if let stackIndex = columns[.stack], row.indices.contains(stackIndex) {
                let raw = row[stackIndex].trimmingCharacters(in: .whitespacesAndNewlines)
                deckName = raw.isEmpty ? baseName : raw
            } else {
                deckName = baseName
            }
            if decks[deckName] == nil { order.append(deckName) }
            decks[deckName, default: []].append(card)
        }

        // Short names stay as they are: equal ones mean the same stack on purpose. Only a name that has to be
        // shortened could become equal to another by accident.
        var usedNames = Set(order.filter { $0.count <= 60 }.map(SearchNormalizer.normalize))
        let importedDecks = order.compactMap { name -> ImportedDeck? in
            guard let cards = decks[name], !cards.isEmpty else { return nil }
            guard name.count > 60 else { return ImportedDeck(name: name, all: cards) }
            return ImportedDeck(name: ImportedDeck.stackName(for: name, avoiding: &usedNames), all: cards)
        }
        guard !importedDecks.isEmpty else {
            throw ImportExportError.noValidRows
        }

        return ImportPlan(
            format: .csv,
            sourceName: fileName,
            decks: importedDecks,
            skippedRows: skipped + importedDecks.reduce(0) { $0 + $1.untranslated.count },
            usesDeckNames: columns[.stack] != nil
        )
    }

    static func parseAnki(data: Data, fileName: String) throws -> ImportPlan {
        try AnkiPackageReader.parse(data: data, fileName: fileName)
    }

    // MARK: Export

    private static let exportHeader = [
        "Word",
        "Translation",
        "Example",
        "Translated example",
        "Phonetic",
        "Part of speech",
        "Tags"
    ]

    static func exportCSV(stack: VocabularyStack) -> Data {
        var rows = [exportHeader]
        for card in stack.cards.sorted(by: { $0.createdAt < $1.createdAt }) {
            rows.append([
                card.word,
                card.translation,
                card.sourceExample ?? "",
                card.translatedExample ?? "",
                card.phonetic ?? "",
                card.partOfSpeech ?? "",
                // Every tag ends with ";", so one tag of two words comes back as one tag.
                card.tags.map { $0.name.replacingOccurrences(of: ";", with: ",") }.sorted().map { $0 + ";" }.joined(separator: " ")
            ])
        }
        return CSVWriter.data(rows: rows)
    }

    static func exportAnkiText(stack: VocabularyStack) -> Data {
        var lines = [
            "#separator:tab",
            "#html:false",
            "#tags column:3"
        ]
        for card in stack.cards.sorted(by: { $0.createdAt < $1.createdAt }) {
            let word = quoted(cleanTabField(card.word))
            let translation = quoted(cleanTabField(card.translation))
            // Anki ends a tag at a space: "phrasal verbs" would be two.
            let tags = card.tags.map { $0.name.split(whereSeparator: \.isWhitespace).joined(separator: "_") }.sorted().joined(separator: " ")
            lines.append("\(word)\t\(translation)\t\(quoted(tags))")
        }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }

    static func exportPlainText(stack: VocabularyStack) -> Data {
        let lines = stack.cards
            .sorted(by: { $0.createdAt < $1.createdAt })
            .map { "\(cleanTabField($0.word))\t\(cleanTabField($0.translation))" }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }

    // MARK: CSV helpers

    /// The columns by their names; without names the order of our own file.
    private static func detectColumns(in firstRow: [String]) -> (columns: [ImportField: Int], hasHeader: Bool) {
        let named = ImportField.columns(named: firstRow)
        if named[.word] != nil, named[.translation] != nil || firstRow.count == 1 { return (named, true) }
        let order: [ImportField] = [.word, .translation, .example, .translatedExample, .phonetic, .partOfSpeech, .tags]
        return (Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) }), false)
    }

    private static func makeCard(
        from row: [String],
        columns: [ImportField: Int],
        isOwn: Bool,
        isPlainText: Bool,
        isHTML: Bool,
        tagSeparators: String
    ) -> ImportedCard? {
        func value(_ field: ImportField) -> String? {
            guard let index = columns[field], row.indices.contains(index) else { return nil }
            let cleaned = isPlainText
                ? row[index].trimmingCharacters(in: .whitespacesAndNewlines)
                : HTMLText.clean(row[index], onlyFormatting: !isHTML)
            return cleaned.isEmpty ? nil : cleaned
        }

        // "<div>" alone is a word of somebody who learns HTML.
        guard let word = value(.word) ?? columns[.word].flatMap({ row.indices.contains($0) ? HTMLText.tagAlone(row[$0]) : nil }) else { return nil }

        let tagText = value(.tags) ?? ""
        // Our own file ends every tag with ";", so other signs belong to the tag. Anki has spaces between them.
        let separators = CharacterSet(charactersIn: tagSeparators)
        let tags = tagText.components(
            separatedBy: tagText.rangeOfCharacter(from: separators) == nil ? .whitespacesAndNewlines : separators
        )

        let card = ImportedCard(
            word: word,
            translation: value(.translation) ?? "",
            example: value(.example),
            translatedExample: value(.translatedExample),
            phonetic: value(.phonetic).map { String($0.prefix(200)) },
            partOfSpeech: value(.partOfSpeech).map { String($0.prefix(80)) },
            tags: ImportedCard.cleanTags(tags),
            isOwn: isOwn
        )
        return card.fitsCardLimits ? card : nil
    }

    private static func decodeText(_ data: Data) -> String? {
        if data.starts(with: [0xEF, 0xBB, 0xBF]) {
            return String(data: data.dropFirst(3), encoding: .utf8)
        }
        if data.starts(with: [0xFF, 0xFE]) {
            return String(data: data, encoding: .utf16LittleEndian)
        }
        if data.starts(with: [0xFE, 0xFF]) {
            return String(data: data, encoding: .utf16BigEndian)
        }
        if let text = String(data: data, encoding: .utf8) { return text }
        // Excel on Windows saves CSV in the regional encoding (Cyrillic, Central European…), not UTF-8.
        var detected: NSString?
        _ = NSString.stringEncoding(
            for: data,
            encodingOptions: [.allowLossyKey: false],
            convertedString: &detected,
            usedLossyConversion: nil
        )
        return detected as String? ?? String(data: data, encoding: .isoLatin1)
    }

    private static func defaultStackName(from fileName: String) -> String {
        let name = (fileName as NSString).deletingPathExtension
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return String((trimmed.isEmpty ? L10n.text("Imported words") : trimmed).prefix(60))
    }

    /// At the beginning, Anki and our own reader take a quotation mark for the start of a quoted field and "#" for a line
    /// that holds no word.
    private static func quoted(_ field: String) -> String {
        field.drop { $0 == " " }.first.map { "\"#".contains($0) } == true ? "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : field
    }

    private static func cleanTabField(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\t", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
    }
}

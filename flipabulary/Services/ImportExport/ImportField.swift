import Foundation

/// What a column of a file or a field of an Anki note holds, told by its name.
enum ImportField: CaseIterable {
    // The order in which names that match only in part are given out.
    case translatedExample, word, translation, example, phonetic, partOfSpeech, tags, stack

    private var synonyms: [String] {
        switch self {
        case .translatedExample: ["translated example", "example translation", "target example", "translation example"]
        case .word: ["word", "front", "term", "question", "prompt", "source", "expression", "phrase"]
        case .translation: ["translation", "back", "definition", "answer", "meaning", "target"]
        case .example: ["example", "sentence", "usage", "context", "notes", "note"]
        case .phonetic: ["phonetic", "pronunciation", "ipa", "reading", "transcription"]
        case .partOfSpeech: ["part of speech", "pos", "type", "category"]
        case .tags: ["tags", "tag", "keywords", "keyword"]
        case .stack: ["stack", "deck", "list", "folder", "set"]
        }
    }

    /// Gives every name to at most one field: first the names that match exactly, then those that contain a
    /// synonym as a whole word ("password" is not "word"). `looseMatch` also accepts it inside a word.
    static func columns(named names: [String], looseMatch: Bool = false) -> [ImportField: Int] {
        let names = names.map(normalize)
        var result: [ImportField: Int] = [:]
        var taken = Set<Int>()

        func assign(where matches: (_ name: String, _ synonym: String) -> Bool) {
            for field in allCases where result[field] == nil {
                let column = names.indices.first { column in
                    !taken.contains(column) && field.synonyms.contains { matches(names[column], $0) }
                }
                guard let column else { continue }
                result[field] = column
                taken.insert(column)
            }
        }

        assign { $0 == $1 || $0 == $1 + "s" }
        assign { " \($0) ".contains(" \($1) ") || " \($0) ".contains(" \($1)s ") }
        if looseMatch {
            // Short ones such as "pos" and "set" are part of too many other words.
            assign { $1.count > 3 && $0.contains($1) }
        }
        return result
    }

    private static func normalize(_ value: String) -> String {
        value
            .lowercased()
            .replacingOccurrences(of: "[^\\p{L}\\p{N}]+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

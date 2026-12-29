import XCTest

/// Every language names a stack and a widget word set with one fixed term each, so the two never blur,
/// and refers to iOS menus by the names iOS shows.
/// In Russian and Ukrainian a stack is "колода" and a word set is "набор/набір".
final class LocalizationGlossaryTests: XCTestCase {
    private static let repositoryRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private static let catalogPaths = [
        "flipabulary/Resources/Localizable.xcstrings",
        "FlipabularyWidgets/Localizable.xcstrings",
        "WatchShared/Localizable.xcstrings"
    ]

    /// Lowercased stems of the stack term.
    private static let stack: [String: [String]] = [
        "de": ["stapel"], "es": ["mazo"], "fr": ["paquet"], "id": ["tumpukan"], "it": ["mazz"],
        "ja": ["スタック"], "ko": ["스택"], "nl": ["stapel"], "pl": ["zestaw"], "pt-BR": ["baralho"],
        "ru": ["колод"], "tr": ["deste"], "uk": ["колод"], "vi": ["bộ thẻ"], "zh-Hans": ["单词本"]
    ]

    /// Lowercased stems of the word set term.
    private static let wordSet: [String: [String]] = [
        "de": ["set"], "es": ["conjunto"], "fr": ["ensemble"], "id": ["set"], "it": ["set"],
        "ja": ["セット"], "ko": ["세트"], "nl": ["set"], "pl": ["zbi"], "pt-BR": ["conjunto"],
        "ru": ["набор"], "tr": ["set"], "uk": ["набір", "набор"], "vi": ["bộ từ"], "zh-Hans": ["单词集"]
    ]
    /// Word set patterns where a plain stem is ambiguous: Indonesian "set" is also the start of "setiap" (every).
    private static let wordSetPatterns: [String: String] = ["id": #"\bset(nya)?\b"#]

    /// Earlier names for these ideas that must not come back.
    private static let retired: [String: String] = [
        "ru": #"подборк|\bстек|\bстопк|\b(в|из) %(\d\$)?@"#,
        "uk": #"добірк|\bстек|\bстопк|\bстос|\bдодат(ок|ка|ку|ком)\b|\b(в|у|з) %(\d\$)?@"#,
        "pl": #"\bstos|zestaw\w* słów|\bwidget|\bw %(\d\$)?@"#,
        "nl": #"widget bewerken|bewerk widget"#,
        "vi": #"chỉnh sửa tiện ích"#,
        "fr": #"\bpiles?\b|à réviser"#,
        "pt-BR": #"\bpilhas?\b"#,
        "es": #"\bpilas?\b"#,
        // Turkish follows iOS ("araç takımı", "Araç Takımını Düzenle") and speaks formally in sentences.
        "tr": #"yığın|widget|(ebilir|abilir)sin\b|\bsenin\b|\bhazırsın\b"#,
        "zh-Hans": #"词组|卡片堆|堆叠|(?<!单)词集"#,
        // Korean speaks in the polite -세요 style, not the formal -십시오.
        "ko": #"십시오"#,
        // Indonesian addresses the learner as "Anda", like iOS.
        "id": #"\b[Kk]amu\b|\b(milik|pertama|bahasa|diri|draf|pustaka|kata-kata)mu\b"#
    ]

    private func entries() throws -> [(key: String, localizations: [String: Any])] {
        try Self.catalogPaths.flatMap { path -> [(key: String, localizations: [String: Any])] in
            let data = try Data(contentsOf: Self.repositoryRoot.appendingPathComponent(path))
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            let strings = try XCTUnwrap(json["strings"] as? [String: Any])
            return strings.compactMap { key, value in
                guard let localizations = (value as? [String: Any])?["localizations"] as? [String: Any] else { return nil }
                return (key, localizations)
            }
        }
    }

    /// Every text a localization can produce: the plain value, plural forms and substitutions.
    private func texts(_ node: Any) -> [String] {
        if let dictionary = node as? [String: Any] {
            if let unit = dictionary["stringUnit"] as? [String: Any], let value = unit["value"] as? String {
                return [value] + dictionary.filter { $0.key != "stringUnit" }.values.flatMap(texts)
            }
            return dictionary.values.flatMap(texts)
        }
        return []
    }

    private func matches(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    func testStacksAndWordSetsUseTheirOwnTermInEveryLanguage() throws {
        var problems: [String] = []
        for (key, localizations) in try entries() {
            let english = key.lowercased()
            // Anki "decks" are a third idea; their sentences mention stacks and sets loosely.
            // The Smart Stack of the watch is a name of Apple's.
            guard !english.contains("deck"), !english.contains("smart stack") else { continue }
            let mentionsStack = matches(#"\bstacks?\b"#, english)
            let mentionsWordSet = matches(#"\bword ?sets?\b|\bsets?\b(?! up| it in| no record)"#, english)
            guard mentionsStack || mentionsWordSet else { continue }
            for (language, localization) in localizations {
                guard let stackStems = Self.stack[language], let setStems = Self.wordSet[language] else { continue }
                let joined = texts(localization).joined(separator: " ").lowercased()
                guard !joined.isEmpty else { continue }
                if mentionsStack, !stackStems.contains(where: joined.contains) {
                    problems.append("\(language): \(key) -> \(joined) (no stack term)")
                }
                let hasWordSet = Self.wordSetPatterns[language].map { matches($0, joined) } ?? setStems.contains(where: joined.contains)
                if mentionsWordSet, !hasWordSet {
                    problems.append("\(language): \(key) -> \(joined) (no word set term)")
                }
            }
        }
        XCTAssertTrue(problems.isEmpty, problems.sorted().joined(separator: "\n"))
    }

    func testRetiredTermsDoNotComeBack() throws {
        var problems: [String] = []
        // A collection of the Library is a third idea, with the word that was once used for sets.
        for (key, localizations) in try entries() where !key.contains("Smart Stack") && key != "Other collections" {
            for (language, pattern) in Self.retired {
                guard let localization = localizations[language] else { continue }
                for text in texts(localization) where matches(pattern, text) {
                    problems.append("\(language): \(key) -> \(text)")
                }
            }
        }
        XCTAssertTrue(problems.isEmpty, problems.sorted().joined(separator: "\n"))
    }
}

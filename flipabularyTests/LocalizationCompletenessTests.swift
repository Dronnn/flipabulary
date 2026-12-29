import XCTest
@testable import flipabulary

/// Source-level checks that every user-facing string reaches the String Catalogs and is translated
/// into every language offered in Settings. Known gaps are listed explicitly so they cannot grow
/// silently, and so fixing one forces its removal from the list.
final class LocalizationCompletenessTests: XCTestCase {
    private static let repositoryRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private static let catalogPaths = [
        "flipabulary/Resources/Localizable.xcstrings",
        "FlipabularyWidgets/Localizable.xcstrings",
        "WatchShared/Localizable.xcstrings"
    ]
    private static let watchFolders = ["WatchShared", "FlipabularyWatch", "FlipabularyWatchWidgets"]

    /// Literals used by localized SwiftUI APIs that are missing from both catalogs.
    /// Names, symbols and the sample of the App Store pictures: nothing to translate.
    private static let knownMissingLiterals: Set<String> = ["Anki", "Quizlet", "list.bullet", "flipabulary.games.sound", "Рыбалка"]

    /// Catalog keys without a translation in at least one supported language.
    private static let knownUntranslatedKeys: Set<String> = []

    private var supportedLocales: [String] {
        AppLanguage.allCases.filter { !$0.isSystem && $0 != .english }.map(\.rawValue)
    }

    private func catalog(_ path: String) throws -> [String: Any] {
        let data = try Data(contentsOf: Self.repositoryRoot.appendingPathComponent(path))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try XCTUnwrap(json["strings"] as? [String: Any])
    }

    private func isTranslated(_ localization: [String: Any]?) -> Bool {
        guard let localization else { return false }
        if localization["variations"] != nil { return true }
        guard let unit = localization["stringUnit"] as? [String: Any],
              let value = unit["value"] as? String else { return false }
        return unit["state"] as? String == "translated" && !value.trimmingCharacters(in: .whitespaces).isEmpty
    }

    func testSettingsOffersEveryLanguageTheCatalogsTranslate() throws {
        XCTAssertEqual(supportedLocales.count, 15)
        for path in Self.catalogPaths {
            let strings = try catalog(path)
            let catalogLocales = Set(strings.values.compactMap { ($0 as? [String: Any])?["localizations"] as? [String: Any] }.flatMap(\.keys))
            XCTAssertTrue(Set(supportedLocales).isSubset(of: catalogLocales), "\(path) is missing \(Set(supportedLocales).subtracting(catalogLocales))")
        }
    }

    func testEveryCatalogKeyIsTranslatedIntoEverySupportedLanguage() throws {
        var untranslated: [String: [String]] = [:]
        for path in Self.catalogPaths {
            for (key, value) in try catalog(path) {
                guard !key.trimmingCharacters(in: .whitespaces).isEmpty,
                      let entry = value as? [String: Any],
                      entry["shouldTranslate"] as? Bool != false else { continue }
                let localizations = entry["localizations"] as? [String: Any] ?? [:]
                let missing = supportedLocales.filter { !isTranslated(localizations[$0] as? [String: Any]) }
                if !missing.isEmpty { untranslated[key, default: []] += missing }
            }
        }
        let unexpected = Set(untranslated.keys).subtracting(Self.knownUntranslatedKeys)
        XCTAssertTrue(unexpected.isEmpty, "Untranslated keys: \(unexpected.sorted().map { "\($0) -> \(untranslated[$0]!.sorted())" })")
        let fixed = Self.knownUntranslatedKeys.subtracting(untranslated.keys)
        XCTAssertTrue(fixed.isEmpty, "Remove fixed keys from knownUntranslatedKeys: \(fixed.sorted())")
    }

    /// Every literal handed to a localized API must be a catalog key. Interpolated literals become format keys
    /// (`"\\(n) due"` -> `"%lld due"`), so they are matched with any format specifier in place of each
    /// interpolation. App sources need the app catalog; `Shared` sources run in the app and in the widgets,
    /// so they need both catalogs.
    /// "%@で%lld枚" for "%lld … %@" would read a number as a text and crash. Another order needs "%1$lld" and "%2$@".
    func testValuesKeepTheirOrderInEveryLanguage() throws {
        let value = /%(\d+\$)?(l{0,2}d|@)/
        for path in Self.catalogPaths {
            for (key, entry) in try catalog(path) {
                let kinds = key.matches(of: value).map { String($0.output.2) }
                guard Set(kinds).count > 1, let languages = (entry as? [String: Any])?["localizations"] as? [String: Any] else { continue }
                for (language, translation) in languages {
                    guard let unit = (translation as? [String: Any])?["stringUnit"] as? [String: Any],
                          let text = unit["value"] as? String else { continue }
                    let found = text.matches(of: value)
                    if found.allSatisfy({ $0.output.1 == nil }), !text.contains("$#@") {
                        XCTAssertEqual(found.map { String($0.output.2) }, kinds, "\(language): \(key)")
                    }
                }
            }
        }
    }

    func testUserFacingLiteralsExistInTheCatalogs() throws {
        let appKeys = Set(try catalog(Self.catalogPaths[0]).keys)
        let widgetKeys = Set(try catalog(Self.catalogPaths[1]).keys)
        let apis = #"(?:Text|Button|Toggle|Label|navigationTitle|accessibilityLabel|accessibilityValue|accessibilityHint|showToast|L10n\.text|L10n\.format|localized|SectionHeader\(title:|title:|subtitle:|detail:|(?<!\.)body:|eyebrow:|message:|prompt:|placeholder:|hint:|label:)"#
        let regex = try NSRegularExpression(pattern: apis + #"\(?\s*"((?:[^"\\\n]|\\\((?:[^()"]|"[^"]*"|\([^()]*\))*\)|\\.)*)""#)
        var missing: [String: Set<String>] = [:]
        let watchKeys = Set(try catalog(Self.catalogPaths[2]).keys)
        let phone = [("flipabulary", [appKeys]), ("Shared", [appKeys, widgetKeys]), ("Core", [appKeys, widgetKeys])]
        for (folder, catalogs) in phone + Self.watchFolders.map({ ($0, [watchKeys]) }) {
            let root = Self.repositoryRoot.appendingPathComponent(folder)
            let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?
                .compactMap { $0 as? URL }
                .filter { $0.pathExtension == "swift" } ?? []
            XCTAssertFalse(files.isEmpty, "No sources found in \(folder)")
            for file in files {
                let source = try String(contentsOf: file, encoding: .utf8)
                let range = NSRange(source.startIndex..., in: source)
                for match in regex.matches(in: source, range: range) {
                    guard let literalRange = Range(match.range(at: 1), in: source) else { continue }
                    let literal = String(source[literalRange])
                    let template = Self.template(of: literal)
                    guard template.rangeOfCharacter(from: .letters) != nil else { continue }
                    for keys in catalogs where !Self.catalog(keys, contains: template) {
                        let where_ = keys == widgetKeys ? " (widget catalog)" : keys == watchKeys ? " (watch catalog)" : ""
                        missing[template, default: []].insert(file.lastPathComponent + where_)
                    }
                }
            }
        }
        let unexpected = Set(missing.keys).subtracting(Self.knownMissingLiterals)
        XCTAssertTrue(unexpected.isEmpty, "Strings missing from the catalogs:\n\(unexpected.sorted().map { "\($0) in \(missing[$0]!.sorted())" }.joined(separator: "\n"))")
        let fixed = Self.knownMissingLiterals.subtracting(missing.keys)
        XCTAssertTrue(fixed.isEmpty, "Remove fixed strings from knownMissingLiterals: \(fixed.sorted())")
    }

    /// A text that left the source leaves the catalogs too: it is no work for translators and no weight in the app.
    func testEveryCatalogKeyIsUsed() throws {
        let regex = try NSRegularExpression(pattern: #""((?:[^"\\\n]|\\\((?:[^()"]|"[^"]*"|\((?:[^()]|\([^()]*\))*\))*\)|\\.)*)""#)
        func literals(in folders: [String]) throws -> Set<String> {
            var result: Set<String> = []
            for folder in folders {
                let files = FileManager.default.enumerator(at: Self.repositoryRoot.appendingPathComponent(folder), includingPropertiesForKeys: nil)?
                    .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
                for file in files {
                    let source = try String(contentsOf: file, encoding: .utf8)
                    for match in regex.matches(in: source, range: NSRange(source.startIndex..., in: source)) {
                        guard let range = Range(match.range(at: 1), in: source) else { continue }
                        result.insert(Self.slots(in: Self.template(of: String(source[range]))))
                    }
                }
            }
            return result
        }
        for (path, folders) in zip(Self.catalogPaths, [["flipabulary", "Shared", "Core"], ["FlipabularyWidgets", "Shared", "Core"], Self.watchFolders + ["Core"]]) {
            let used = try literals(in: folders)
            // A text of several lines stands in the source as a block, which this search does not read.
            let unused = try catalog(path).keys.filter { !$0.isEmpty && !$0.contains("\n") && !used.contains(Self.slots(in: $0)) }
            XCTAssertEqual(unused.sorted(), [], path)
        }
    }

    private static func slots(in text: String) -> String {
        text.replacingOccurrences(of: specifier, with: "{}", options: .regularExpression)
    }

    /// A source literal with every `\\(...)` replaced by a `{}` placeholder and simple escapes resolved.
    static func template(of literal: String) -> String {
        var result = ""
        var index = literal.startIndex
        while index < literal.endIndex {
            let character = literal[index]
            let next = literal.index(after: index)
            guard character == "\\", next < literal.endIndex else {
                result.append(character)
                index = next
                continue
            }
            if literal[next] == "(" {
                var depth = 0
                var cursor = next
                while cursor < literal.endIndex {
                    if literal[cursor] == "(" { depth += 1 }
                    if literal[cursor] == ")" { depth -= 1; if depth == 0 { break } }
                    cursor = literal.index(after: cursor)
                }
                result += "{}"
                index = cursor < literal.endIndex ? literal.index(after: cursor) : cursor
            } else {
                let escaped: [Character: String] = ["n": "\n", "t": "\t", "\"": "\"", "\\": "\\"]
                result += escaped[literal[next]] ?? String(literal[next])
                index = literal.index(after: next)
            }
        }
        return result
    }

    private static let specifier = #"%(?:\d+\$)?(?:lld|ld|d|@|lf|f|\.\d+f|\.\d+lf)"#

    static func catalog(_ keys: Set<String>, contains template: String) -> Bool {
        guard template.contains("{}") else { return keys.contains(template) }
        let pattern = "^" + template.components(separatedBy: "{}")
            .map(NSRegularExpression.escapedPattern(for:))
            .joined(separator: specifier) + "$"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return false }
        return keys.contains { regex.firstMatch(in: $0, range: NSRange($0.startIndex..., in: $0)) != nil }
    }
}

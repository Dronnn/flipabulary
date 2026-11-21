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
        "FlipabularyWidgets/Localizable.xcstrings"
    ]

    /// Literals used by localized SwiftUI APIs that are missing from both catalogs.
    private static let knownMissingLiterals: Set<String> = [
        "Add your first word or import a deck from Words. You can build sets and widgets whenever you like.",
        "Time, reviews, accuracy, and progress by day and stack."
    ]

    /// Catalog keys without a translation in at least one supported language.
    private static let knownUntranslatedKeys: Set<String> = [
        "%@ widget",
        "Double tap to flip back.",
        "Double tap to show the answer."
    ]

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

    func testUserFacingLiteralsExistInTheCatalogs() throws {
        let keys = try Self.catalogPaths.reduce(into: Set<String>()) { result, path in
            result.formUnion(try catalog(path).keys)
        }
        let pattern = #"(?:Text|Button|Toggle|Label|navigationTitle|accessibilityLabel|accessibilityHint|SectionHeader\(title:|title:|detail:|body:|eyebrow:|message:|prompt:|placeholder:|hint:)\(?\s*"((?:[^"\\\n]|\\.)*)""#
        let regex = try NSRegularExpression(pattern: pattern)
        var missing: [String: Set<String>] = [:]
        for folder in ["flipabulary", "Shared"] {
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
                    guard !literal.contains("\\("),
                          literal.rangeOfCharacter(from: .letters) != nil,
                          !keys.contains(literal) else { continue }
                    missing[literal, default: []].insert(file.lastPathComponent)
                }
            }
        }
        let unexpected = Set(missing.keys).subtracting(Self.knownMissingLiterals)
        XCTAssertTrue(unexpected.isEmpty, "Strings missing from the catalogs: \(unexpected.sorted().map { "\($0) in \(missing[$0]!.sorted())" })")
        let fixed = Self.knownMissingLiterals.subtracting(missing.keys)
        XCTAssertTrue(fixed.isEmpty, "Remove fixed strings from knownMissingLiterals: \(fixed.sorted())")
    }
}

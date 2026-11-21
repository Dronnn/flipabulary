import XCTest
@testable import flipabulary

/// Text built in code (messages, names, dates, durations) must come out in the in-app language,
/// not in English and not in the device language.
@MainActor
final class LocalizationRuntimeTests: XCTestCase {
    private var harness: TestHarness!
    private var savedLanguage: AppLanguage?

    override func setUp() async throws {
        harness = try TestHarness()
        savedLanguage = L10n.language
        L10n.language = .russian
    }

    override func tearDown() async throws {
        L10n.language = savedLanguage
        harness.finish()
        harness = nil
    }

    func testValidationMessagesUseTheAppLanguage() {
        var draft = CardDraft()
        draft.word = String(repeating: "a", count: 203)
        draft.translation = "перевод"
        let validation = draft.validateBasic(stackExists: true)
        XCTAssertEqual(validation.wordError, "Сократите на 3 симв.")
    }

    func testStartingStackIsShownInTheAppLanguageUntilRenamed() throws {
        let stack = harness.makeStack(name: VocabularyStack.defaultName, isDefault: true)
        XCTAssertEqual(stack.displayName, "Мои слова")
        XCTAssertEqual(stack.name, "My words", "the stored name never changes behind the learner")

        stack.name = "Армянский"
        XCTAssertEqual(stack.displayName, "Армянский")
        let other = harness.makeStack(name: VocabularyStack.defaultName, isDefault: false)
        XCTAssertEqual(other.displayName, "My words", "only the starting stack is translated; other names are the learner's text")
    }

    func testGeneratedNamesAreCreatedInTheAppLanguage() throws {
        let plan = ImportPlan(format: .csv, sourceName: "words.csv", decks: [], skippedRows: 0, usesDeckNames: false)
        XCTAssertEqual(plan.suggestedStackName, "Импортированные слова")
        XCTAssertEqual(L10n.format("Word set %lld", 2), "Набор слов 2")
    }

    func testDatesDurationsAndPercentagesUseTheAppLocale() {
        let date = testDate("2026-11-21T09:30:00Z")
        XCTAssertTrue(L10n.dateTime(date).contains("нояб"), L10n.dateTime(date))
        XCTAssertEqual(DurationFormatting.step(86_400), "1 д.")
        XCTAssertEqual(DurationFormatting.step(600), "10 мин")
        XCTAssertEqual(DurationFormatting.largestUnit(3 * 3_600 + 59), "3 ч")
        XCTAssertTrue(L10n.percent(0.45).hasPrefix("45"), L10n.percent(0.45))

        L10n.language = .english
        XCTAssertEqual(DurationFormatting.step(86_400), "1d")
        XCTAssertEqual(DurationFormatting.step(600), "10m")
    }

    func testStorageMessagesKeepTheSystemDetail() {
        let message = L10n.format("The card could not be deleted. %@", "Disk full.")
        XCTAssertEqual(message, "Не удалось удалить карточку. Disk full.")
    }

    func testChosenLanguageIsHandedToTheSystemAndSystemHandsItBack() throws {
        let suite = "flipabulary.languages.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        L10n.applyToSystem(.russian, defaults: defaults)
        XCTAssertEqual(defaults.persistentDomain(forName: suite)?[L10n.systemLanguagesKey] as? [String], ["ru"])
        L10n.applyToSystem(.portugueseBrazil, defaults: defaults)
        XCTAssertEqual(defaults.persistentDomain(forName: suite)?[L10n.systemLanguagesKey] as? [String], ["pt-BR"])
        L10n.applyToSystem(.system, defaults: defaults)
        XCTAssertNil(defaults.persistentDomain(forName: suite)?[L10n.systemLanguagesKey])
        L10n.applyToSystem(nil, defaults: defaults)
        XCTAssertNil(defaults.persistentDomain(forName: suite)?[L10n.systemLanguagesKey])
    }
}

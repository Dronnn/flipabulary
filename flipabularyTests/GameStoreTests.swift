import XCTest
@testable import flipabulary

/// Results of games are kept in a file of their own.
@MainActor
final class GameStoreTests: XCTestCase {
    private var folder: URL!
    private var file: URL { folder.appending(path: "games.json") }

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: folder) }

    private func result(_ kind: GameKind, _ value: Double, size: Int = 12, stars: Int = 1, extra: Double = 0, isAided: Bool = false) -> GameResult {
        GameResult(kind: kind, size: size, date: testDate("2026-12-29T10:00:00Z"), value: value, extra: extra, stars: stars, isAided: isAided)
    }

    func testResultsAndWordsAreThereAfterANewStart() {
        let word = UUID(), store = GameStore(file: file)
        store.add(result(.pairs, 21.4, size: 6, stars: 3), answers: [GameAnswer(wordID: word, isKnown: true), GameAnswer(wordID: word, isKnown: false)])
        let again = GameStore(file: file)
        XCTAssertEqual(again.results, store.results)
        // The first answer about a word counts.
        XCTAssertEqual(again.words[word]?.known, 1)
        XCTAssertEqual(again.words[word]?.retried, 0)
        XCTAssertEqual(again.bestStars(of: .pairs), 3)
    }

    func testRecordsAreKeptPerSizeAndNotWithHelp() {
        let store = GameStore(file: nil)
        store.add(result(.memory, 14), answers: [])
        store.add(result(.memory, 9, size: 8), answers: [])
        store.add(result(.memory, 10, isAided: true), answers: [])
        XCTAssertEqual(store.record(of: .memory, size: 12)?.value, 14)
        store.add(result(.memory, 12), answers: [])
        XCTAssertEqual(store.record(of: .memory, size: 12)?.value, 12, "Fewer moves are better")
        store.add(result(.sprint, 20, size: 0), answers: [])
        store.add(result(.sprint, 25, size: 0), answers: [])
        XCTAssertEqual(store.record(of: .sprint, size: 0)?.value, 25, "More points are better")
    }

    func testAnUnreadableFileIsPutAsideAndNotWrittenOver() throws {
        try Data("no json".utf8).write(to: file)
        let store = GameStore(file: file)
        XCTAssertTrue(store.results.isEmpty)
        store.add(result(.odd, 8), answers: [])
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        let aside = try XCTUnwrap(names.first { $0.contains("unreadable") })
        XCTAssertEqual(try Data(contentsOf: folder.appending(path: aside)), Data("no json".utf8))
        XCTAssertEqual(GameStore(file: file).results.count, 1)
    }

    func testMergedWordsKeepTheirAnswers() {
        let old = UUID(), new = UUID(), store = GameStore(file: nil)
        store.add(result(.odd, 8), answers: [GameAnswer(wordID: old, isKnown: true), GameAnswer(wordID: new, isKnown: false)])
        store.moveWords([old: new])
        XCTAssertNil(store.words[old])
        XCTAssertEqual(store.words[new]?.known, 1)
        XCTAssertEqual(store.words[new]?.retried, 1)
    }

    func testDeletedWordsLeaveTheStatistics() {
        let word = UUID(), other = UUID(), store = GameStore(file: nil)
        store.add(result(.odd, 8), answers: [GameAnswer(wordID: word, isKnown: true), GameAnswer(wordID: other, isKnown: true)])
        store.forgetWords(except: [word])
        XCTAssertEqual(Array(store.words.keys), [word])
        // The last one is deleted too; the games stay.
        store.forgetWords(except: [])
        XCTAssertTrue(store.words.isEmpty)
        XCTAssertEqual(store.results.count, 1)
    }

    func testClearingLeavesNothingBehind() {
        let store = GameStore(file: file)
        store.add(result(.fall, 12, size: 0), answers: [GameAnswer(wordID: UUID(), isKnown: true)])
        store.clear()
        XCTAssertTrue(GameStore(file: file).results.isEmpty)
        XCTAssertTrue(GameStore(file: file).words.isEmpty)
    }

    func testPreferencesOfTheGamesSurviveAndOldOnesAreRead() throws {
        var preferences = AppPreferences()
        preferences.gameSizes = ["memory": 16]
        preferences.gamesHaveSound = false
        preferences.gameRulesSeen = [.bingo]
        preferences.gameKeyboards = ["ko": true]
        let data = try JSONEncoder().encode(preferences)
        XCTAssertEqual(try JSONDecoder().decode(AppPreferences.self, from: data), preferences)
        // The file of version 1.9 has none of these fields.
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        for key in ["gameChoice", "gameSizes", "gamesHaveSound", "gameRulesSeen", "gameKeyboards"] { old.removeValue(forKey: key) }
        let read = try JSONDecoder().decode(AppPreferences.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertEqual(read.gameSizes, [:])
        XCTAssertTrue(read.gamesHaveSound)
        XCTAssertTrue(read.gameRulesSeen.isEmpty)
    }
}

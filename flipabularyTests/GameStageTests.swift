import SwiftData
import XCTest
@testable import flipabulary

/// Beginning, leaving and ending of a game.
@MainActor
final class GameStageTests: XCTestCase {
    private let suite = "stage.tests.\(UUID().uuidString)"
    private var services: AppServices!
    private var app: AppEnvironment!
    private var words: [VocabularyCard] = []

    override func setUp() async throws {
        let schema = FlipabularySchema.schema
        services = AppServices(
            container: try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)]),
            defaults: try XCTUnwrap(UserDefaults(suiteName: suite))
        )
        app = AppEnvironment(services: services)
        let stack = try app.library.createStack(named: "Travel").get()
        words = ["bridge", "ticket", "luggage", "delay", "receipt", "map", "train", "window", "key", "door"].map {
            VocabularyCard(word: $0, translation: "\($0) translated", stack: stack, createdAt: .now)
        }
        words.forEach(app.library.modelContext.insert)
        try app.library.modelContext.save()
    }

    override func tearDown() async throws {
        await services.maintenance.waitForPublication()
        UserDefaults.standard.removePersistentDomain(forName: suite)
        (app, services, words) = (nil, nil, [])
    }

    private func stage(_ kind: GameKind) -> GameStage {
        GameStage(launch: GameLaunch(kind: kind, hall: GameHall(app: app)), app: app)
    }

    private func finish(_ stage: GameStage) {
        stage.finish(size: 0, value: 10, stars: 2, detail: "", answers: [], lines: [])
    }

    func testAGameThatIsClosedWhileItsWordsArePreparedDoesNotBegin() async {
        let stage = stage(.sprint)
        stage.start()
        XCTAssertTrue(stage.isPreparing)
        XCTAssertTrue(stage.close())
        await stage.ready()
        XCTAssertEqual(stage.phase, .start)
        XCTAssertNil(stage.round)
        XCTAssertNil(stage.count)
        XCTAssertNil(services.games.seen[.sprint])
        XCTAssertFalse(stage.isPreparing)

        // The same page can still begin one.
        stage.start()
        await stage.ready()
        XCTAssertEqual(stage.phase, .playing)
        stage.leave()
    }

    func testAGameThatWasLeftLeavesNoResult() async {
        let stage = stage(.sprint)
        stage.start()
        await stage.ready()
        stage.leave()
        finish(stage)
        XCTAssertEqual(stage.phase, .playing)
        XCTAssertTrue(services.games.results(of: .sprint).isEmpty)

        stage.start()
        await stage.ready()
        finish(stage)
        finish(stage)
        XCTAssertEqual(stage.phase, .result)
        XCTAssertEqual(services.games.results(of: .sprint).count, 1)
    }

    /// The board keeps its words, so the voice does as well.
    func testAWordChangedDuringTheGameIsHeardAsItStands() async throws {
        words.forEach { $0.recording = Data([1, 2, 3]) }
        let stage = stage(.memory)
        stage.start()
        await stage.ready()
        let id = try XCTUnwrap(stage.words?.words.first?.id), card = try XCTUnwrap(app.library.card(id: id)), word = card.word
        XCTAssertNotNil(stage.heard(id)?.recording)
        card.word = "something else"
        let heard = stage.heard(id)
        XCTAssertNil(heard?.recording)
        if let heard { XCTAssertEqual(heard.word, word) }
        stage.leave()
    }
}

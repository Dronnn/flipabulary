import XCTest
@testable import flipabulary

/// The file and the settings the app shares with its widgets, borrowed for one test and given back afterwards.
@MainActor
final class BorrowedAppGroup {
    let defaults: UserDefaults
    private let file: URL
    private let savedFile: Data?
    private let savedSettings: [String: Any]
    private static var hostHasPublished = false

    init() async throws {
        file = try XCTUnwrap(WidgetSnapshotStore.shared.fileURL)
        defaults = try XCTUnwrap(UserDefaults(suiteName: WidgetSnapshotStore.appGroupID))
        await Self.waitForOthers(file)
        savedFile = try? Data(contentsOf: file)
        savedSettings = defaults.dictionaryRepresentation().filter { Self.isOurs($0.key) }
        clear()
    }

    func publish(_ snapshot: WidgetSnapshot) throws {
        try WidgetSnapshotStore.shared.save(snapshot)
    }

    func removeFile() {
        try? FileManager.default.removeItem(at: file)
    }

    func giveBack() {
        clear()
        savedSettings.forEach { defaults.set($1, forKey: $0) }
        guard let savedFile else { return }
        try? savedFile.write(to: file, options: .atomic)
        // An old date: the next test need not wait for this write to settle.
        try? FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -3_600)], ofItemAtPath: file.path)
    }

    private func clear() {
        removeFile()
        defaults.dictionaryRepresentation().keys.filter(Self.isOurs).forEach(defaults.removeObject)
    }

    private static func isOurs(_ key: String) -> Bool { key.hasPrefix("flipabulary.") }

    /// The app these tests run in publishes its own library after its launch, and so do tests that build all services.
    private static func waitForOthers(_ file: URL) async {
        func age() -> TimeInterval? {
            let attributes = try? FileManager.default.attributesOfItem(atPath: file.path)
            return (attributes?[.modificationDate] as? Date).map { Date().timeIntervalSince($0) }
        }
        _ = await eventually(10) { hostHasPublished || (age() ?? .infinity) < Date().timeIntervalSince(launch) }
        hostHasPublished = true
        _ = await eventually(10) { (age() ?? .infinity) > 1 }
    }

    private static let launch: Date = {
        var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride
        var name = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        sysctl(&name, 4, &info, &size, nil, 0)
        let start = info.kp_proc.p_starttime
        return Date(timeIntervalSince1970: Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000)
    }()
}

/// True as soon as the condition holds, false when it does not within the time.
@MainActor
func eventually(_ seconds: TimeInterval = 5, _ condition: () -> Bool) async -> Bool {
    let end = Date().addingTimeInterval(seconds)
    while !condition() {
        guard Date() < end else { return false }
        try? await Task.sleep(for: .milliseconds(20))
    }
    return true
}

/// The buttons of the word card on the Home Screen, from the tap to what the widget shows next.
@MainActor
final class WidgetButtonTests: XCTestCase {
    private var group: BorrowedAppGroup!

    override func setUp() async throws { group = try await BorrowedAppGroup() }
    override func tearDown() async throws { group.giveBack() }

    private func stack(_ words: [String]) -> WidgetStackSnapshot {
        WidgetStackSnapshot(
            id: UUID(), name: "Stack", savedCount: words.count, dueCount: 0, learnedCount: 0, learningCount: 0, newCount: 0,
            cards: words.map {
                WidgetCardSnapshot(id: UUID(), word: $0, translation: "t-\($0)", lifecycle: "learning", repeatCount: 0, threshold: 5, dueAt: nil, createdAt: .distantPast)
            }
        )
    }

    private func publish(_ stacks: [WidgetStackSnapshot]) throws {
        var snapshot = WidgetSnapshot.empty
        snapshot.stacks = stacks
        try group.publish(snapshot)
    }

    /// The word on the widget and whether it shows the translation, read the way the widget reads it.
    private func shown(_ source: LockScreenSource) throws -> (word: String, isTurned: Bool)? {
        let snapshot = try XCTUnwrap(WidgetSnapshotStore.shared.load())
        let entry = CardProvider.entry(snapshot, source: source, position: .load(source), look: .cards)
        guard case .card(let card, let turns) = entry.content else { return nil }
        return (card.word, turns % 2 == 1)
    }

    private func tap(_ source: LockScreenSource, next: Bool) async throws {
        _ = try await TurnWidgetCardIntent(source, goesOn: next).perform()
    }

    func testTurnShowsTheTranslationAndNextGoesThroughAllWords() async throws {
        let words = ["a", "b", "c", "d"]
        try publish([stack(words)])
        var seen: [String] = []
        for _ in words {
            let before = try XCTUnwrap(shown(.all))
            XCTAssertFalse(before.isTurned, "every word begins with its front")
            try await tap(.all, next: false)
            let after = try XCTUnwrap(shown(.all))
            XCTAssertEqual(after.word, before.word)
            XCTAssertTrue(after.isTurned)
            seen.append(after.word)
            try await tap(.all, next: true)
        }
        XCTAssertEqual(seen.sorted(), words)
        XCTAssertNotEqual(try shown(.all)?.word, seen.last)
    }

    func testQuickTapsOnTheCardAreAllCounted() async throws {
        try publish([stack(["a", "b", "c", "d", "e"])])
        var expected: [String] = []
        for _ in 0..<4 {
            expected.append(try XCTUnwrap(shown(.all)?.word))
            try await tap(.all, next: true)
        }
        let last = try shown(.all)?.word
        WidgetCardPosition().save(.all)
        XCTAssertEqual(try shown(.all)?.word, expected[0])
        try await withThrowingTaskGroup(of: Void.self) { taps in
            for _ in 0..<4 { taps.addTask { _ = try await TurnWidgetCardIntent(.all, goesOn: true).perform() } }
            try await taps.waitForAll()
        }
        XCTAssertEqual(try shown(.all)?.word, last)
    }

    func testWidgetsWithDifferentWordsDoNotTurnEachOther() async throws {
        let first = stack(["a", "b", "c"]), second = stack(["x", "y", "z"])
        try publish([first, second])
        let one = LockScreenSource.stack(first.id), two = LockScreenSource.stack(second.id)
        let before = try XCTUnwrap(shown(two))
        try await tap(one, next: true)
        let word = try shown(one)?.word
        try await tap(one, next: false)
        XCTAssertEqual(try shown(one)?.word, word, "each goes on from its own place")
        XCTAssertEqual(try shown(one)?.isTurned, true)
        XCTAssertEqual(try shown(two)?.word, before.word)
        XCTAssertEqual(try shown(two)?.isTurned, false)
        XCTAssertEqual(LockScreenUsage.load(group.defaults).days, 0, "the Home Screen is not the Lock Screen")
    }

    func testATapWithoutTheWordsKeepsThePlace() async throws {
        let words = stack(["a", "b", "c"]), source = LockScreenSource.stack(words.id)
        try publish([words])
        try await tap(source, next: true)
        let before = try XCTUnwrap(shown(source))

        // The widget still shows the old picture when its stack is deleted, or before the first unlock.
        try publish([])
        try await tap(source, next: true)
        XCTAssertNil(try shown(source))
        group.removeFile()
        try await tap(source, next: true)
        try publish([words])
        XCTAssertEqual(try shown(source)?.word, before.word)

        try publish([stack([])])
        try await tap(.all, next: false)
        XCTAssertNil(try shown(.all))
        try publish([words])
        XCTAssertEqual(try shown(.all)?.isTurned, false, "a tap on an empty widget turns nothing")
    }
}

import SwiftData
import XCTest
@testable import flipabulary

/// No room on the phone while words are deleted: everything stays as it was, and a second try works.
@MainActor
final class FailedDeletionTests: XCTestCase {
    private struct SaveError: Error {}
    private var folder: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "failed.deletion.\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: folder) }

    /// A library opened anew: nothing of it is in the memory yet, as after a start of the app.
    private func reopened() throws -> TestHarness {
        let url = folder.appending(path: "library.store")
        try fill(url)
        return try TestHarness(storeURL: url)
    }

    private func fill(_ url: URL) throws {
        let harness = try TestHarness(storeURL: url)
        defer { harness.finish() }
        for name in ["Kitchen", "Tools"] {
            let stack = try harness.library.createStack(named: name).get()
            for number in 0..<3 {
                let card = VocabularyCard(word: "\(name) \(number)", translation: "t\(number)", stack: stack, createdAt: harness.clock.now)
                harness.context.insert(card)
                card.tags = harness.library.resolveTags(["home"])
                harness.context.insert(ReviewEvent(
                    presentationID: UUID(), sessionID: UUID(), cardID: card.id, grade: .good, timestamp: harness.clock.now, beforeRepeatCount: 0,
                    afterRepeatCount: 1, beforeLifecycle: .new, afterLifecycle: .learning, rulesVersion: 1, card: card
                ))
                harness.context.insert(PracticeAnswer(
                    id: UUID(), sessionID: UUID(), mode: .quiz, result: .right, isRepeat: false, seconds: 2, timestamp: harness.clock.now, card: card
                ))
            }
        }
        try harness.context.save()
    }

    private struct Counts: Equatable { var stacks, cards, states, events, answers, tags: Int }

    private func counts(_ harness: TestHarness) throws -> Counts {
        try Counts(
            stacks: harness.context.fetchCount(FetchDescriptor<VocabularyStack>()), cards: harness.context.fetchCount(FetchDescriptor<VocabularyCard>()),
            states: harness.context.fetchCount(FetchDescriptor<CardLearningState>()), events: harness.context.fetchCount(FetchDescriptor<ReviewEvent>()),
            answers: harness.context.fetchCount(FetchDescriptor<PracticeAnswer>()), tags: harness.context.fetchCount(FetchDescriptor<VocabularyTag>())
        )
    }

    private func check<Value>(
        removes words: Int, _ line: UInt = #line, _ work: (TestHarness) throws -> Result<Value, LibraryWriteError>
    ) throws {
        let harness = try reopened()
        defer { harness.finish() }
        let before = try counts(harness)
        harness.library.saveOverride = { throw SaveError() }
        guard case .failure(.storage) = try work(harness) else { return XCTFail("must fail", line: line) }
        XCTAssertEqual(try counts(harness), before, line: line)
        XCTAssertEqual(harness.library.stack(named: "Kitchen")?.cards.count, 3, line: line)
        XCTAssertEqual(harness.library.stack(named: "Kitchen")?.cards.first?.tags.count, 1, line: line)

        harness.library.saveOverride = nil
        _ = try work(harness).get()
        let after = try counts(harness)
        XCTAssertEqual(after.cards, before.cards - words, line: line)
        XCTAssertEqual([after.states, after.events, after.answers], [before.states - words, before.events - words, before.answers - words], line: line)
    }

    private func kitchen(_ harness: TestHarness) throws -> VocabularyStack { try XCTUnwrap(harness.library.stack(named: "Kitchen")) }

    func testAWord() throws {
        try check(removes: 1) { harness in harness.library.deleteCard(try XCTUnwrap(self.kitchen(harness).cards.first)) }
    }

    func testAStackWithItsWords() throws {
        try check(removes: 3) { harness in harness.library.deleteStack(try self.kitchen(harness), mode: .deleteCards) }
    }

    func testAStackWithoutItsWords() throws {
        try check(removes: 0) { harness in harness.library.deleteStack(try self.kitchen(harness), mode: .moveCardsToDefault) }
    }

    func testStacksThatBecomeOne() throws {
        let harness = try reopened()
        defer { harness.finish() }
        let before = try counts(harness), ids = harness.library.stacks().filter { !$0.isDefault }.map(\.id)
        // The same word twice: one of them is deleted.
        let twin = try XCTUnwrap(harness.library.stack(named: "Tools")?.cards.first), word = try XCTUnwrap(kitchen(harness).cards.first)
        (twin.word, twin.translation) = (word.word, word.translation)
        try harness.context.save()
        harness.library.saveOverride = { throw SaveError() }
        guard case .failure = harness.library.mergeStacks(ids, named: "Both", deleteOriginals: true) else { return XCTFail("must fail") }
        XCTAssertEqual(try counts(harness), before)
        harness.library.saveOverride = nil
        _ = try harness.library.mergeStacks(ids, named: "Both", deleteOriginals: true).get()
        XCTAssertEqual(harness.library.stack(named: "Both")?.cards.count, 5)
    }
}

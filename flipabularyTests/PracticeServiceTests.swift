import XCTest
import SwiftData
@testable import flipabulary

@MainActor
final class PracticeServiceTests: XCTestCase {
    private struct SaveError: Error {}

    private var harness: TestHarness!
    private var service: PracticeService!
    private var stack: VocabularyStack!
    private var cards: [VocabularyCard] = []

    override func setUp() async throws {
        harness = try TestHarness()
        service = PracticeService(modelContext: harness.context, clock: harness.clock, seedProvider: { 7 })
        stack = harness.makeStack()
        cards = [("apple", "яблоко"), ("river", "река"), ("cloud", "облако"), ("stone", "камень"), ("bread", "хлеб"), ("night", "ночь")]
            .map { harness.makeCard(word: $0.0, translation: $0.1, stack: stack) }
        try harness.save()
    }

    override func tearDown() async throws {
        harness.finish()
    }

    private func start(_ modes: Set<PracticeMode>, _ count: Int = 6) throws -> PracticeRun {
        try XCTUnwrap(service.start(wordIDs: cards.map(\.id), modes: modes, count: count))
    }

    private func answers() throws -> [PracticeAnswer] {
        try harness.context.fetch(FetchDescriptor<PracticeAnswer>(sortBy: [SortDescriptor(\.timestamp)]))
    }

    private func sessions() throws -> [PracticeSession] {
        try harness.context.fetch(FetchDescriptor<PracticeSession>())
    }

    /// Answers the question on the screen and goes on.
    private func answer(_ run: PracticeRun, _ result: PracticeResult, after seconds: TimeInterval = 2) throws {
        let question = try XCTUnwrap(run.current)
        for id in question.wordIDs {
            harness.clock.advance(by: seconds)
            XCTAssertEqual(run.record(result, for: id, in: question.id), .saved)
        }
        run.next()
    }

    /// Every mode alone, every two, every three and all together: each starts, is asked and comes to its end.
    func testEveryChoiceOfModesRunsToItsEnd() throws {
        for (card, example) in zip(cards, ["An apple a day", "The river is long", "A cloud in the sky"]) {
            card.sourceExample = example
            card.translatedExample = "Пример для слова"
        }
        try harness.save()
        let modes = PracticeMode.available
        var choices = [Set(modes)]
        for first in modes.indices {
            for second in first..<modes.count {
                for third in second..<modes.count { choices.append([modes[first], modes[second], modes[third]]) }
            }
        }
        choices = Array(Set(choices))
        XCTAssertEqual(choices.count, 10 + 45 + 120 + 1)
        let ids = cards.prefix(3).map(\.id)
        for chosen in choices {
            let name = "\(chosen.map(\.rawValue).sorted())"
            let run = try XCTUnwrap(service.start(wordIDs: ids, modes: chosen, count: 3), name)
            XCTAssertEqual(Set(run.wordIDs), Set(ids), name)
            var asked: Set<String> = [], number = 0, missed = 0
            while let question = run.current, number < 100 {
                number += 1
                if question.repeatNumber == 0 {
                    for id in question.wordIDs { asked.insert("\(id) \(question.mode)") }
                }
                switch question.mode {
                case .quiz, .reverseQuiz, .gap: XCTAssertEqual(run.choices.count, 4, name)
                case .trueFalse: XCTAssertEqual(run.choices.count, 1, name)
                case .letters, .mixedLetters: XCTAssertNotNil(run.letters, name)
                case .missingLetters: XCTAssertNotNil(run.missingLetters, name)
                case .sentence: XCTAssertNotNil(run.sentence, name)
                default: break
                }
                // The first one is a mistake and comes back.
                if number == 1 { missed = question.wordIDs.count }
                try answer(run, number == 1 ? .wrong : .right)
            }
            XCTAssertTrue(run.isFinished, name)
            XCTAssertEqual(asked.count, 3 * chosen.count, name)
            XCTAssertEqual([run.answered, run.total], [3 * chosen.count, 3 * chosen.count], name)
            XCTAssertEqual(run.summary.words, 3, name)
            XCTAssertEqual(run.summary.mistakes.count, missed, name)
        }
    }

    /// A word asked in several modes counts once, and as right only when it was right everywhere.
    func testAWordMissedInOneOfSeveralModesIsOneMistake() throws {
        let run = try XCTUnwrap(service.start(wordIDs: [cards[0].id], modes: [.quiz, .letters, .typing], count: 1))
        XCTAssertEqual(run.total, 3)
        for number in 1...3 {
            XCTAssertEqual(run.position, number)
            XCTAssertEqual(run.record(.wrong, for: cards[0].id, in: try XCTUnwrap(run.current).id), .saved)
            if number < 3 { XCTAssertEqual(run.countAsRight(cards[0].id), .saved) }
            XCTAssertEqual(run.position, number)
            run.next()
        }
        XCTAssertFalse(run.isFinished, "the last one comes back")
        try answer(run, .right)
        XCTAssertTrue(run.isFinished)
        XCTAssertEqual(run.summary.words, 1)
        XCTAssertEqual(run.summary.right, 0)
        XCTAssertEqual(run.summary.mistakes, [cards[0].id])
        XCTAssertEqual(run.missedMode(of: cards[0].id), .typing)
    }

    /// The counter waits while a word comes back.
    func testAWordComesBackUntilItIsRight() throws {
        let run = try XCTUnwrap(service.start(wordIDs: [cards[0].id], modes: [.letters, .typing], count: 1))
        for number in 0..<30 {
            XCTAssertEqual(run.current?.mode, .letters)
            XCTAssertEqual(run.current?.repeatNumber, number)
            XCTAssertEqual([run.position, run.total], [number == 0 ? 1 : 2, 2])
            try answer(run, .wrong)
        }
        try answer(run, .right)
        XCTAssertEqual(run.current?.mode, .typing)
        XCTAssertEqual(run.current?.repeatNumber, 0)
        try answer(run, .right)
        XCTAssertTrue(run.isFinished)
        XCTAssertEqual(try answers().count, 32)
        XCTAssertEqual(run.summary.mistakes, [cards[0].id])
    }

    /// Shortened in another window: letters cannot be missing any more, and no mode asks it a second time instead.
    func testAChangedWordLeavesOnlyTheModeThatCannotAskIt() throws {
        let run = try start([.quiz, .missingLetters, .typing], 3)
        for _ in 0..<3 { try answer(run, .right) }
        let changed = try XCTUnwrap(run.queue.questions[4].wordIDs.first)
        try XCTUnwrap(try service.card(changed)).word = "x"
        try harness.save()
        var asked: [PracticeMode] = []
        while let question = run.current, asked.count < 20 {
            if question.wordIDs == [changed] { asked.append(question.mode) }
            try answer(run, .right)
        }
        XCTAssertEqual(asked, [.typing])
        XCTAssertEqual([run.answered, run.total], [8, 8])
    }

    func testAModeCanBeSkipped() throws {
        let run = try start([.quiz, .letters, .typing], 3)
        try answer(run, .wrong)
        XCTAssertEqual([run.position, run.total], [2, 9])
        // An answer is on the screen: it counts.
        let second = try XCTUnwrap(run.current)
        XCTAssertEqual(run.record(.right, for: second.wordIDs[0], in: second.id), .saved)
        run.skipMode()
        XCTAssertEqual(run.current?.mode, .letters)
        XCTAssertEqual([run.position, run.total, run.answered], [3, 8, 2])
        run.skipMode()
        XCTAssertEqual(run.current?.mode, .typing)
        XCTAssertFalse(run.queue.hasNextMode)
        for _ in 0..<3 { try answer(run, .right) }
        XCTAssertTrue(run.isFinished)
        XCTAssertEqual(run.summary.words, 3)
        XCTAssertEqual(run.summary.mistakes.count, 1)
        XCTAssertEqual(try answers().count, 5)
    }

    func testADeletedWordLeavesTheCounter() throws {
        let run = try start([.typing], 3)
        try answer(run, .right)
        let onScreen = try XCTUnwrap(run.current?.wordIDs.first)
        let later = try XCTUnwrap(run.wordIDs.last)
        XCTAssertNotEqual(onScreen, later)
        XCTAssertEqual([run.position, run.total], [2, 3])
        harness.context.delete(try XCTUnwrap(cards.first { $0.id == onScreen }))
        try harness.save()
        XCTAssertEqual(run.record(.right, for: onScreen, in: try XCTUnwrap(run.current?.id)), .ignored)
        XCTAssertEqual([run.position, run.total], [2, 2])
        XCTAssertEqual(run.current?.wordIDs, [later])
        try answer(run, .right)
        XCTAssertTrue(run.isFinished)
        XCTAssertEqual([run.answered, run.total], [2, 2])
    }

    func testAnAnswerToAChangedWordDoesNotCount() throws {
        let run = try start([.typing], 1)
        let question = try XCTUnwrap(run.current), id = question.wordIDs[0]
        let card = try XCTUnwrap(cards.first { $0.id == id })
        card.word = "changed"
        try harness.save()
        XCTAssertEqual(run.record(.right, for: id, in: question.id), .ignored)
        XCTAssertEqual(try answers().count, 0)
        XCTAssertEqual(run.pool.word(id)?.word, "changed")
        let next = try XCTUnwrap(run.current)
        XCTAssertNotEqual(next.id, question.id, "the screen starts anew")
        XCTAssertEqual(run.record(.right, for: id, in: next.id), .saved)
    }

    func testTheLastOpenWordOfARoundIsDeleted() throws {
        let run = try XCTUnwrap(service.start(wordIDs: cards.prefix(2).map(\.id), modes: [.pairs], count: 2))
        let question = try XCTUnwrap(run.current)
        XCTAssertEqual(run.record(.right, for: question.wordIDs[0], in: question.id), .saved)
        harness.context.delete(try XCTUnwrap(cards.first { $0.id == question.wordIDs[1] }))
        try harness.save()
        XCTAssertEqual(run.record(.right, for: question.wordIDs[1], in: question.id), .ignored)
        XCTAssertTrue(run.isFinished, "the other word is not asked again")
        XCTAssertEqual(run.summary.words, 1)
        XCTAssertEqual(try answers().count, 1)
    }

    func testAPracticeLeavesTheScheduleAlone() throws {
        let before = cards.map(\.snapshot)
        let run = try start([.quiz, .typing], 4)
        XCTAssertTrue(try sessions().isEmpty, "opening a practice saves nothing")
        for _ in 0..<8 { try answer(run, .right) }
        XCTAssertTrue(run.isFinished)
        XCTAssertEqual(cards.map(\.snapshot), before)
        XCTAssertEqual(cards.map { $0.learningState?.totalGrades }, [0, 0, 0, 0, 0, 0])
        XCTAssertEqual(try harness.context.fetchCount(FetchDescriptor<ReviewEvent>()), 0)
        XCTAssertEqual(try harness.context.fetchCount(FetchDescriptor<ReviewSession>()), 0)
        XCTAssertEqual(try harness.context.fetchCount(FetchDescriptor<DailyAdmissionRecord>()), 0)
        let session = try XCTUnwrap(sessions().first)
        XCTAssertEqual(session.modes, [.quiz, .typing])
        XCTAssertEqual(session.plannedWords, 4)
        XCTAssertEqual(session.endedAt, harness.clock.now)
        XCTAssertEqual(session.startedAt, harness.clock.now.addingTimeInterval(-16))
        XCTAssertEqual(run.summary, .init(words: 4, mistakes: [], seconds: 16))
    }

    func testOneAnswerPerQuestion() throws {
        let run = try start([.quiz], 2)
        let question = try XCTUnwrap(run.current), id = question.wordIDs[0]
        run.next()
        XCTAssertEqual(run.current, question, "no way on without an answer")
        XCTAssertEqual(run.record(.right, for: id, in: question.id), .saved)
        XCTAssertEqual(run.record(.wrong, for: id, in: question.id), .ignored)
        XCTAssertEqual(run.record(.right, for: UUID(), in: question.id), .ignored)
        run.next()
        XCTAssertEqual(run.record(.right, for: id, in: question.id), .ignored, "a late tap on the old question")
        XCTAssertEqual(try answers().map(\.id), [question.id])
        XCTAssertEqual(try answers().first?.card?.id, id)
    }

    func testMistakesComeBackAndOnlyTheFirstAnswerCounts() throws {
        let run = try start([.typing], 2)
        let missed = try XCTUnwrap(run.current?.wordIDs.first)
        try answer(run, .wrong)
        try answer(run, .almost)
        XCTAssertEqual(run.current?.wordIDs, [missed])
        try answer(run, .right)
        XCTAssertTrue(run.isFinished)
        XCTAssertEqual(run.summary, .init(words: 2, mistakes: [missed], seconds: 6))
        XCTAssertEqual(try answers().map(\.isRepeat), [false, false, true])
    }

    func testCountAsRightChangesTheSavedAnswer() throws {
        let run = try start([.typing], 1)
        let question = try XCTUnwrap(run.current), id = question.wordIDs[0]
        XCTAssertEqual(run.countAsRight(id), .ignored)
        XCTAssertEqual(run.record(.wrong, for: id, in: question.id), .saved)
        XCTAssertEqual(run.countAsRight(id), .saved)
        XCTAssertEqual(run.countAsRight(id), .ignored)
        run.next()
        XCTAssertTrue(run.isFinished, "the word does not come back")
        XCTAssertEqual(try answers().map(\.result), [.helped])
        XCTAssertEqual(run.summary.right, 1)
        XCTAssertEqual(run.summary.mistakes, [])
    }

    func testAFailedSaveKeepsTheQuestion() throws {
        let run = try start([.typing], 1)
        let question = try XCTUnwrap(run.current), id = question.wordIDs[0]
        service.saveOverride = { throw SaveError() }
        guard case .failure = run.record(.wrong, for: id, in: question.id) else { return XCTFail("must report the failure") }
        run.next()
        XCTAssertEqual(run.current, question)
        XCTAssertEqual(run.summary, .init())
        XCTAssertTrue(try answers().isEmpty)
        XCTAssertTrue(try sessions().isEmpty)
        service.saveOverride = nil
        XCTAssertEqual(run.record(.wrong, for: id, in: question.id), .saved)
        service.saveOverride = { throw SaveError() }
        guard case .failure = run.countAsRight(id) else { return XCTFail("must report the failure") }
        XCTAssertEqual(run.result(of: id), .wrong)
        service.saveOverride = nil
        XCTAssertEqual(try answers().map(\.result), [.wrong])
        XCTAssertEqual(try sessions().count, 1)
    }

    func testPairsSaveOneAnswerPerWord() throws {
        let run = try start([.pairs], 3)
        let question = try XCTUnwrap(run.current)
        XCTAssertEqual(question.wordIDs.count, 3)
        harness.clock.advance(by: 3)
        XCTAssertEqual(run.record(.wrong, for: question.wordIDs[0], in: question.id), .saved)
        XCTAssertEqual(run.record(.right, for: question.wordIDs[0], in: question.id), .ignored, "the first attempt counts")
        run.next()
        XCTAssertEqual(run.current?.id, question.id)
        harness.clock.advance(by: 1)
        XCTAssertEqual(run.record(.right, for: question.wordIDs[1], in: question.id), .saved)
        XCTAssertEqual(run.record(.right, for: question.wordIDs[2], in: question.id), .saved)
        run.next()
        XCTAssertTrue(run.isFinished, "the pair of the missed word was found in the round")
        XCTAssertEqual(try answers().map(\.seconds).sorted(), [0, 1, 3])
        XCTAssertEqual(Set(try answers().map(\.id)).count, 3)
    }

    func testTimeStopsInTheBackground() throws {
        let run = try start([.quiz], 1)
        harness.clock.advance(by: 5)
        run.pause()
        harness.clock.advance(by: 600)
        run.resume()
        run.resume()
        harness.clock.advance(by: 2)
        let question = try XCTUnwrap(run.current)
        XCTAssertEqual(run.record(.right, for: question.wordIDs[0], in: question.id), .saved)
        XCTAssertEqual(try answers().first?.seconds, 7)
    }

    func testClosingEarlyKeepsTheAnswers() throws {
        let run = try start([.quiz], 3)
        try answer(run, .right)
        run.finish()
        XCTAssertNil(run.current)
        XCTAssertEqual(try answers().count, 1)
        XCTAssertNotNil(try sessions().first?.endedAt)
        let unused = try start([.quiz], 3)
        unused.finish()
        XCTAssertEqual(try sessions().count, 1, "without an answer there was no practice")
    }

    func testInterruptedPracticesEndAtTheirLastAnswer() throws {
        let run = try start([.quiz], 3)
        try answer(run, .right)
        let last = harness.clock.now
        harness.clock.advance(by: 86_400)
        PracticeService(modelContext: harness.context, clock: harness.clock).endInterrupted()
        XCTAssertEqual(try sessions().map(\.endedAt), [last])
    }

    func testWordsChangedInAnotherWindow() throws {
        let run = try start([.letters], 4)
        let ids = run.queue.questions.map { $0.wordIDs[0] }
        // The second is deleted, the third becomes a phrase, the fourth gets another word.
        let second = try XCTUnwrap(try service.card(ids[1])), third = try XCTUnwrap(try service.card(ids[2])), fourth = try XCTUnwrap(try service.card(ids[3]))
        third.word = "ice cream"
        fourth.word = "castle"
        harness.library.deleteCards([second])
        try harness.save()
        try answer(run, .right)
        XCTAssertEqual(run.current?.wordIDs, [ids[2]])
        XCTAssertEqual(run.current?.mode, .letters)
        XCTAssertEqual(run.letters?.answer, Array("ice cream"), "a phrase is put together with its spaces")
        try answer(run, .right)
        XCTAssertEqual(run.current?.mode, .letters)
        XCTAssertEqual(run.pool.word(ids[3])?.word, "castle")
        try answer(run, .right)
        XCTAssertTrue(run.isFinished)
        XCTAssertEqual(run.summary.words, 3)
    }

    func testTheWordOnTheScreenIsDeleted() throws {
        let run = try start([.quiz], 2)
        let question = try XCTUnwrap(run.current)
        harness.library.deleteCards([try XCTUnwrap(try service.card(question.wordIDs[0]))])
        try harness.save()
        XCTAssertEqual(run.record(.right, for: question.wordIDs[0], in: question.id), .ignored)
        XCTAssertNotEqual(run.current?.id, question.id)
        try answer(run, .wrong)
        // Deleted between the answer and "Continue".
        let last = try XCTUnwrap(run.current)
        XCTAssertEqual(run.record(.wrong, for: last.wordIDs[0], in: last.id), .saved)
        harness.library.deleteCards([try XCTUnwrap(try service.card(last.wordIDs[0]))])
        try harness.save()
        run.next()
        XCTAssertTrue(run.isFinished)
        XCTAssertEqual(run.summary.words, 1)
    }

    func testOnceMoreAsksTheSameWordsAndModes() throws {
        let run = try start([.quiz, .typing], 6)
        let missed = try XCTUnwrap(run.current?.wordIDs[0])
        try answer(run, .wrong)
        let again = try XCTUnwrap(run.again())
        XCTAssertEqual(Set(again.wordIDs), Set(run.wordIDs))
        XCTAssertEqual(again.queue.questions.map(\.mode), Array(repeating: .quiz, count: 6) + Array(repeating: .typing, count: 6))
        XCTAssertEqual(run.onlyMistakes()?.wordIDs, [missed])
        XCTAssertNil(service.start(wordIDs: [], modes: [.quiz], count: 10))
        XCTAssertNil(service.start(wordIDs: cards.map(\.id), modes: [.sentence], count: 10))
    }

    func testChoicesHoldOneRightAnswerAndFollowChanges() throws {
        let run = try start([.quiz], 3)
        for _ in 0..<3 {
            let question = try XCTUnwrap(run.current)
            XCTAssertEqual(run.choices.count, 4)
            XCTAssertEqual(run.choices.filter(\.isRight).map(\.id), question.wordIDs)
            XCTAssertEqual(run.choices, run.choices)
            // Another window deletes a word that is not asked any more: it cannot be offered next.
            if let gone = cards.first(where: { !run.wordIDs.contains($0.id) && $0.modelContext != nil }), cards.count == 6 {
                cards.removeAll { $0 === gone }
                harness.library.deleteCards([gone])
                try harness.save()
                try answer(run, .right)
                XCTAssertFalse(run.choices.contains { $0.id == gone.id })
            } else {
                try answer(run, .right)
            }
        }
        XCTAssertTrue(run.isFinished)
    }

    func testLettersAreThoseOfTheWordAndAFewOthers() throws {
        let run = try start([.letters], 6)
        while let question = run.current {
            let word = try XCTUnwrap(run.pool.word(question.wordIDs[0]))
            let letters = try XCTUnwrap(run.letters)
            XCTAssertEqual(String(letters.answer), word.word)
            XCTAssertEqual(letters.tiles.count, 7)
            var rest = letters.tiles
            for letter in letters.answer { rest.remove(at: try XCTUnwrap(rest.firstIndex(of: letter))) }
            XCTAssertEqual(rest.count, 2)
            try answer(run, .right)
        }
    }

    func testARoundOfPairsAfterChangesInAnotherWindow() throws {
        let run = try start([.pairs], 6)
        XCTAssertEqual(run.queue.questions.count, 2)
        let second = run.queue.questions[1].wordIDs
        try XCTUnwrap(try service.card(second[0])).translation = "то же"
        try XCTUnwrap(try service.card(second[1])).translation = "то же"
        try harness.save()
        try answer(run, .right)
        XCTAssertEqual(run.current?.mode, .pairs)
        XCTAssertEqual(run.current?.wordIDs, second, "equal translations stay: either of them is right")
        try answer(run, .right)
        XCTAssertTrue(run.isFinished)
        XCTAssertEqual(run.summary.words, 6)
    }

    /// One word makes no pair, and it is asked in the other modes anyway.
    func testARoundOfPairsEndsWhenOnlyOneWordIsLeft() throws {
        let run = try start([.pairs, .typing], 3)
        let question = try XCTUnwrap(run.current)
        harness.library.deleteCards(try question.wordIDs.prefix(2).map { try XCTUnwrap(try service.card($0)) })
        try harness.save()
        for id in question.wordIDs.prefix(2) { XCTAssertEqual(run.record(.right, for: id, in: question.id), .ignored) }
        XCTAssertEqual(run.current?.wordIDs, [question.wordIDs[2]])
        XCTAssertEqual(run.current?.mode, .typing)
        XCTAssertEqual([run.position, run.total], [1, 1])
        try answer(run, .right)
        XCTAssertTrue(run.isFinished)
    }

    func testOneMistakeInPairsCanBePractisedAlone() throws {
        let run = try start([.pairs], 3)
        let question = try XCTUnwrap(run.current)
        for (index, id) in question.wordIDs.enumerated() {
            XCTAssertEqual(run.record(index == 0 ? .wrong : .right, for: id, in: question.id), .saved)
        }
        XCTAssertEqual(run.onlyMistakes()?.wordIDs, [question.wordIDs[0]])
    }

    func testTheTimeAfterAFailedSaveDoesNotCount() throws {
        let run = try start([.quiz], 2)
        let question = try XCTUnwrap(run.current)
        harness.clock.advance(by: 2)
        service.saveOverride = { throw SaveError() }
        _ = run.record(.right, for: question.wordIDs[0], in: question.id)
        harness.clock.advance(by: 30)
        service.saveOverride = nil
        XCTAssertEqual(run.record(.right, for: question.wordIDs[0], in: question.id), .saved)
        run.next()
        try answer(run, .right, after: 3)
        XCTAssertEqual(try answers().map(\.seconds), [2, 3])
    }

    func testRecentMistakesFollowTheLatestAnswer() throws {
        let run = try start([.typing], 2)
        let first = try XCTUnwrap(run.current?.wordIDs.first)
        try answer(run, .wrong)
        let second = try XCTUnwrap(run.current?.wordIDs.first)
        try answer(run, .wrong)
        XCTAssertEqual(service.recentMistakes(), [first, second])

        // Right when it comes back.
        XCTAssertEqual(run.current?.wordIDs, [first])
        try answer(run, .right)
        XCTAssertEqual(service.recentMistakes(), [second])

        // A later review counts as well, in both directions.
        let card = try XCTUnwrap(cards.first { $0.id == first })
        harness.clock.advance(by: 60)
        let event = ReviewEvent(
            presentationID: UUID(), sessionID: UUID(), cardID: first, grade: .again, timestamp: harness.clock.now,
            beforeRepeatCount: 0, afterRepeatCount: 0, beforeLifecycle: .new, afterLifecycle: .learning, rulesVersion: 1, card: card
        )
        harness.context.insert(event)
        try harness.save()
        XCTAssertEqual(service.recentMistakes(), [first, second])

        harness.clock.advance(by: 15 * 86_400)
        XCTAssertEqual(service.recentMistakes(), [])
    }

    /// The answers are given, but no pair is found: the round goes on.
    func testAnOpenRoundOfPairsStaysWhenItsLastWordIsDeleted() throws {
        let run = try start([.pairs], 3)
        let question = try XCTUnwrap(run.current)
        for id in question.wordIDs.prefix(2) { XCTAssertEqual(run.record(.wrong, for: id, in: question.id), .saved) }
        harness.library.deleteCards([try XCTUnwrap(try service.card(question.wordIDs[2]))])
        try harness.save()
        XCTAssertEqual(run.record(.right, for: question.wordIDs[2], in: question.id), .ignored)
        XCTAssertFalse(run.isFinished)
        XCTAssertEqual(run.current?.wordIDs, Array(question.wordIDs.prefix(2)))
        run.next()
        XCTAssertTrue(run.isFinished)
    }

    /// Two words with one translation: each can take the cell of the other, and a deleted word gives back what it took.
    func testEqualTranslationsInARoundOfPairs() {
        let stack = UUID()
        func word(_ word: String, _ translation: String) -> PracticeWord { PracticeWord(id: UUID(), stackID: stack, word: word, translation: translation) }
        let big = word("big", "large one"), huge = word("huge", "large one"), cat = word("cat", "pet")
        let pool = PracticePool(words: [big, huge, cat]), round = [big.id, huge.id, cat.id]
        var pairs = PracticePairs()
        XCTAssertTrue(pairs.matches(big.id, huge.id, of: round, in: pool))
        XCTAssertFalse(pairs.matches(cat.id, huge.id, of: round, in: pool))
        pairs.take(huge.id, for: big.id, of: round)
        XCTAssertTrue(pairs.isFound(translation: huge.id))
        XCTAssertEqual(pairs.owned(by: huge.id), big.id)
        pairs.remove(big.id, from: [huge.id, cat.id])
        XCTAssertEqual(pairs.owned(by: huge.id), huge.id)
        XCTAssertFalse(pairs.isFound(translation: huge.id))
        XCTAssertTrue(pairs.matches(huge.id, huge.id, of: [huge.id, cat.id], in: pool))
    }
}

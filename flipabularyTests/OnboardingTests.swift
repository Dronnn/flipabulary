import XCTest
@testable import flipabulary

@MainActor
final class OnboardingTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        suiteName = "onboarding.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
    }

    private func makeStore() -> OnboardingStore {
        OnboardingStore(defaults: defaults)
    }

    func testFirstLaunchStartsPresentedAtWelcome() {
        let store = makeStore()
        XCTAssertTrue(store.isPresented)
        XCTAssertFalse(store.hasCompleted)
        XCTAssertEqual(store.step, .welcome)
        XCTAssertEqual(store.stepNumber, 1)
        XCTAssertEqual(store.stepCount, 9)
    }

    func testStepsForwardAndBack() {
        let store = makeStore()
        let steps: [OnboardingStep] = [.welcome, .words, .importing, .cards, .widgets, .lockScreen, .practice, .progress, .ready]
        for step in steps {
            XCTAssertEqual(store.step, step)
            XCTAssertEqual(store.isLastStep, step == .ready)
            if step != .ready { store.advance() }
        }
        for step in steps.reversed() {
            XCTAssertEqual(store.step, step)
            store.goBack()
        }
        XCTAssertEqual(store.step, .welcome)

        store.select(.ready)
        store.advance()
        XCTAssertTrue(store.hasCompleted)
        XCTAssertFalse(store.isPresented)
    }

    func testTheQuestionWhereToStartIsOnlyWhereSetsAreOffered() {
        let store = makeStore()
        store.offer(sets: true, ownAI: true)
        XCTAssertEqual(store.stepCount, 11)
        store.advance()
        XCTAssertEqual(store.step, .start)
        XCTAssertEqual(store.stepNumber, 2)
        store.offer(sets: false, ownAI: false)
        XCTAssertEqual(store.step, .words, "not allowed here after all: nothing about an AI stays on the screen")
        XCTAssertEqual(store.stepCount, 9)
        store.offer(sets: true, ownAI: true)
        XCTAssertEqual(store.stepCount, 10, "the step about the AI lies ahead, the start is behind")
        store.goBack()
        XCTAssertEqual(store.step, .welcome)
        store.complete(.topicSet)
        XCTAssertEqual(store.exit, .topicSet)
        XCTAssertFalse(store.isPresented)
    }

    func testTheStepAboutTheAIIsThereForTheOwnOneToo() {
        let store = makeStore()
        store.offer(sets: false, ownAI: true)
        XCTAssertEqual(store.stepCount, 10)
        store.select(.importing)
        store.advance()
        XCTAssertEqual(store.step, .ai)
        store.offer(sets: false, ownAI: false)
        XCTAssertEqual(store.step, .cards)
        XCTAssertEqual(store.stepCount, 9)
    }

    /// Typed, not added, gone back, and another way taken.
    func testATypedWordIsKeptOnTheOtherWaysToo() {
        let store = makeStore()
        store.offer(sets: true, ownAI: true)
        store.advance()
        store.startOwnWords()
        XCTAssertEqual(store.entry.word, "")
        store.advance()
        type("sunrise", "dawn", into: store)
        store.goBack()
        store.startOwnWords()
        XCTAssertEqual(store.entry.word, "sunrise")
        store.keepTyped()
        XCTAssertEqual(store.ownWords.map(\.word), ["sunrise"])
    }

    private func type(_ word: String, _ translation: String, example: String = "", into store: OnboardingStore) {
        store.entry = OnboardingWord(word: word, translation: translation, example: example)
    }

    func testTypedWordsAreKeptUntilTheEnd() {
        let store = makeStore()
        store.advance()
        XCTAssertEqual(store.entry, .sample)
        XCTAssertNotNil(store.addEntry())
        XCTAssertEqual(store.ownWords, [], "the sample is not kept")
        type(" " + OnboardingWord.sample.word.uppercased() + " ", "other", into: store)
        XCTAssertNil(store.addEntry(), "it is there already")
        type("sunrise", " ", into: store)
        XCTAssertNil(store.addEntry())
        type("sunrise", "dawn", example: OnboardingWord.sample.example, into: store)
        XCTAssertNotNil(store.addEntry())
        XCTAssertEqual(store.ownWords.map(\.example), [""], "the sentence belongs to the sample")

        // The app was closed in between.
        store.keepsWords = false
        let reloaded = makeStore()
        XCTAssertEqual(reloaded.step, .words)
        XCTAssertEqual(reloaded.ownWords.map(\.word), ["sunrise"])
        XCTAssertFalse(reloaded.keepsWords)

        // Skipping leads to the offer to keep it, the second time out.
        reloaded.skip()
        XCTAssertEqual(reloaded.step, .ready)
        XCTAssertTrue(reloaded.isPresented)
        reloaded.complete(.importList)
        XCTAssertEqual(reloaded.exit, .importList)
        XCTAssertEqual(reloaded.words, [])
        XCTAssertEqual(makeStore().words, [])
        XCTAssertTrue(makeStore().keepsWords)
    }

    func testGoingOnTakesTheTypedWordAlong() {
        let store = makeStore()
        store.advance()
        store.advance()
        XCTAssertEqual(store.words, [], "the untouched sample is not a word of the learner")

        store.goBack()
        type("sunrise", "dawn", into: store)
        store.skip()
        XCTAssertEqual(store.step, .ready)
        XCTAssertEqual(store.ownWords.map(\.word), ["sunrise"])
    }

    func testSkippingAfterGoingBackKeepsTheTypedWord() {
        let store = makeStore()
        store.advance()
        type("sunrise", "dawn", into: store)
        store.goBack()
        store.skip()
        XCTAssertEqual(store.step, .ready)
        XCTAssertEqual(store.ownWords.map(\.word), ["sunrise"])
    }

    func testAChangedSampleIsAnOwnWord() {
        let store = makeStore()
        store.advance()
        type(OnboardingWord.sample.word, "my own translation", into: store)
        XCTAssertNotNil(store.addEntry())
        XCTAssertEqual(store.ownWords.count, 1)
    }

    func testTheSampleFollowsTheLanguage() {
        defer { L10n.language = nil }
        L10n.language = .english
        let store = makeStore()
        let english = store.entry
        L10n.language = .russian
        XCTAssertNotEqual(store.entry, english)
        XCTAssertEqual(store.entry, .sample)
    }

    func testAnExerciseEndedByLeavingComesBack() {
        let practice = OnboardingPractice()
        practice.select(.letters)
        practice.run?.finish()
        practice.select(practice.mode)
        XCTAssertEqual(practice.mode, .letters)
        XCTAssertNotNil(practice.run?.current)
    }

    func testTwoWindowsMergeTheirChangesOfASet() {
        let (a, b, c, d) = (UUID(), UUID(), UUID(), UUID())
        XCTAssertEqual(WidgetWordSet.merge(edited: [b, a], base: [a, b], latest: [a, b]), [b, a])
        XCTAssertEqual(WidgetWordSet.merge(edited: [b, a], base: [a, b], latest: [a, b, c]), [b, a, c])
        XCTAssertEqual(WidgetWordSet.merge(edited: [b, a, d], base: [a, b], latest: [b]), [b, d])
    }

    func testEveryExerciseCanBePlayedToTheEnd() throws {
        for language in [AppLanguage.english, .russian] {
            L10n.language = language
            defer { L10n.language = nil }
            let practice = OnboardingPractice()
            for mode in PracticeMode.available {
                practice.select(mode)
                let run = try XCTUnwrap(practice.run, "\(mode) in \(language)")
                let question = try XCTUnwrap(run.current)
                XCTAssertEqual(question.mode, mode)
                for id in question.wordIDs { XCTAssertEqual(run.record(.right, for: id, in: question.id), .saved) }
                run.next()
                XCTAssertTrue(run.isFinished)
                practice.finished()
                XCTAssertTrue(practice.tried.contains(mode))
            }
            XCTAssertEqual(practice.tried.count, PracticeMode.available.count)
            XCTAssertNotNil(practice.run, "goes on after all of them")
        }
    }

    func testAnExerciseLeftWithoutAnAnswerIsNotTried() {
        let practice = OnboardingPractice()
        practice.run?.finish()
        practice.finished()
        XCTAssertEqual(practice.tried, [])
        XCTAssertEqual(practice.mode, .quiz)
    }

    func testSamplesFitTheirExamples() {
        for sample in OnboardingSample.cards + OnboardingSample.practice {
            XCTAssertTrue(sample.englishExample.localizedCaseInsensitiveContains(sample.english), sample.english)
            XCTAssertTrue(sample.spanishExample.localizedCaseInsensitiveContains(sample.spanish), sample.spanish)
        }
    }

    func testSkipCompletesAndPersists() {
        let store = makeStore()
        store.advance()
        store.skip()

        XCTAssertTrue(store.hasCompleted)
        XCTAssertFalse(store.isPresented)

        let reloaded = makeStore()
        XCTAssertTrue(reloaded.hasCompleted)
        XCTAssertFalse(reloaded.isPresented)
        XCTAssertEqual(reloaded.step, .welcome)
    }

    func testCompletionPersistsAndDoesNotPresentOnNextLaunch() {
        let store = makeStore()
        store.complete()

        let reloaded = makeStore()
        XCTAssertTrue(reloaded.hasCompleted)
        XCTAssertFalse(reloaded.isPresented)
    }

    func testProgressResumesFromTheSavedStep() {
        let store = makeStore()
        store.select(.cards)

        let reloaded = makeStore()
        XCTAssertTrue(reloaded.isPresented)
        XCTAssertFalse(reloaded.hasCompleted)
        XCTAssertEqual(reloaded.step, .cards)
    }

    func testReplayStartsAtWelcomeAndDoesNotComeBackAtTheNextStart() {
        let store = makeStore()
        store.complete()
        XCTAssertTrue(store.hasCompleted)

        store.presentAgain()
        XCTAssertTrue(store.isPresented)
        XCTAssertTrue(store.hasCompleted)
        XCTAssertEqual(store.step, .welcome)

        store.advance()
        XCTAssertFalse(makeStore().isPresented)
    }

    func testSetOrderDemoMovesRowsLikeTheEditorList() {
        var demo = OnboardingSetOrderDemo(words: ["one", "two", "three", "four"])
        XCTAssertTrue(demo.move(fromOffsets: IndexSet(integer: 0), toOffset: 3))
        XCTAssertEqual(demo.words, ["two", "three", "one", "four"])
        XCTAssertTrue(demo.move(fromOffsets: IndexSet(integer: 3), toOffset: 0))
        XCTAssertEqual(demo.words, ["four", "two", "three", "one"])
        XCTAssertFalse(demo.move(fromOffsets: IndexSet(integer: 1), toOffset: 1))
        XCTAssertEqual(demo.words, ["four", "two", "three", "one"])
    }

    func testTheCardStartsInTheMiddleOfLearning() {
        var demo = OnboardingLearningDemo()
        XCTAssertFalse(demo.isRevealed)
        XCTAssertNil(demo.lastGrade)
        XCTAssertEqual(demo.ladder.reached, 3)
        demo.reveal()
        demo.rate(.good)
        XCTAssertEqual(demo.ladder.reached, 4)
    }

    func testTheRecordingGoesWithTheWord() throws {
        let store = makeStore()
        store.entry.recording = Data([1])
        XCTAssertEqual(store.recordingOfSample, Data([1]))
        XCTAssertNotNil(store.addEntry())
        XCTAssertEqual(store.recordingOfSample, Data([1]))
        XCTAssertEqual(store.ownWords, [], "a recorded sample is still a sample")

        store.entry = OnboardingWord(word: "sunrise", translation: "dawn", recording: Data([2]))
        XCTAssertNotNil(store.addEntry())
        XCTAssertEqual(store.recordingOfSample, Data([1]))
        XCTAssertEqual(makeStore().ownWords.first?.draft.recording, Data([2]))

        let language = L10n.language
        defer { L10n.language = language }
        L10n.language = OnboardingSample.learnsSpanish ? .german : .english
        XCTAssertNil(store.recordingOfSample, "the card shows another word now")
    }

    func testDefaultLearningDemoRequiresRevealBeforeRating() {
        var demo = OnboardingLearningDemo(repeats: 0)
        XCTAssertFalse(demo.isRevealed)
        XCTAssertFalse(demo.canRate)
        XCTAssertEqual(demo.ladder.reached, 0)

        demo.rate(.good)
        XCTAssertEqual(demo.ladder.reached, 0)
    }

    func testLearningDemoSimulatesAllIntervalsUsingTheRealEngine() throws {
        var demo = OnboardingLearningDemo(repeats: 0)
        demo.reveal()
        for answer in 1...14 {
            demo.rate(.good)
            XCTAssertEqual(demo.lastGrade, .good)
            XCTAssertEqual(demo.isLearned, answer == 14)
            if answer < 14 { XCTAssertNotNil(demo.snapshot.nextDueAt) }
        }
        XCTAssertEqual(demo.phase, .learned)
        XCTAssertNil(demo.snapshot.nextDueAt)
        let final = demo
        demo.rate(.good)
        XCTAssertEqual(demo, final)
    }

    func testLearningDemoAgainResetsTheStreak() {
        var demo = OnboardingLearningDemo(repeats: 0)
        demo.reveal()
        demo.rate(.good)
        demo.rate(.good)
        XCTAssertEqual(demo.ladder.reached, 2)

        demo.rate(.again)
        XCTAssertEqual(demo.ladder.reached, 1, "back at the first bar of the ladder")
        XCTAssertEqual(demo.lastGrade, .again)
        XCTAssertFalse(demo.isLearned)
        XCTAssertTrue(demo.canRate)
    }

    func testLearningDemoTryAgainReturnsToPrompt() {
        var demo = OnboardingLearningDemo(repeats: 0)
        demo.reveal()
        for _ in 0..<14 { demo.rate(.good) }
        XCTAssertTrue(demo.isLearned)

        demo.tryAgain()
        XCTAssertEqual(demo, OnboardingLearningDemo())
        XCTAssertNil(demo.lastGrade)
        XCTAssertFalse(demo.isRevealed)
    }
}

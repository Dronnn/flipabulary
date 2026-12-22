import Foundation
import Observation
import SwiftData

enum PracticeRecordResult: Equatable {
    case saved
    /// The question was already answered, or is not the one on the screen.
    case ignored
    /// Nothing was saved; the question stays and can be answered again.
    case failure(String)
}

/// One running practice, shown in one window. It lives as long as its screen.
@MainActor
@Observable
final class PracticeRun: Identifiable {
    struct Summary: Equatable {
        /// Words answered at least once.
        var words = 0
        /// Right at the first try, including typos and "Count as right".
        var right = 0
        /// Wrong at the first try, in the order they were asked.
        var mistakes: [UUID] = []
        /// All answers, repeats included.
        var seconds: Double = 0
    }

    let id = UUID()
    let modes: Set<PracticeMode>
    /// The words of the practice, for "Once more".
    let wordIDs: [UUID]
    private(set) var pool: PracticePool
    private(set) var queue: PracticeQueue
    private(set) var summary = Summary()
    private(set) var isFinished = false

    private let service: PracticeService
    @ObservationIgnored private var generator: SeededGenerator
    @ObservationIgnored private var session: PracticeSession?
    /// Results of the question on the screen, by word. Plain values: a saved answer disappears with its word,
    /// and reading it then would crash.
    private var results: [UUID: PracticeResult] = [:]
    @ObservationIgnored private var answers: [UUID: PracticeAnswer] = [:]
    /// The options of a quiz question.
    private(set) var choices: [PracticeChoice] = []
    private(set) var letters: PracticeLetters?
    private(set) var missingLetters: MissingLetters?
    private(set) var sentence: PracticeSentence?
    private let startedAt: Date
    @ObservationIgnored private var modeOfWord: [UUID: PracticeMode] = [:]
    @ObservationIgnored private var runningSince: Date?
    @ObservationIgnored private var elapsed: Double = 0

    fileprivate static let fallbacks: [PracticeMode] = [.quiz, .typing]

    init(
        service: PracticeService,
        pool: PracticePool,
        modes: Set<PracticeMode>,
        questions: [PracticeQuestion],
        generator: SeededGenerator
    ) {
        self.service = service
        self.pool = pool
        self.modes = modes
        self.generator = generator
        wordIDs = questions.flatMap(\.wordIDs)
        for question in questions {
            for id in question.wordIDs { modeOfWord[id] = question.mode }
        }
        queue = PracticeQueue(questions)
        startedAt = service.clock.now
        runningSince = startedAt
        prepareQuestion()
    }

    var current: PracticeQuestion? { isFinished ? nil : queue.current }

    /// Number of the first word of this question, 1 for the first.
    var position: Int {
        min(summary.words - (current?.repeatNumber == 0 ? results.count : 0) + 1, wordIDs.count)
    }

    func result(of wordID: UUID) -> PracticeResult? { results[wordID] }

    /// Every word of the question has its answer.
    var isAnswered: Bool { current?.wordIDs.allSatisfy { results[$0] != nil } ?? false }

    func mode(of wordID: UUID) -> PracticeMode? { modeOfWord[wordID] }

    // MARK: Answers

    /// Saves the first answer to a question, at once. In Pairs every word of the round has its own first answer.
    func record(_ result: PracticeResult, for wordID: UUID, in questionID: UUID) -> PracticeRecordResult {
        guard let question = current, question.id == questionID, question.wordIDs.contains(wordID), results[wordID] == nil else {
            return .ignored
        }
        let card: VocabularyCard
        do {
            guard let found = try service.card(wordID) else {
                // Deleted in another window: skipped without counting.
                forget(wordID)
                return .ignored
            }
            card = found
        } catch {
            return .failure(error.localizedDescription)
        }
        let now = service.clock.now
        let seconds = measured(until: now)
        let isNewSession = session == nil
        let session = self.session ?? PracticeSession(
            startedAt: startedAt,
            modes: PracticeMode.allCases.filter(modes.contains),
            plannedWords: wordIDs.count
        )
        let answer = PracticeAnswer(
            id: question.wordIDs.count == 1 ? question.id : UUID(),
            sessionID: session.id,
            mode: question.mode,
            result: result,
            isRepeat: question.repeatNumber > 0,
            seconds: seconds,
            timestamp: now,
            card: card
        )
        if isNewSession { service.modelContext.insert(session) }
        service.modelContext.insert(answer)
        do {
            try service.save()
        } catch {
            // The learner has answered: the time until the next try does not count.
            stopClock(at: now)
            return .failure(error.localizedDescription)
        }
        self.session = session
        if isNewSession { service.onBegin?() }
        answers[wordID] = answer
        results[wordID] = result
        elapsed = 0
        runningSince = now
        summary.seconds += seconds
        if !answer.isRepeat {
            summary.words += 1
            if result.countsAsRight { summary.right += 1 } else { summary.mistakes.append(wordID) }
        }
        return .saved
    }

    /// "Count as right" after a wrong typed answer: changes the saved answer, and the word does not come back.
    func countAsRight(_ wordID: UUID) -> PracticeRecordResult {
        guard !isFinished, results[wordID] == .wrong, (try? service.card(wordID)) != nil, let answer = answers[wordID] else {
            return .ignored
        }
        answer.result = .helped
        do {
            try service.save()
        } catch {
            return .failure(error.localizedDescription)
        }
        results[wordID] = .helped
        if !answer.isRepeat {
            summary.right += 1
            summary.mistakes.removeAll { $0 == wordID }
        }
        return .saved
    }

    /// Goes on after an answered question. Words changed or deleted meanwhile are taken as they are now.
    func next() {
        guard !isFinished, isAnswered else { return }
        let wrong = Set(results.filter { $0.value == .wrong }.keys)
        queue.advance(wrong: wrong, pool: pool, using: &generator)
        prepareQuestion()
    }

    /// Closing early keeps the answers; the time of the question on the screen is not counted.
    func finish() {
        guard !isFinished else { return }
        isFinished = true
        runningSince = nil
        guard let session else { return }
        session.endedAt = service.clock.now
        // If this fails, the session is closed at the next start of the app.
        try? service.save()
    }

    // MARK: Time

    /// The app went to the background: time stops, as in a review.
    func pause() {
        stopClock(at: service.clock.now)
    }

    private func stopClock(at now: Date) {
        elapsed = measured(until: now)
        runningSince = nil
    }

    func resume() {
        guard !isFinished, runningSince == nil else { return }
        runningSince = service.clock.now
    }

    private func measured(until now: Date) -> Double {
        elapsed + (runningSince.map { max(0, now.timeIntervalSince($0)) } ?? 0)
    }

    // MARK: Once more

    /// The same words in a new order, each with another mode than this time where possible.
    func again() -> PracticeRun? {
        service.start(wordIDs: wordIDs, modes: modes, count: wordIDs.count, lastModes: modeOfWord)
    }

    /// One or two words make no round of Pairs, so the easy modes help out where the chosen ones cannot ask.
    func onlyMistakes() -> PracticeRun? {
        let words = summary.mistakes
        let run = service.start(wordIDs: words, modes: modes, count: words.count, lastModes: modeOfWord)
        if let run, run.wordIDs.count == words.count { return run }
        return service.start(
            wordIDs: words, modes: modes.union(Self.fallbacks), count: words.count, lastModes: modeOfWord
        ) ?? run
    }

    // MARK: The question on the screen

    private func prepareQuestion() {
        answers = [:]
        results = [:]
        clearQuestion()
        elapsed = 0
        runningSince = runningSince == nil ? nil : service.clock.now
        while let question = queue.current {
            do {
                if try isUpToDate(question), try prepare(question) { return }
            } catch {
                // The library cannot be read right now. The known text is good enough; saving will tell.
                if prepareFromMemory(question) { return }
                queue.replaceMode(with: nil)
            }
        }
        finish()
    }

    /// False after a change in another window was taken over: the question has to be looked at again.
    private func isUpToDate(_ question: PracticeQuestion) throws -> Bool {
        var isCurrent = true
        for id in question.wordIDs {
            guard let word = try service.card(id).flatMap(PracticeWord.init) else {
                queue.remove(id)
                isCurrent = false
                continue
            }
            if !isKnown(word) { isCurrent = false }
        }
        if !isCurrent { pool = try service.pool(wordIDs: wordIDs) }
        return isCurrent
    }

    private func isKnown(_ word: PracticeWord) -> Bool {
        guard var known = pool.word(word.id) else { return false }
        // The stage of a word does not matter any more.
        known.lifecycle = word.lifecycle
        return known == word
    }

    /// False when the question was replaced: it has to be looked at again.
    private func prepare(_ question: PracticeQuestion) throws -> Bool {
        if question.wordIDs.count > 1 {
            // Words that have become alike cannot stay in one round.
            var kept: [PracticeWord] = [], others: [PracticeWord] = []
            for word in question.wordIDs.compactMap(pool.word) {
                if kept.contains(where: { pool.collide($0, word) }) { others.append(word) } else { kept.append(word) }
            }
            if !others.isEmpty {
                queue.splitRound(
                    keeping: kept.map(\.id),
                    others: others.compactMap { word in fallback(for: word).map { (word.id, $0) } },
                    using: &generator
                )
                return false
            }
            return true
        }
        guard let word = question.wordIDs.first.flatMap(pool.word) else {
            queue.replaceMode(with: nil)
            return false
        }
        // The changed word cannot be asked this way any more, or only one word of a round is left.
        guard question.mode != .pairs, pool.fits(word, question.mode), prepareFromMemory(question) else {
            queue.replaceMode(with: fallback(for: word))
            return false
        }
        for choice in choices where !choice.isRight {
            // A wrong option can be changed or deleted as well.
            guard let option = try service.card(choice.id).flatMap(PracticeWord.init), isKnown(option) else {
                pool = try service.pool(wordIDs: wordIDs)
                return false
            }
        }
        return true
    }

    private func prepareFromMemory(_ question: PracticeQuestion) -> Bool {
        guard let word = question.wordIDs.first.flatMap(pool.word) else { return false }
        clearQuestion()
        switch question.mode {
        case .quiz: return prepareChoices(for: word, side: .translation)
        case .reverseQuiz: return prepareChoices(for: word, side: .word)
        case .letters:
            letters = pool.letterTiles(for: word, using: &generator).map { PracticeLetters(answer: $0.answer, tiles: $0.tiles) }
            return letters != nil
        case .mixedLetters:
            letters = pool.mixedLetters(for: word, using: &generator).map { PracticeLetters(answer: $0.answer, tiles: $0.tiles) }
            return letters != nil
        case .missingLetters:
            missingLetters = PracticePool.missingLetters(of: word, using: &generator)
            return missingLetters != nil
        case .sentence:
            sentence = PracticePool.sentenceTiles(of: word, using: &generator)
            return sentence != nil
        case .gap: return PracticePool.gap(in: word) != nil && prepareChoices(for: word, side: .word)
        case .trueFalse:
            // One statement: the right translation or the one of another word.
            guard let other = pool.wrongOptions(for: word, side: .translation, count: 1, using: &generator).first else { return false }
            choices = [
                Bool.random(using: &generator)
                    ? PracticeChoice(id: word.id, text: word.translation, isRight: true)
                    : PracticeChoice(id: other.id, text: other.translation, isRight: false)
            ]
            return true
        default: return true
        }
    }

    private func clearQuestion() {
        choices = []
        letters = nil
        missingLetters = nil
        sentence = nil
    }

    private func prepareChoices(for word: PracticeWord, side: PracticeSide) -> Bool {
        let wrong = pool.wrongOptions(for: word, side: side, count: 3, using: &generator)
        guard wrong.count == 3 else { return false }
        choices = (wrong.map { PracticeChoice(id: $0.id, text: $0.text(side), isRight: false) }
            + [PracticeChoice(id: word.id, text: word.text(side), isRight: true)]).shuffled(using: &generator)
        return true
    }

    private func fallback(for word: PracticeWord) -> PracticeMode? {
        Self.fallbacks.first { pool.fits(word, $0) }
    }

    /// The word on the screen was deleted in another window.
    private func forget(_ wordID: UUID) {
        queue.remove(wordID)
        // The rest of a round goes on while there is still something to choose from.
        guard let question = queue.current, question.wordIDs.count > 1, question.mode == .pairs else {
            return prepareQuestion()
        }
    }
}

struct PracticeChoice: Identifiable, Equatable {
    /// The word this text belongs to.
    let id: UUID
    let text: String
    let isRight: Bool
}

struct PracticeLetters: Equatable {
    let answer: [Character]
    /// The letters of the answer and a few others, shuffled.
    let tiles: [Character]
}

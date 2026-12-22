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
        runningSince = service.clock.now
    }

    var current: PracticeQuestion? { isFinished ? nil : queue.current }

    func result(of wordID: UUID) -> PracticeResult? { results[wordID] }

    /// Every word of the question has its answer.
    var isAnswered: Bool { current?.wordIDs.allSatisfy { results[$0] != nil } ?? false }

    func wrongOptions(for word: PracticeWord, side: PracticeSide, count: Int) -> [PracticeWord] {
        pool.wrongOptions(for: word, side: side, count: count, using: &generator)
    }

    // MARK: Answers

    /// Saves the first answer to a question, at once. In Pairs every word of the round has its own first answer.
    func record(_ result: PracticeResult, for wordID: UUID, in questionID: UUID) -> PracticeRecordResult {
        guard let question = current, question.id == questionID, question.wordIDs.contains(wordID), results[wordID] == nil else {
            return .ignored
        }
        guard let card = service.card(wordID) else {
            // Deleted in another window: skipped without counting.
            forget(wordID)
            return .ignored
        }
        let now = service.clock.now
        let seconds = measured(until: now)
        let isNewSession = session == nil
        let session = self.session ?? PracticeSession(
            startedAt: now.addingTimeInterval(-seconds),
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
            return .failure(error.localizedDescription)
        }
        self.session = session
        answers[wordID] = answer
        results[wordID] = result
        elapsed = 0
        if runningSince != nil { runningSince = now }
        summary.seconds += seconds
        if !answer.isRepeat {
            summary.words += 1
            if result.countsAsRight { summary.right += 1 } else { summary.mistakes.append(wordID) }
        }
        return .saved
    }

    /// "Count as right" after a wrong typed answer: changes the saved answer, and the word does not come back.
    func countAsRight(_ wordID: UUID) -> PracticeRecordResult {
        guard !isFinished, results[wordID] == .wrong, service.card(wordID) != nil, let answer = answers[wordID] else {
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
        elapsed = measured(until: service.clock.now)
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

    func onlyMistakes() -> PracticeRun? {
        service.start(wordIDs: summary.mistakes, modes: modes, count: summary.mistakes.count, lastModes: modeOfWord)
    }

    // MARK: Changes in other windows

    private func prepareQuestion() {
        answers = [:]
        results = [:]
        elapsed = 0
        runningSince = runningSince == nil ? nil : service.clock.now
        while let question = queue.current {
            var isStale = false
            for id in question.wordIDs {
                guard let word = service.card(id).flatMap(PracticeWord.init) else {
                    queue.remove(id)
                    isStale = true
                    continue
                }
                if var known = pool.word(id) {
                    // The stage of a word does not matter any more.
                    known.lifecycle = word.lifecycle
                    if known != word { isStale = true }
                }
            }
            if isStale {
                pool = service.pool(wordIDs: wordIDs)
                continue
            }
            if question.wordIDs.count > 1 || (question.mode != .pairs && question.wordIDs.allSatisfy { fits($0, question.mode) }) { return }
            // The changed word cannot be asked this way any more, or only one word of a round is left.
            let mode = question.wordIDs.first.flatMap { id in Self.fallbacks.first { fits(id, $0) } }
            queue.replaceMode(with: mode)
            if mode != nil { return }
        }
        finish()
    }

    private func fits(_ id: UUID, _ mode: PracticeMode) -> Bool {
        pool.word(id).map { pool.fits($0, mode) } ?? false
    }

    private func forget(_ wordID: UUID) {
        let isLastWord = current?.wordIDs == [wordID]
        queue.remove(wordID)
        pool = service.pool(wordIDs: wordIDs)
        if isLastWord { prepareQuestion() }
    }
}

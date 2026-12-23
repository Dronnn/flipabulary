import Foundation
import SwiftData

/// Starts practices and closes interrupted ones. Practice never touches the schedule of a word:
/// neither `CardLearningState` nor `ReviewEvent` is written here.
@MainActor
final class PracticeService {
    let modelContext: ModelContext
    let clock: DateProviding
    private let seedProvider: () -> UInt64
    /// The first answer of a practice is saved.
    var onBegin: (() -> Void)?
    /// Test hook. When set, replaces the SwiftData save step.
    var saveOverride: (() throws -> Void)?

    init(
        modelContext: ModelContext,
        clock: DateProviding = SystemClock(),
        seedProvider: @escaping () -> UInt64 = { UInt64.random(in: 1...UInt64.max) }
    ) {
        self.modelContext = modelContext
        self.clock = clock
        self.seedProvider = seedProvider
    }

    /// The chosen words with the rest of their stacks, which lend wrong options. Deleted words are left out.
    func pool(wordIDs: [UUID]) throws -> PracticePool { try Self.pool(wordIDs: wordIDs, in: modelContext) }

    /// The same beside the main thread, for the choice of the words: it takes long in a big library.
    func loadPool(wordIDs: [UUID]) async -> PracticePool? {
        let container = modelContext.container
        return await Task.detached(priority: .userInitiated) {
            try? Self.pool(wordIDs: wordIDs, in: ModelContext(container))
        }.value
    }

    private nonisolated static func pool(wordIDs: [UUID], in context: ModelContext) throws -> PracticePool {
        let wanted = Set(wordIDs)
        let descriptor = FetchDescriptor<VocabularyCard>(predicate: #Predicate { wanted.contains($0.id) })
        let cards = Dictionary(try context.fetch(descriptor).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let words = wordIDs.compactMap { cards[$0] }
        var stacks: [UUID: VocabularyStack] = [:]
        for case let stack? in words.map(\.stack) { stacks[stack.id] = stack }
        let others = stacks.values.sorted { $0.id.uuidString < $1.id.uuidString }.flatMap(\.cards)
        return PracticePool(words: words.compactMap(PracticeWord.init), others: others.compactMap(PracticeWord.init))
    }

    /// Nil when none of the words fits any of the modes. Nothing is saved before the first answer.
    /// - Parameter known: the pool of these words when there is one already.
    func start(
        wordIDs: [UUID],
        modes: Set<PracticeMode>,
        count: Int,
        pool known: PracticePool? = nil
    ) -> PracticeRun? {
        guard let pool = try? known ?? pool(wordIDs: wordIDs) else { return nil }
        var generator = SeededGenerator(seed: seedProvider())
        let questions = PracticePlan.questions(pool: pool, modes: modes, count: count, using: &generator)
        guard !questions.isEmpty else { return nil }
        return PracticeRun(service: self, pool: pool, modes: modes, questions: questions, generator: generator)
    }

    /// An unfinished practice is not resumed; its answers stay. Runs once, when the app starts,
    /// so that a second window does not end the practice of the first.
    func endInterrupted() {
        let descriptor = FetchDescriptor<PracticeSession>(predicate: #Predicate { $0.endedAt == nil })
        guard let sessions = try? modelContext.fetch(descriptor), !sessions.isEmpty else { return }
        for session in sessions {
            let id = session.id
            var last = FetchDescriptor<PracticeAnswer>(
                predicate: #Predicate { $0.sessionID == id },
                sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
            )
            last.fetchLimit = 1
            session.endedAt = (try? modelContext.fetch(last))?.first?.timestamp ?? session.startedAt
        }
        try? save()
    }

    /// Nil only when the word is gone. A library that cannot be read is an error, not a missing word.
    func card(_ id: UUID) throws -> VocabularyCard? {
        try modelContext.fetch(FetchDescriptor<VocabularyCard>(predicate: #Predicate { $0.id == id })).first
    }

    /// Words whose latest answer, here or in a review, is wrong and not older than two weeks.
    func recentMistakes() -> Set<UUID> {
        let start = clock.now.addingTimeInterval(-14 * 86_400)
        let answers = (try? modelContext.fetch(FetchDescriptor<PracticeAnswer>(predicate: #Predicate { $0.timestamp >= start }))) ?? []
        let reviews = (try? modelContext.fetch(FetchDescriptor<ReviewEvent>(predicate: #Predicate { $0.timestamp >= start }))) ?? []
        var latest: [UUID: (date: Date, isWrong: Bool)] = [:]
        func add(_ id: UUID, _ date: Date, _ isWrong: Bool) {
            if let known = latest[id], known.date > date { return }
            latest[id] = (date, isWrong)
        }
        for answer in answers { add(answer.cardID, answer.timestamp, !answer.result.countsAsRight) }
        for review in reviews { add(review.cardID, review.timestamp, review.grade == .again) }
        return Set(latest.filter(\.value.isWrong).keys)
    }

    /// Everything or nothing: after a failure the library is as before.
    func save() throws {
        do {
            if let saveOverride { try saveOverride() } else { try modelContext.save() }
        } catch {
            modelContext.rollback()
            throw error
        }
    }
}

extension PracticeWord {
    /// Nil for a word that is just being moved or deleted.
    init?(_ card: VocabularyCard) {
        guard let stack = card.stack else { return nil }
        self.init(
            id: card.id,
            stackID: stack.id,
            word: card.word,
            translation: card.translation,
            sourceExample: card.sourceExample,
            translatedExample: card.translatedExample,
            partOfSpeech: card.partOfSpeech,
            phonetic: card.phonetic.nonBlank,
            wordLanguage: stack.wordLanguageCode,
            translationLanguage: stack.translationLanguageCode
        )
    }
}

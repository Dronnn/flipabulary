import Foundation

/// One question. A round of Pairs is one question about several words.
struct PracticeQuestion: Identifiable, Equatable, Sendable {
    let id: UUID
    let mode: PracticeMode
    let wordIDs: [UUID]
    /// What has to be typed. Only Typing changes sides; the other modes have a fixed one.
    var side: PracticeSide = .word
    /// 0 for the first time, then 1 and 2.
    var repeatNumber = 0
}

/// Chooses the words of a practice and gives every one of them a mode. Pure: the same seed gives the same plan.
enum PracticePlan {
    static let roundSizes = 3...5

    /// How many of the words can be asked in the chosen modes.
    static func fittingCount(in pool: PracticePool, modes: Set<PracticeMode>) -> Int {
        let split = split(pool.words, pool: pool, modes: modes)
        guard modes.contains(.pairs) else { return split.fitting.count }
        if modes.count == 1 { return rounds(split.onlyPairs, pool: pool).joined().count }
        // One round of Pairs. Words that fit nothing else have a place only there.
        guard let round = firstRound(split, among: nil, last: [], pool: pool, limit: roundSizes.upperBound) else { return split.fitting.count }
        let own = Set(split.fitting.map(\.id))
        return split.fitting.count + round.filter { !own.contains($0.id) }.count
    }

    /// - Parameters:
    ///   - count: how many words are wanted; fewer are asked when fewer fit.
    ///   - lastModes: how the words were asked last time. They get another mode where possible.
    static func questions(
        pool: PracticePool,
        modes: Set<PracticeMode>,
        count: Int,
        lastModes: [UUID: PracticeMode] = [:],
        using generator: inout some RandomNumberGenerator
    ) -> [PracticeQuestion] {
        guard count > 0 else { return [] }
        let words = pool.words.shuffled(using: &generator)

        if modes == [.pairs] {
            var result = rounds(words.filter { pool.fits($0, .pairs) }, pool: pool, limit: count)
            if result.joined().count < min(count, pool.words.count) {
                // An unlucky order. The one the words were counted in may place more.
                let counted = rounds(pool.words.filter { pool.fits($0, .pairs) }, pool: pool, limit: count)
                if counted.joined().count > result.joined().count { result = counted }
            }
            return result.map { question(.pairs, $0, using: &generator) }
        }

        let split = split(words, pool: pool, modes: modes)
        let others = PracticeMode.allCases.filter { $0 != .pairs && modes.contains($0) }
        // Taken at random, but every mode first gets a word it can ask.
        let needed = firstCircle(modes: Array(others.shuffled(using: &generator).prefix(count))) { mode in
            split.fitting.filter { pool.fits($0, mode) }
        }
        let neededIDs = Set(needed.values.map(\.id))

        var round: [PracticeWord] = []
        let available = min(count, split.fitting.count + split.onlyPairs.count)
        if modes.contains(.pairs), available >= roundSizes.lowerBound {
            let limit = min(roundSizes.upperBound, max(roundSizes.lowerBound, available - neededIDs.count))
            let onlyPairs = Set(distinct(split.onlyPairs, pool: pool, limit: limit).map(\.id))
            let unpairable = Set(split.onlyPairs.map(\.id)).subtracting(onlyPairs)
            let rest = words.filter { !neededIDs.contains($0.id) && !unpairable.contains($0.id) && pool.fits($0, .pairs) }
            let chosen = Set(rest.prefix(count - neededIDs.count).map(\.id)).union(neededIDs)
            round = firstRound(split, among: chosen, last: neededIDs, pool: pool, limit: limit, lastModes: lastModes)
                // The chosen words collide: any others will do.
                ?? firstRound(split, among: nil, last: neededIDs, pool: pool, limit: limit, lastModes: lastModes)
                ?? []
        }

        let paired = Set(round.map(\.id))
        let left = split.fitting.filter { !paired.contains($0.id) }
        let first = left.filter { neededIDs.contains($0.id) }
        let more = left.filter { !neededIDs.contains($0.id) }
        let asked = Array((first + more).prefix(count - round.count))
        return (round.isEmpty ? [] : [question(.pairs, round, using: &generator)])
            + turns(words: asked.shuffled(using: &generator), modes: others, pool: pool, lastModes: lastModes, using: &generator)
    }

    // MARK: Pairs

    private struct Split {
        /// Fit at least one chosen mode other than Pairs.
        var fitting: [PracticeWord] = []
        var onlyPairs: [PracticeWord] = []
    }

    private static func split(_ words: [PracticeWord], pool: PracticePool, modes: Set<PracticeMode>) -> Split {
        words.reduce(into: Split()) { split, word in
            if modes.contains(where: { $0 != .pairs && pool.fits(word, $0) }) {
                split.fitting.append(word)
            } else if modes.contains(.pairs), pool.fits(word, .pairs) {
                split.onlyPairs.append(word)
            }
        }
    }

    /// Words that fit nothing else, then new words: recognising comes before recalling.
    /// - Parameter last: words other modes depend on; taken only when there are no others.
    private static func firstRound(
        _ split: Split,
        among chosen: Set<UUID>?,
        last: Set<UUID>,
        pool: PracticePool,
        limit: Int,
        lastModes: [UUID: PracticeMode] = [:]
    ) -> [PracticeWord]? {
        let words = (split.onlyPairs + split.fitting).filter { chosen?.contains($0.id) ?? true }
        let onlyPairs = Set(split.onlyPairs.map(\.id))
        func rank(_ word: PracticeWord) -> Int {
            if onlyPairs.contains(word.id) { return 0 }
            return (word.lifecycle == .new ? 1 : 2) + (lastModes[word.id] == .pairs ? 2 : 0)
        }
        let order = (0...4).flatMap { value in words.filter { rank($0) == value } }
        // A smaller round is better than one that takes the only word of another mode.
        for candidates in [order.filter { !last.contains($0.id) }, order.filter { !last.contains($0.id) } + order.filter { last.contains($0.id) }] {
            let round = distinct(candidates, pool: pool, limit: limit)
            if round.count >= roundSizes.lowerBound { return round }
        }
        return nil
    }

    /// Words that do not collide, in this order. If that gives too few, the words with the fewest relatives first.
    private static func distinct(_ words: [PracticeWord], pool: PracticePool, limit: Int) -> [PracticeWord] {
        func pick(_ words: [PracticeWord]) -> [PracticeWord] {
            var result: [PracticeWord] = []
            for word in words {
                if result.count == limit { break }
                if !result.contains(where: { pool.collide($0, word) }) { result.append(word) }
            }
            return result
        }
        let first = pick(words)
        if first.count == min(limit, words.count) { return first }
        let second = pick(byRelatives(words, pool: pool))
        return second.count > first.count ? second : first
    }

    private static func byRelatives(_ words: [PracticeWord], pool: PracticePool) -> [PracticeWord] {
        let groups = Dictionary(grouping: words, by: pool.relatives)
        return groups.keys.sorted().flatMap { groups[$0] ?? [] }
    }

    /// Splits words into rounds of 3-5 without a remainder. Words that collide with each other go to different rounds.
    private static func rounds(_ words: [PracticeWord], pool: PracticePool, limit: Int = .max) -> [[PracticeWord]] {
        let twins = Set(words.filter(pool.hasTwin).map(\.id))
        var count = min(words.count, limit)
        while count >= roundSizes.lowerBound {
            // Words with a twin first, while every round still has room. The words after `count` stand in for
            // those that find no place.
            let wanted = words.prefix(count)
            var orders = [wanted.filter { twins.contains($0.id) } + wanted.filter { !twins.contains($0.id) } + words.dropFirst(count)]
            if !twins.isEmpty { orders.append(byRelatives(words, pool: pool)) }
            // As few rounds as possible; more of them only to keep words apart.
            let fewest = (count + roundSizes.upperBound - 1) / roundSizes.upperBound
            let numbers = twins.isEmpty ? [fewest] : Array(Set([fewest, count / roundSizes.lowerBound])).sorted()
            var most = 0
            for number in numbers {
                for order in orders {
                    let rounds = place(order, count: count, rounds: number, pool: pool)
                    let placed = rounds.reduce(0) { $0 + $1.count }
                    if placed == count { return rounds }
                    most = max(most, placed)
                }
            }
            count = min(count - 1, most)
        }
        return []
    }

    private static func place(_ words: [PracticeWord], count: Int, rounds number: Int, pool: PracticePool) -> [[PracticeWord]] {
        let sizes = (0..<number).map { count / number + ($0 < count % number ? 1 : 0) }
        var rounds = [[PracticeWord]](repeating: [], count: number)
        var placed = 0
        var firstFree = 0
        for word in words {
            if placed == count { break }
            while rounds[firstFree].count == sizes[firstFree] { firstFree += 1 }
            guard let index = rounds.indices[firstFree...].first(where: { index in
                rounds[index].count < sizes[index] && !rounds[index].contains { pool.collide($0, word) }
            }) else { continue }
            rounds[index].append(word)
            placed += 1
        }
        return rounds
    }

    // MARK: The other modes

    /// The modes take turns in a circle; a mode that fits none of the words left is passed over.
    private static func turns(
        words: [PracticeWord],
        modes: [PracticeMode],
        pool: PracticePool,
        lastModes: [UUID: PracticeMode],
        using generator: inout some RandomNumberGenerator
    ) -> [PracticeQuestion] {
        guard !words.isEmpty, !modes.isEmpty else { return [] }
        let fits = Dictionary(uniqueKeysWithValues: modes.map { mode in
            (mode, Set(words.filter { pool.fits($0, mode) }.map(\.id)))
        })
        // A mode gets the words it suits best, but never at the price of another mode going empty.
        var preferred = Dictionary(uniqueKeysWithValues: modes.map { mode in
            let fitting = words.filter { fits[mode]?.contains($0.id) == true }
            return (mode, (0...5).flatMap { value in
                fitting.filter { suitability($0, mode) + (lastModes[$0.id] == mode ? 3 : 0) == value }
            }[...])
        })
        var first = firstCircle(modes: modes) { Array(preferred[$0] ?? []) }
        var taken = Set(first.values.map(\.id))
        func next(for mode: PracticeMode) -> PracticeWord? {
            while let word = preferred[mode]?.popFirst() {
                if taken.insert(word.id).inserted { return word }
            }
            return nil
        }

        var result: [PracticeQuestion] = []
        var typed = 0
        func ask(_ word: PracticeWord, _ mode: PracticeMode) {
            var next = question(mode, [word], using: &generator)
            if mode == .typing {
                next.side = typed.isMultiple(of: 2) ? .word : .translation
                typed += 1
            }
            result.append(next)
        }
        while result.count < words.count {
            let before = result.count
            for mode in modes {
                if let word = first.removeValue(forKey: mode) {
                    ask(word, mode)
                } else if let word = next(for: mode) {
                    ask(word, mode)
                }
            }
            if result.count == before { break }
        }
        return result
    }

    /// Lower suits better: new words to recognising, learned ones to recalling.
    private static func suitability(_ word: PracticeWord, _ mode: PracticeMode) -> Int {
        let stage = switch word.lifecycle {
        case .new: 0
        case .learning: 1
        case .learned: 2
        }
        return mode.isRecognition ? stage : 2 - stage
    }

    /// A word of its own for as many modes as possible (augmenting paths).
    private static func firstCircle(
        modes: [PracticeMode],
        candidates: (PracticeMode) -> [PracticeWord]
    ) -> [PracticeMode: PracticeWord] {
        // More words than modes are never needed to find a place for each mode.
        let options = Dictionary(uniqueKeysWithValues: modes.map { ($0, Array(candidates($0).prefix(modes.count))) })
        var owner: [UUID: PracticeMode] = [:]
        var result: [PracticeMode: PracticeWord] = [:]
        func place(_ mode: PracticeMode, _ seen: inout Set<UUID>) -> Bool {
            for word in options[mode] ?? [] where seen.insert(word.id).inserted {
                if let current = owner[word.id], !place(current, &seen) { continue }
                owner[word.id] = mode
                result[mode] = word
                return true
            }
            return false
        }
        for mode in modes {
            var seen: Set<UUID> = []
            _ = place(mode, &seen)
        }
        return result
    }

    private static func question(
        _ mode: PracticeMode,
        _ words: [PracticeWord],
        using generator: inout some RandomNumberGenerator
    ) -> PracticeQuestion {
        PracticeQuestion(id: UUID.random(using: &generator), mode: mode, wordIDs: words.map(\.id))
    }
}

/// The questions of a running practice: what is asked now, what comes back.
struct PracticeQueue: Equatable, Sendable {
    static let maximumRepeats = 2

    private(set) var questions: [PracticeQuestion]
    private(set) var position = 0

    init(_ questions: [PracticeQuestion]) { self.questions = questions }

    var current: PracticeQuestion? { questions.indices.contains(position) ? questions[position] : nil }

    /// Goes to the next question. Words answered wrong come back at the end, at most twice, in the same mode.
    /// A word missed in Pairs comes back in Quiz, else in Typing, else not at all.
    mutating func advance(wrong: Set<UUID>, pool: PracticePool, using generator: inout some RandomNumberGenerator) {
        guard let current else { return }
        position += 1
        guard current.repeatNumber < Self.maximumRepeats else { return }
        for id in current.wordIDs where wrong.contains(id) {
            guard let word = pool.word(id) else { continue }
            let mode: PracticeMode? = current.mode == .pairs
                ? [.quiz, .typing].first { pool.fits(word, $0) }
                : current.mode
            guard let mode else { continue }
            questions.append(PracticeQuestion(
                id: UUID.random(using: &generator),
                mode: mode,
                wordIDs: [id],
                side: current.side,
                repeatNumber: current.repeatNumber + 1
            ))
        }
    }

    /// Leaves these words in the current round of Pairs; the others are asked right after it, one by one.
    mutating func splitRound(keeping kept: [UUID], others: [(id: UUID, mode: PracticeMode)], using generator: inout some RandomNumberGenerator) {
        guard let current else { return }
        questions[position] = PracticeQuestion(id: current.id, mode: .pairs, wordIDs: kept)
        questions.insert(contentsOf: others.map {
            PracticeQuestion(id: UUID.random(using: &generator), mode: $0.mode, wordIDs: [$0.id])
        }, at: position + 1)
    }

    /// Asks the current word in another mode, or not at all.
    mutating func replaceMode(with mode: PracticeMode?) {
        guard let current else { return }
        if let mode {
            questions[position] = PracticeQuestion(
                id: current.id, mode: mode, wordIDs: current.wordIDs, side: .word, repeatNumber: current.repeatNumber
            )
        } else {
            questions.remove(at: position)
        }
    }

    /// A word deleted in another window: its questions are skipped, a round of Pairs goes on without it.
    mutating func remove(_ id: UUID) {
        for index in questions.indices.reversed() where index >= position && questions[index].wordIDs.contains(id) {
            let question = questions[index]
            let rest = question.wordIDs.filter { $0 != id }
            if rest.isEmpty {
                questions.remove(at: index)
            } else {
                questions[index] = PracticeQuestion(
                    id: question.id, mode: question.mode, wordIDs: rest, side: question.side, repeatNumber: question.repeatNumber
                )
            }
        }
    }
}

extension UUID {
    static func random(using generator: inout some RandomNumberGenerator) -> UUID {
        var bytes = (0..<16).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        bytes[6] = bytes[6] & 0x0F | 0x40
        bytes[8] = bytes[8] & 0x3F | 0x80
        return NSUUID(uuidBytes: bytes) as UUID
    }
}

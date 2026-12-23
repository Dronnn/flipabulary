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

/// Chooses the words of a practice and gives every one of them a mode. Every word is asked, and every chosen mode
/// comes: with few words and many modes a word is asked in several of them. Pure: the same seed gives the same plan.
enum PracticePlan {
    static let roundSizes = 2...5

    /// Which of the words can be asked in the chosen modes.
    static func fitting(in pool: PracticePool, modes: Set<PracticeMode>) -> [PracticeWord] {
        pool.words.filter { word in modes.contains { pool.fits(word, $0) } }
    }

    /// The fewest words that let every mode come.
    static func minimumCount(in pool: PracticePool, modes: Set<PracticeMode>) -> Int {
        let possible = modes.filter { mode in pool.words.contains { pool.fits($0, mode) } }
        guard !possible.isEmpty else { return 0 }
        let others = PracticeMode.allCases.filter { $0 != .pairs && possible.contains($0) }
        return max(cover(modes: others, words: pool.words, pool: pool).count, possible.contains(.pairs) ? roundSizes.lowerBound : 1)
    }

    /// As few words as possible that together fit all of the modes.
    private static func cover(modes: [PracticeMode], words: [PracticeWord], pool: PracticePool) -> [PracticeWord] {
        // One word for every combination of modes is enough.
        var samples: [Int: PracticeWord] = [:]
        var order: [Int] = []
        for word in words {
            let mask = modes.indices.reduce(0) { pool.fits(word, modes[$1]) ? $0 | 1 << $1 : $0 }
            if mask != 0, samples.updateValue(word, forKey: mask) == nil { order.append(mask) }
        }
        let all = order.reduce(0, |)
        var found: [Int: [Int]] = [0: []]
        var border = [0]
        while found[all] == nil {
            var next: [Int] = []
            for covered in border {
                for mask in order where found[covered | mask] == nil {
                    found[covered | mask] = found[covered, default: []] + [mask]
                    next.append(covered | mask)
                }
            }
            border = next
        }
        return found[all, default: []].compactMap { samples[$0] }
    }

    /// - Parameters:
    ///   - count: how many words are wanted; fewer are asked when fewer fit, more when the modes need them.
    ///   - lastModes: how the words were asked last time. They get another mode where possible.
    static func questions(
        pool: PracticePool,
        modes: Set<PracticeMode>,
        count: Int,
        lastModes: [UUID: PracticeMode] = [:],
        using generator: inout some RandomNumberGenerator
    ) -> [PracticeQuestion] {
        guard count > 0 else { return [] }
        let words = fitting(in: pool, modes: modes).shuffled(using: &generator)
        let others = PracticeMode.allCases.filter { mode in
            mode != .pairs && modes.contains(mode) && words.contains { pool.fits($0, mode) }
        }
        let count = max(count, minimumCount(in: pool, modes: modes))
        // Taken at random, but every mode first gets a word it can ask, where possible one of its own.
        let needed = others.count > count
            ? cover(modes: others, words: words, pool: pool)
            : Array(firstCircle(modes: others.shuffled(using: &generator)) { mode in words.filter { pool.fits($0, mode) } }.values)
        let neededIDs = Set(needed.map(\.id))
        let asked = Array((words.filter { neededIDs.contains($0.id) } + words.filter { !neededIDs.contains($0.id) }).prefix(count))

        var paired: [[PracticeWord]] = []
        if modes.contains(.pairs), asked.count >= roundSizes.lowerBound {
            let onlyPairs = asked.filter { word in !others.contains { pool.fits(word, $0) } }
            paired = onlyPairs.count > roundSizes.upperBound || onlyPairs.count == asked.count
                ? rounds(onlyPairs, pool: pool)
                : [round(onlyPairs, of: asked, needed: neededIDs, pool: pool, lastModes: lastModes)]
        }
        let pairedIDs = Set(paired.joined().map(\.id))
        let left = asked.filter { !pairedIDs.contains($0.id) }
        var result = paired.map { question(.pairs, $0, using: &generator) }
            + turns(words: left.shuffled(using: &generator), modes: others, pool: pool, lastModes: lastModes, using: &generator)
        // More modes than words: the rest take the words that were asked least.
        var times = result.flatMap(\.wordIDs).reduce(into: [UUID: Int]()) { $0[$1, default: 0] += 1 }
        for mode in others.shuffled(using: &generator) where !result.contains(where: { $0.mode == mode }) {
            let last = result.last?.wordIDs ?? []
            func rank(_ word: PracticeWord) -> Int { times[word.id, default: 0] * 2 + (last == [word.id] ? 1 : 0) }
            guard let word = asked.filter({ pool.fits($0, mode) }).min(by: { rank($0) < rank($1) }) else { continue }
            times[word.id, default: 0] += 1
            result.append(question(mode, [word], using: &generator))
        }
        return result
    }

    // MARK: Pairs

    /// The one round of a mixed practice: words that fit nothing else, then new words, because recognising comes
    /// before recalling. Words another mode depends on are taken only when there are no others.
    private static func round(
        _ onlyPairs: [PracticeWord],
        of words: [PracticeWord],
        needed: Set<UUID>,
        pool: PracticePool,
        lastModes: [UUID: PracticeMode]
    ) -> [PracticeWord] {
        func rank(_ word: PracticeWord) -> Int {
            (word.lifecycle == .new ? 0 : 1) + (lastModes[word.id] == .pairs ? 2 : 0)
        }
        let order = (0...3).flatMap { value in words.filter { rank($0) == value } }
        let limit = min(roundSizes.upperBound, max(3, words.count - needed.count))
        var round = onlyPairs
        func fill(upTo limit: Int, from words: [PracticeWord], apart: Bool = true) {
            for word in words where round.count < limit && !round.contains(where: { $0.id == word.id }) {
                if !apart || !round.contains(where: { pool.collide($0, word) }) { round.append(word) }
            }
        }
        fill(upTo: limit, from: order.filter { !needed.contains($0.id) })
        // A smaller round is better than one that takes the only word of another mode.
        fill(upTo: roundSizes.lowerBound, from: order)
        fill(upTo: roundSizes.lowerBound, from: order, apart: false)
        return round
    }

    /// Splits words into rounds of 3-5 without a remainder; only two words make a round of 2. Words that collide go
    /// to different rounds where there is a way.
    private static func rounds(_ words: [PracticeWord], pool: PracticePool) -> [[PracticeWord]] {
        // Words with a twin first, while every round still has room.
        let order = words.filter { pool.twins.contains($0.id) } + words.filter { !pool.twins.contains($0.id) }
        // As few rounds as possible; more of them only to keep words apart.
        let fewest = (words.count + roundSizes.upperBound - 1) / roundSizes.upperBound
        let first = place(order, rounds: fewest, pool: pool)
        let most = words.count / 3
        guard first.collides, most > fewest else { return first.rounds }
        let second = place(order, rounds: most, pool: pool)
        return second.collides ? first.rounds : second.rounds
    }

    private static func place(_ words: [PracticeWord], rounds number: Int, pool: PracticePool) -> (rounds: [[PracticeWord]], collides: Bool) {
        let sizes = (0..<number).map { words.count / number + ($0 < words.count % number ? 1 : 0) }
        var rounds = [[PracticeWord]](repeating: [], count: number)
        var collides = false
        var firstFree = 0
        for word in words {
            while rounds[firstFree].count == sizes[firstFree] { firstFree += 1 }
            let apart = rounds.indices[firstFree...].first { index in
                rounds[index].count < sizes[index] && !rounds[index].contains { pool.collide($0, word) }
            }
            if apart == nil { collides = true }
            rounds[apart ?? firstFree].append(word)
        }
        return (rounds, collides)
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

    /// First answers that are still to come, the question on the screen included.
    var openAnswers: Int {
        questions.dropFirst(position).reduce(0) { $0 + ($1.repeatNumber == 0 ? $1.wordIDs.count : 0) }
    }

    /// A word comes back at most twice in a practice, however many modes ask it.
    func canRepeat(_ id: UUID) -> Bool { repeats(of: id) < Self.maximumRepeats }

    private func repeats(of id: UUID) -> Int {
        questions.count { $0.repeatNumber > 0 && $0.wordIDs.contains(id) }
    }

    /// Goes to the next question. Words answered wrong come back at the end, at most twice, in the same mode.
    /// A word missed in Pairs comes back in Quiz, else in Typing, else not at all.
    mutating func advance(wrong: Set<UUID>, pool: PracticePool, using generator: inout some RandomNumberGenerator) {
        guard let current else { return }
        position += 1
        for id in current.wordIDs where wrong.contains(id) && canRepeat(id) {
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
                repeatNumber: repeats(of: id) + 1
            ))
        }
    }

    /// The word was changed while it was on the screen: a new question about it.
    mutating func renew(using generator: inout some RandomNumberGenerator) {
        guard let current else { return }
        questions[position] = PracticeQuestion(
            id: UUID.random(using: &generator), mode: current.mode, wordIDs: current.wordIDs,
            side: current.side, repeatNumber: current.repeatNumber
        )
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

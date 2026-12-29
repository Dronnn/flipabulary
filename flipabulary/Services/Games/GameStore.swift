import Foundation
import Observation

/// Finished games and what they have shown about the words. A file of its own: the library is not touched by a game.
@MainActor
@Observable
final class GameStore {
    private struct Stored: Codable {
        var results: [GameResult] = []
        var words: [UUID: GameWordTally] = [:]
    }

    private var stored: Stored
    /// The old file can neither be read nor put aside: nothing is written over it.
    @ObservationIgnored private var isBlocked = false
    /// The last result would be gone with the app.
    private(set) var isUnsaved = false
    /// Words of the last game of each kind; they rest in the next one.
    @ObservationIgnored var seen: [GameKind: Set<UUID>] = [:]
    @ObservationIgnored private let file: URL?
    @ObservationIgnored private let clock: DateProviding

    /// Without a file nothing is kept (tests, previews).
    init(file: URL?, clock: DateProviding = SystemClock()) {
        self.file = file
        self.clock = clock
        stored = Stored()
        if let file { (stored, isBlocked) = Self.read(file) }
    }

    static var defaultFile: URL { URL.applicationSupportDirectory.appending(path: "games.json") }

    /// A file that cannot be read is put aside: the next save must not write over it.
    private static func read(_ file: URL) -> (Stored, isBlocked: Bool) {
        guard FileManager.default.fileExists(atPath: file.path) else { return (Stored(), false) }
        do {
            return try (JSONDecoder().decode(Stored.self, from: Data(contentsOf: file)), false)
        } catch {
            let aside = file.deletingPathExtension().appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970)).json")
            return (Stored(), (try? FileManager.default.moveItem(at: file, to: aside)) == nil)
        }
    }

    private func save() {
        guard let file else { return }
        guard !isBlocked else { return isUnsaved = true }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(stored).write(to: file, options: .atomic)
            isUnsaved = false
        } catch {
            isUnsaved = true
        }
    }

    // MARK: Reading

    var results: [GameResult] { stored.results }
    var words: [UUID: GameWordTally] { stored.words }

    func results(of kind: GameKind) -> [GameResult] { stored.results.filter { $0.kind == kind } }
    func record(of kind: GameKind, size: Int) -> GameResult? { GameResult.record(of: kind, size: size, in: stored.results) }
    func bestStars(of kind: GameKind) -> Int { results(of: kind).map(\.stars).max() ?? 0 }

    // MARK: Writing

    func add(_ result: GameResult, answers: [GameAnswer]) {
        stored.results.append(result)
        for answer in GameAnswer.first(of: answers) {
            var tally = stored.words[answer.wordID] ?? GameWordTally(last: result.date, kind: result.kind)
            tally.add(answer.outcome)
            (tally.last, tally.kind) = (result.date, result.kind)
            stored.words[answer.wordID] = tally
        }
        save()
    }

    /// Cards that were merged into others.
    func moveWords(_ map: [UUID: UUID]) {
        let moved = map.filter { stored.words[$0.key] != nil && $0.key != $0.value }
        guard !moved.isEmpty else { return }
        for (old, new) in moved {
            guard let tally = stored.words.removeValue(forKey: old) else { continue }
            if stored.words[new] == nil { stored.words[new] = tally } else { stored.words[new]?.add(tally) }
        }
        save()
    }

    /// Words that are no longer in the library. An empty library is one that could not be read.
    func forgetWords(except known: Set<UUID>) {
        guard !known.isEmpty else { return }
        let left = stored.words.filter { known.contains($0.key) }
        guard left.count < stored.words.count else { return }
        stored.words = left
        save()
    }

    func clear() {
        stored = Stored()
        seen = [:]
        save()
    }
}

#if DEBUG
extension GameStore {
    /// Three weeks of games, for the screens.
    func fillWithSamples(words: [UUID]) {
        var random = SeededGenerator(seed: 11)
        for (index, kind) in GameKind.allCases.enumerated() {
            for game in 0..<(3 + index % 5 * 3) {
                let value: Double = switch kind {
                case .memory: .random(in: 9...18, using: &random)
                case .search: .random(in: 60...200, using: &random)
                case .pairs: .random(in: 17...44, using: &random)
                case .guess: .random(in: 14...28, using: &random)
                case .odd, .bingo: .random(in: 5...10, using: &random)
                default: .random(in: 11...34, using: &random)
                }
                let size = switch kind {
                case .memory: 12
                case .search: 85
                case .pairs: 6
                case .guess: 5
                case .odd: 10
                case .bingo: 16
                default: 0
                }
                let result = GameResult(
                    kind: kind, size: size, date: .now.addingTimeInterval(-Double(game * (index + 2)) * 40_000), value: kind == .pairs ? value : value.rounded(),
                    stars: .random(in: 1...3, using: &random)
                )
                add(result, answers: words.shuffled(using: &random).prefix(5).map { GameAnswer(wordID: $0, isKnown: Bool.random(using: &random)) })
            }
        }
    }
}
#endif

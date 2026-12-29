import SwiftUI

/// The words of the games and which games can be played with them. Lives as long as the list of games is open.
@MainActor
@Observable
final class GameHall: Identifiable {
    private(set) var library: PracticeLibrary?
    /// Of every game the sizes that are possible; an empty list when there are not enough words.
    private(set) var sizes: [GameKind: [Int]]?
    /// Words that do not go into the grid of letters.
    private(set) var unfitForSearch = 0
    private(set) var words: GameWords?
    /// Of Odd one out with these words; a round can differ by one or two.
    private(set) var questions = 10
    /// Exactly these words, from the results. Forgotten with the hall.
    private(set) var picked: [UUID]?
    var room = GameRoom() { didSet { if room != oldValue { reload() } } }

    private let app: AppEnvironment
    @ObservationIgnored private var loading: Task<Void, Never>?

    init(app: AppEnvironment, picked: [UUID]? = nil) {
        self.app = app
        self.picked = picked
        reload()
    }

    var choice: GameChoice { app.preferences.preferences.gameChoice }
    var scopes: [PracticeScope] { picked.map { [.words($0)] } ?? choice.scopes }

    func cards(in scopes: [PracticeScope]) -> [CardDisplayModel] {
        guard let library else { return [] }
        var seen = Set<UUID>()
        return scopes.flatMap(library.cards).filter { seen.insert($0.id).inserted }
    }

    /// "3 stacks · 64 words"
    var choiceText: String {
        guard let library else { return "" }
        let count = L10n.format("%lld words", cards(in: scopes).count)
        if picked != nil { return L10n.text("Hard in games") + " · " + count }
        guard scopes.count > 1 else { return PracticeScopeRow.title(of: scopes[0], in: library) + " · " + count }
        return (choice.stacks.count == scopes.count ? L10n.format("%lld stacks", scopes.count) : L10n.format("%lld selections", scopes.count)) + " · " + count
    }

    func choose(_ choice: GameChoice) {
        picked = nil
        app.preferences.preferences.gameChoice = choice
        app.services.games.seen = [:]
        reload()
    }

    func play(with words: [UUID]) {
        picked = words
        reload()
    }

    func reload() {
        loading?.cancel()
        loading = Task { [weak self] in await self?.load() }
    }

    /// Waits for the words that are being read.
    func ready() async { await loading?.value }

    private func load() async {
        let index = await app.library.buildListIndex(rules: app.preferences.preferences.rules)
        guard !Task.isCancelled else { return }
        // A library that cannot be read right now is not an empty one.
        if let index {
            library = PracticeLibrary(cards: index.entries.map(\.card), sets: app.preferences.preferences.widgetWordSets, mistakes: app.practice.recentMistakes())
            app.services.games.forgetWords(except: Set(index.entries.map(\.card.id)))
        } else if library == nil {
            library = PracticeLibrary()
        }
        guard let library else { return }
        let chosen = Set(cards(in: scopes).map(\.id)), room = room
        guard let pool = await app.practice.loadPool(wordIDs: library.cards.map(\.id)), !Task.isCancelled else { return }
        let made = await Task.detached(priority: .userInitiated) {
            // What is too long for the board is still a right translation.
            let all = pool.words, mine = all.filter { chosen.contains($0.id) }, fitting = mine.filter(room.fits), onBoard = Set(fitting.map(\.id))
            let words = GameWords(fitting, knowing: all.filter { !onBoard.contains($0.id) })
            var generator = SystemRandomNumberGenerator()
            var sizes: [GameKind: [Int]] = [:]
            var questions = 10
            for kind in GameKind.allCases {
                sizes[kind] = (kind.sizes.isEmpty ? [0] : kind.sizes).filter {
                    let round = GameRound.make(kind, size: $0, words: words, room: room, using: &generator)
                    if case .odd(let game)? = round { questions = game.questions.count }
                    return round != nil
                }
            }
            return (words, sizes, questions, mine.count { WordSearchGrid.letters(of: $0) == nil })
        }.value
        guard !Task.isCancelled else { return }
        (words, sizes, questions, unfitForSearch) = made
    }

    func canPlay(_ kind: GameKind) -> Bool { sizes?[kind]?.isEmpty == false }

    /// The last size, or the nearest one that is possible.
    func size(of kind: GameKind) -> Int {
        let possible = sizes?[kind] ?? [], wanted = app.preferences.preferences.gameSizes[kind.rawValue] ?? (kind == .memory ? 12 : kind.sizes.first ?? 0)
        return possible.contains(wanted) ? wanted : possible.last { $0 < wanted } ?? possible.first ?? wanted
    }

    func setSize(_ size: Int, of kind: GameKind) { app.preferences.preferences.gameSizes[kind.rawValue] = size }

    /// A new round, made beside the main thread.
    func round(of kind: GameKind, size: Int, only: Set<UUID>? = nil) async -> GameRound? {
        guard let words else { return nil }
        let seen = only == nil ? app.services.games.seen[kind] ?? [] : [], room = room
        return await Task.detached(priority: .userInitiated) {
            var generator = SystemRandomNumberGenerator()
            // Chance decides which words meet: with few words one attempt can fail.
            for _ in 0..<5 {
                if let round = GameRound.make(kind, size: size, words: words, after: seen, only: only, room: room, using: &generator) { return round }
            }
            return nil
        }.value
    }
}

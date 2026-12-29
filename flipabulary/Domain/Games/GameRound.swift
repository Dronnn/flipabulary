import CoreGraphics
import Foundation
import UIKit

/// How much room the pieces have; words that would have to be cut stay out of a game.
struct GameRoom: Equatable, Sendable {
    /// Of the board, without the margins.
    var width: CGFloat = 362
    var height: CGFloat = 560
    var isLarge = false
    /// How much bigger letters are than usual.
    var scale: CGFloat = 1

    /// Columns and size of cards in the shape of a playing card.
    func cards(_ count: Int, gap: CGFloat = 11) -> (columns: Int, size: CGSize) {
        let shape: CGFloat = 1.42
        return (2...5).filter { count % $0 == 0 || count == 20 && $0 == 4 }.map { columns -> (columns: Int, size: CGSize) in
            let rows = CGFloat(count / columns)
            let wide = (width - gap * CGFloat(columns - 1)) / CGFloat(columns), high = (height - gap * (rows - 1)) / rows
            let card = min(wide, high / 1.12, 130)
            return (columns, CGSize(width: card, height: min(high, card * shape)))
        }.max { $0.size.width * $0.size.height < $1.size.width * $1.size.height } ?? (4, CGSize(width: 82, height: 116))
    }

    /// In so many lines when it is made 30 percent smaller at most, and no word broken.
    func fits(_ text: String, width: CGFloat, size: CGFloat, lines: Int) -> Bool {
        let font = UIFont(name: "Poppins-SemiBold", size: size * 0.7) ?? .systemFont(ofSize: size * 0.7, weight: .semibold)
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        let isDense = text.utf8.count > text.count * 2 && !text.contains(" ") && WordSearchGrid.Script(text.first ?? " ")?.isDense == true
        if !isDense {
            for word in text.split(whereSeparator: \.isWhitespace) where (String(word) as NSString).size(withAttributes: attributes).width > width { return false }
        }
        let box = (text as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attributes, context: nil
        )
        return box.height <= font.lineHeight * CGFloat(lines) * 1.2 + 1
    }

    func fits(_ word: PracticeWord, width: CGFloat, size: CGFloat, lines: Int) -> Bool {
        fits(word.word, width: width, size: size, lines: lines) && fits(word.translation, width: width, size: size, lines: lines)
    }

    /// The largest pieces any game has.
    func fits(_ word: PracticeWord) -> Bool { fits(word, width: width / 2 - 34, size: 17 * min(scale, 1.3), lines: 3) }

    func fits(_ word: PracticeWord, in kind: GameKind, size: Int) -> Bool {
        switch kind {
        case .memory: fits(word, width: cards(size).size.width - 12, size: 15 * min(scale, 1.2), lines: 3)
        case .bingo: fits(word.translation, width: (width - 27) / 4 - 10, size: 13.5 * min(scale, 1.2), lines: 2) && fits(word.word, width: width - 170, size: 26, lines: 2)
        case .guess: fits(word.translation, width: width - 20, size: 24, lines: 2)
        case .search: fits(word.translation, width: width - 60, size: 15, lines: 1)
        default: true
        }
    }
}

/// A game that is ready to be played.
enum GameRound: Sendable {
    case memory(MemoryGame), search(SearchGame), sprint(SprintGame), pairs(PairsGame)
    case guess(GuessGame), bingo(BingoGame), fall(FallGame), odd(OddGame)

    /// Nil when the words are not enough.
    /// - Parameter only: the words of the last game once more.
    static func make(
        _ kind: GameKind, size: Int, words: GameWords, after seen: Set<UUID> = [], only: Set<UUID>? = nil, room: GameRoom = GameRoom(),
        using generator: inout some RandomNumberGenerator
    ) -> GameRound? {
        let fits = { (word: PracticeWord) in only?.contains(word.id) != false && room.fits(word, in: kind, size: size) }
        func picked(_ count: Int, _ generator: inout some RandomNumberGenerator) -> [PracticeWord]? {
            let words = words.pick(count, after: seen, where: fits, using: &generator)
            return words.count == count ? words : nil
        }
        switch kind {
        case .memory: return picked(size / 2, &generator).map { .memory(MemoryGame(words: $0, using: &generator)) }
        case .pairs: return picked(size, &generator).map { .pairs(PairsGame(words: $0, using: &generator)) }
        case .bingo: return picked(16, &generator).flatMap { BingoGame(words: $0, using: &generator) }.map { .bingo($0) }
        case .search: return SearchGame(words: words, after: seen, isLarge: room.isLarge, where: fits, using: &generator).map { .search($0) }
        case .sprint: return SprintGame(words: words, after: seen, where: fits, using: &generator).map { .sprint($0) }
        case .guess: return GuessGame(words: words, after: seen, where: fits, using: &generator).map { .guess($0) }
        case .fall: return FallGame(words: words, after: seen, where: fits, using: &generator).map { .fall($0) }
        case .odd: return OddGame(words: words, after: seen, where: fits, using: &generator).map { .odd($0) }
        }
    }

    /// The words that are known before the game; those of the others come one by one.
    var wordIDs: Set<UUID> {
        switch self {
        case .memory(let game): Set(game.cards.map(\.wordID))
        case .search(let game): Set(game.grid.hidden.map(\.id))
        case .pairs(let game): Set(game.boards.flatMap(\.words))
        case .bingo(let game): Set(game.board)
        case .guess(let game): Set(game.puzzles.map(\.word.id))
        case .odd(let game): Set(game.questions.map(\.oddID))
        case .sprint, .fall: []
        }
    }
}

extension GameKind {
    /// The same words can be played once more without knowing the answers.
    var canRepeatWords: Bool { self == .memory || self == .search || self == .pairs || self == .bingo }
}

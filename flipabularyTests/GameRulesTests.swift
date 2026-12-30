import SwiftUI
import XCTest
@testable import flipabulary

final class GameRulesTests: XCTestCase {
    private static let stack = UUID()

    private func word(_ word: String, _ translation: String, stack: UUID = GameRulesTests.stack, language: String? = "en") -> PracticeWord {
        PracticeWord(id: UUID(), stackID: stack, word: word, translation: translation, wordLanguage: language, translationLanguage: "ru")
    }

    private static let nouns = [
        ("bridge", "мост"), ("ticket", "билет"), ("luggage", "багаж"), ("delay", "задержка"), ("tip", "чаевые"), ("receipt", "чек"), ("map", "карта"),
        ("train", "поезд"), ("window", "окно"), ("key", "ключ"), ("door", "дверь"), ("taxi", "такси"), ("room", "номер"), ("bill", "счёт"),
        ("visa", "виза"), ("flight", "рейс"), ("street", "улица"), ("market", "рынок"), ("garden", "сад"), ("river", "река"),
    ]
    private var words: [PracticeWord] { Self.nouns.map { word($0.0, $0.1) } }

    // MARK: Memory

    func testMemoryBlamesOnlyWhatWasSeen() {
        var random = SeededGenerator(seed: 1)
        var game = MemoryGame(words: Array(words.prefix(4)), using: &random)
        func place(_ index: Int, _ isWord: Bool) -> Int { game.cards.firstIndex { $0.wordID == ids[index] && $0.isWord == isWord }! }
        let ids = Array(Set(game.cards.map(\.wordID)))
        XCTAssertEqual(game.tap(place(0, true)), .opened)
        XCTAssertEqual(game.tap(place(0, true)), .none, "the same card twice")
        XCTAssertEqual(game.tap(place(1, false)), .noPair)
        XCTAssertEqual(game.mistakes, 0)
        // A new card first, then by chance the partner of one that was seen: nobody could know.
        XCTAssertEqual(game.tap(place(2, true)), .opened)
        XCTAssertEqual(game.open.count, 1, "the wrong pair closes with the next tap")
        XCTAssertEqual(game.tap(place(1, true)), .noPair)
        XCTAssertEqual(game.mistakes, 0)
        // The partner of the first card was seen before.
        _ = game.tap(place(1, true))
        XCTAssertEqual(game.tap(place(3, true)), .noPair)
        XCTAssertEqual(game.mistakes, 1)
        for index in 0..<4 {
            _ = game.tap(place(index, true))
            XCTAssertEqual(game.tap(place(index, false)), index == 3 ? .finished : .pair)
        }
        XCTAssertTrue(game.isOver)
        XCTAssertEqual(game.moves, 7)
        XCTAssertEqual(game.stars, 2)
        XCTAssertEqual(Set(game.answers.map(\.outcome)), [.met])
    }

    // MARK: Sprint

    func testSprintIsHalfRightAndRepeatsNothingSoon() throws {
        for seed in 1...30 {
            var random = SeededGenerator(seed: UInt64(seed))
            var game = try XCTUnwrap(SprintGame(words: GameWords(Array(words.prefix(8 + seed % 12))), using: &random))
            var seen: [UUID] = [], truths: [Bool] = []
            for _ in 0..<40 {
                let question = game.question
                XCTAssertEqual(question.isRight, question.shown == question.word.translation)
                XCTAssertFalse(seen.suffix(7).contains(question.word.id))
                seen.append(question.word.id)
                truths.append(question.isRight)
                XCTAssertNotNil(game.answer(question.isRight))
                game.next(using: &random)
            }
            XCTAssertEqual(truths.prefix(20).count { $0 }, 10)
            XCTAssertEqual(game.points, 5 + 35 * 2)
            XCTAssertEqual(game.stars, 3)
        }
    }

    func testSprintBringsAMissedWordBackAndBlindTappingGivesOneStar() throws {
        var random = SeededGenerator(seed: 5)
        var game = try XCTUnwrap(SprintGame(words: GameWords(words), using: &random))
        let missed = game.question.word.id
        XCTAssertNil(game.answer(!game.question.isRight))
        var came = false
        for _ in 0..<12 {
            game.next(using: &random)
            if game.question.word.id == missed { came = game.question.isAgain }
            _ = game.answer(game.question.isRight)
        }
        XCTAssertTrue(came)
        XCTAssertEqual(game.corrected, [missed])

        var blind = try XCTUnwrap(SprintGame(words: GameWords(words), using: &random))
        for _ in 0..<100 {
            _ = blind.answer(true)
            blind.next(using: &random)
        }
        XCTAssertEqual(blind.stars, 1)
    }

    // MARK: Pairs

    func testPairsLieApartAndMistakesFreeTheTiles() {
        for seed in 1...50 {
            var random = SeededGenerator(seed: UInt64(seed))
            let game = PairsGame(words: Array(words.prefix(12)), using: &random)
            XCTAssertEqual(game.boards.count, 2)
            for board in game.boards {
                XCTAssertEqual(Set(board.words), Set(board.translations))
                XCTAssertFalse(zip(board.words, board.translations).contains { $0 == $1 })
            }
        }
        var random = SeededGenerator(seed: 1)
        var game = PairsGame(words: Array(words.prefix(6)), using: &random)
        let ids = game.boards[0].words
        typealias Tile = PairsGame.Tile
        XCTAssertEqual(game.tap(Tile(side: .translation, id: ids[0])), .chosen, "from either side")
        XCTAssertEqual(game.tap(Tile(side: .translation, id: ids[1])), .chosen)
        XCTAssertEqual(game.chosen?.id, ids[1])
        XCTAssertEqual(game.tap(Tile(side: .translation, id: ids[1])), .put(back: true))
        _ = game.tap(Tile(side: .word, id: ids[0]))
        XCTAssertEqual(game.tap(Tile(side: .translation, id: ids[1])), .noPair(Tile(side: .word, id: ids[0]), Tile(side: .translation, id: ids[1])))
        XCTAssertNil(game.chosen)
        for id in ids {
            _ = game.tap(Tile(side: .word, id: id))
            XCTAssertEqual(game.tap(Tile(side: .translation, id: id)), id == ids[5] ? .finished : .pair)
        }
        XCTAssertEqual(game.answers.count { $0.outcome == .known }, 4)
        XCTAssertEqual(game.stars(seconds: 24), 3)
        XCTAssertEqual(game.stars(seconds: 30), 2)
        XCTAssertEqual(game.stars(seconds: 43), 1)
    }

    // MARK: Odd one out

    func testExactlyOneTranslationIsWrong() throws {
        for seed in 1...50 {
            var random = SeededGenerator(seed: UInt64(seed))
            let count = 7 + seed % 13, all = Array(words.prefix(count))
            var game = try XCTUnwrap(OddGame(words: GameWords(all), using: &random))
            let right = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0.translation) })
            XCTAssertEqual(Set(game.questions.map(\.oddID)).count, game.questions.count)
            XCTAssertEqual(game.questions.count, min(10, count))
            for question in game.questions {
                XCTAssertEqual(question.tiles.count, 4)
                XCTAssertEqual(question.tiles.filter { right[$0.id] != $0.translation }.map(\.id), [question.oddID])
                XCTAssertFalse(question.tiles.contains { $0.id == question.owner.id })
                XCTAssertEqual(Set(question.tiles.map(\.translation)).count, 4)
            }
            let first = game.question.tiles.filter { $0.id != game.question.oddID }
            XCTAssertEqual(game.tap(first[0].id), false)
            XCTAssertNil(game.tap(first[0].id))
            XCTAssertEqual(game.tap(first[1].id), false)
            XCTAssertEqual(game.log, [.shown])
            XCTAssertNil(game.tap(game.question.oddID), "the question is over")
            game.next()
            while !game.isOver {
                XCTAssertEqual(game.tap(game.question.oddID), true)
                game.next()
            }
            XCTAssertEqual(game.atFirst, game.questions.count - 1)
        }
    }

    // MARK: Bingo

    func testBingo() throws {
        var random = SeededGenerator(seed: 2)
        XCTAssertNil(BingoGame(words: Array(words.prefix(15)), using: &random))
        var game = try XCTUnwrap(BingoGame(words: Array(words.prefix(16)), using: &random))
        XCTAssertEqual(BingoGame.lines.count, 10)
        let wrong = (0..<16).filter { $0 != game.place }
        XCTAssertEqual(game.tap(wrong[0]), .wrong)
        XCTAssertEqual(game.tap(wrong[0]), .none)
        XCTAssertEqual(game.tap(wrong[1]), .wrong)
        XCTAssertEqual(game.tap(wrong[2]), .callLost)
        game.nextCall()
        var lines = 0
        while let place = game.place {
            guard case .stamped(let done) = game.tap(place) else { return XCTFail() }
            lines += done.count
            XCTAssertEqual(game.tap(place), .none)
            XCTAssertTrue(game.nearPlaces.isDisjoint(with: game.stamped))
            game.nextCall()
        }
        XCTAssertTrue(game.isOver)
        XCTAssertEqual(game.answers.count, 16)
        XCTAssertEqual(game.atFirst, 15)
        XCTAssertEqual(lines, game.doneLines.count)
        XCTAssertEqual(game.stars, 3)
    }

    // MARK: Falling words

    func testFallingWords() throws {
        var random = SeededGenerator(seed: 3)
        var game = try XCTUnwrap(FallGame(words: GameWords(words), using: &random))
        let missed = game.drop.word.id
        let wrong = game.drop.options.map(\.id).filter { $0 != missed }
        XCTAssertEqual(game.drop.options.count, 4)
        XCTAssertEqual(game.tap(wrong[0]), .wrong)
        XCTAssertEqual(game.tap(wrong[0]), .none)
        XCTAssertEqual(game.tap(wrong[1]), .lost)
        XCTAssertEqual(game.hearts, 2)
        XCTAssertEqual(game.tap(missed), .none, "too late")
        var hasMended = false
        for _ in 0..<40 {
            game.next(using: &random)
            let isAgain = game.drop.isAgain
            guard case .caught(let mends) = game.tap(game.drop.word.id) else { return XCTFail() }
            if mends { XCTAssertTrue(isAgain); XCTAssertEqual(game.drop.word.id, missed); hasMended = true }
            game.land()
        }
        XCTAssertTrue(hasMended)
        XCTAssertEqual(game.hearts, 3)
        XCTAssertEqual(game.caught, 40)
        XCTAssertEqual(game.stars, 3)
        XCTAssertGreaterThanOrEqual(game.drop.seconds, 3)
        for _ in 0..<3 { game.next(using: &random); game.land() }
        XCTAssertTrue(game.isOver)
    }

    // MARK: Guess the word

    func testAlphabets() {
        let german = GuessAlphabet(language: "de", words: ["Straße", "Café"])
        XCTAssertEqual(german.key(for: "ß"), "ß")
        XCTAssertEqual(german.key(for: "Ä"), "ä")
        XCTAssertEqual(german.key(for: "é"), "e")
        XCTAssertEqual(german.shown("ß"), "ß")
        XCTAssertEqual(german.keys.count, 30)
        let spanish = GuessAlphabet(language: "es", words: ["niño"])
        XCTAssertEqual(spanish.key(for: "ñ"), "ñ")
        XCTAssertEqual(spanish.key(for: "ó"), "o")
        XCTAssertEqual(spanish.keys.firstIndex(of: "ñ"), spanish.keys.firstIndex(of: "n").map { $0 + 1 })
        let turkish = GuessAlphabet(language: "tr", words: ["ışık"])
        XCTAssertEqual(turkish.key(for: "I"), "ı")
        XCTAssertEqual(turkish.key(for: "İ"), "i")
        XCTAssertEqual(turkish.shown("i"), "İ")
        XCTAssertEqual(GuessAlphabet(language: "ru", words: ["ёж"]).keys.count, 33)
        XCTAssertTrue(GuessAlphabet(language: "ko", words: ["공항"]).isBank)
        XCTAssertTrue(GuessAlphabet(language: "ar", words: ["كتاب"]).isBank)
    }

    func testGuessing() throws {
        var random = SeededGenerator(seed: 4)
        let all = [word("ice-cream", "мороженое"), word("bridge", "мост"), word("the ticket", "билет")]
        var game = try XCTUnwrap(GuessGame(words: GameWords(all), using: &random))
        while !game.isOver {
            let puzzle = game.puzzle
            XCTAssertTrue(puzzle.letters.indices.allSatisfy { puzzle.letters[$0] != "-" || game.isOpen($0) })
            XCTAssertNotEqual(String(puzzle.letters), "the ticket", "the article is not asked for")
            XCTAssertEqual(game.guess("z"), .wrong)
            XCTAssertEqual(game.guess("Z"), .none, "tried before")
            XCTAssertEqual(game.guess("5"), .none)
            for key in puzzle.needed.sorted() { XCTAssertNotEqual(game.guess(key), .wrong) }
            XCTAssertTrue(game.isSolved)
            XCTAssertEqual(game.guess("q"), .none, "what is typed on does not count")
            game.next()
        }
        XCTAssertEqual(game.kept, 15)
        XCTAssertEqual(game.stars, 3)
    }

    func testAPetalOpensALetterAndTheLastOneStays() throws {
        var random = SeededGenerator(seed: 4)
        var game = try XCTUnwrap(GuessGame(words: GameWords(Array(words.prefix(6))), using: &random))
        for key in "zqxwj" { _ = game.guess(key) }
        while game.petals > 1, game.openLetter() != nil {}
        XCTAssertNil(game.openLetter())
        XCTAssertGreaterThanOrEqual(game.petals, 1)
    }

    func testKoreanSignsComeFromABank() throws {
        var random = SeededGenerator(seed: 6)
        let all = [("공항", "аэропорт"), ("학교", "школа"), ("기차", "поезд"), ("비행기", "самолёт"), ("시장", "рынок")].map { word($0.0, $0.1, language: "ko") }
        let game = try XCTUnwrap(GuessGame(words: GameWords(all), using: &random))
        for puzzle in game.puzzles {
            XCTAssertTrue(Set(puzzle.keys).isSuperset(of: puzzle.needed))
            XCTAssertLessThanOrEqual(puzzle.keys.count, GuessGame.bank)
            XCTAssertGreaterThan(puzzle.keys.count, puzzle.needed.count)
        }
    }

    // MARK: Word search

    func testSearchTakesOneWritingAndHelps() throws {
        for seed in 1...20 {
            var random = SeededGenerator(seed: UInt64(seed))
            let mixed = GameWords(Array(words.prefix(10)) + [word("дом", "house"), word("кот", "cat"), word("лес", "forest")])
            var game = try XCTUnwrap(SearchGame(words: mixed, isLarge: seed % 2 == 0, using: &random))
            XCTAssertEqual(Set(game.grid.hidden.compactMap { $0.letters.first.flatMap(WordSearchGrid.Script.init) }), [.latin])
            XCTAssertGreaterThanOrEqual(game.grid.hidden.count, 5)
            let first = try XCTUnwrap(game.help())
            _ = game.help(with: first.id)
            XCTAssertEqual(game.hints, [first.id: 2])
            for word in game.grid.hidden { XCTAssertNotNil(game.draw(word.places)) }
            XCTAssertTrue(game.isOver)
            XCTAssertEqual(game.stars, 2)
            XCTAssertNil(game.draw(first.places))
        }
    }

    // MARK: Common

    func testRecords() {
        func result(_ kind: GameKind, _ value: Double, size: Int = 6, extra: Double = 0, isAided: Bool = false) -> GameResult {
            GameResult(kind: kind, size: size, date: .now, value: value, extra: extra, stars: 1, isAided: isAided)
        }
        let pairs = [result(.pairs, 20.04), result(.pairs, 19.4), result(.pairs, 10, size: 12), result(.pairs, 5, isAided: true)]
        XCTAssertEqual(GameResult.record(of: .pairs, size: 6, in: pairs)?.value, 19.4)
        XCTAssertFalse(result(.pairs, 19.38).isBetter(than: pairs[1]), "the same tenth is the same record")
        XCTAssertTrue(result(.bingo, 14, extra: 3).isBetter(than: result(.bingo, 14, extra: 2)))
        XCTAssertNil(GameResult.record(of: .sprint, size: 0, in: pairs))
    }

    func testTheClockStands() {
        var clock = GameClock()
        let start = Date(timeIntervalSince1970: 0)
        clock.start(at: start)
        clock.stop(at: start + 5)
        clock.stop(at: start + 50)
        XCTAssertEqual(clock.elapsed(at: start + 60), 5)
        clock.start(at: start + 60)
        clock.add(2)
        XCTAssertEqual(clock.elapsed(at: start + 61), 8)
    }

    // MARK: Found in the review

    func testNeverFourOfAKindInARowAndAMissedWordKeepsItsDistance() throws {
        for seed in 1...20 {
            var random = SeededGenerator(seed: UInt64(seed))
            var game = try XCTUnwrap(SprintGame(words: GameWords(words), using: &random))
            var truths: [Bool] = [], ids: [UUID] = []
            for index in 0..<100 {
                truths.append(game.question.isRight)
                XCTAssertFalse(ids.suffix(min(8, words.count - 1)).contains(game.question.word.id))
                ids.append(game.question.word.id)
                _ = game.answer(index % 4 == 0 ? !game.question.isRight : game.question.isRight)
                game.next(using: &random)
            }
            for index in 0..<(truths.count - 3) { XCTAssertGreaterThan(Set(truths[index..<index + 4]).count, 1, "place \(index)") }
        }
    }

    func testACardThatWasNotSeenYetIsNoMistake() {
        var random = SeededGenerator(seed: 2)
        let four = Array(words.prefix(4))
        var game = MemoryGame(words: four, using: &random)
        func place(_ word: Int, _ isWord: Bool) -> Int { game.cards.firstIndex { $0.wordID == four[word].id && $0.isWord == isWord }! }
        _ = game.tap(place(0, true), at: 1)
        _ = game.tap(place(1, false), at: 1.2)
        // Closed again before its face was up.
        _ = game.tap(place(1, true), at: 1.25)
        _ = game.tap(place(2, true), at: 1.5)
        XCTAssertEqual(game.mistakes, 0)
        _ = game.tap(place(0, false), at: 3)
        _ = game.tap(place(2, false), at: 3.3)
        XCTAssertEqual(game.mistakes, 1, "the first word lay open long enough")
    }

    func testTwoWordsWithOneTranslationShowTheirFirstLetter() throws {
        var random = SeededGenerator(seed: 4)
        let all = [word("begin", "начать"), word("start", "начать"), word("bridge", "мост"), word("ticket", "билет")]
        var game = try XCTUnwrap(GuessGame(words: GameWords(all), using: &random))
        XCTAssertEqual(game.puzzles.count, 3, "never both of the same translation")
        while !game.isOver {
            let isShared = game.puzzle.word.translation == "начать"
            XCTAssertEqual(game.isOpen(0), isShared)
            XCTAssertEqual(game.petals, GuessGame.petals)
            for key in game.puzzle.needed.sorted() { _ = game.guess(key) }
            game.next()
        }
        XCTAssertTrue(game.helped.isEmpty)
        XCTAssertEqual(game.kept, 18)
    }

    func testEqualPointsAreNoRecord() {
        func result(_ kind: GameKind, _ value: Double) -> GameResult { GameResult(kind: kind, size: 0, date: .now, value: value, stars: 2) }
        XCTAssertFalse(result(.sprint, 20).isBetter(than: result(.sprint, 20)))
        XCTAssertTrue(result(.pairs, 20.04).looks(like: result(.pairs, 20.01)))
    }

    // MARK: The end of the time

    func testAnswersAroundTheEnd() throws {
        XCTAssertTrue(SprintGame.takesAnswer(at: 59.99, isSwipe: false))
        XCTAssertFalse(SprintGame.takesAnswer(at: 60, isSwipe: false))
        XCTAssertTrue(SprintGame.takesAnswer(at: 60.2, isSwipe: true), "the card was held when the minute ended")
        XCTAssertFalse(SprintGame.takesAnswer(at: 60.25, isSwipe: true))

        var random = SeededGenerator(seed: 3)
        var bingo = try XCTUnwrap(BingoGame(words: Array(words.prefix(16)), using: &random))
        XCTAssertTrue(bingo.takesTap(after: 12.1))
        XCTAssertFalse(bingo.takesTap(after: 12.2))
        for _ in 0..<8 { bingo.nextCall() }
        XCTAssertFalse(bingo.takesTap(after: 8.2), "the later calls are shorter")
    }

    /// Some keyboards underline what is typed until it is finished: a wrong letter counts all the same.
    @MainActor
    func testAnUnderlinedLetterCountsAtOnce() {
        let alphabet = GuessAlphabet(language: "en", words: ["ship"])
        var heard: [Character] = []
        let keyboard = PhoneKeyboard(language: "en", needed: Set("ship"), alphabet: alphabet, onLetter: { heard.append($0) }, onLack: { _ in })
        let coordinator = keyboard.makeCoordinator(), field = UITextField()
        for letter in ["q", "s", "x"] {
            field.setMarkedText(letter, selectedRange: NSRange(location: 1, length: 0))
            coordinator.changed(field)
            XCTAssertEqual(field.text, "")
        }
        XCTAssertEqual(heard, ["q", "s", "x"])
        // A Chinese sign is still being put together.
        heard = []
        let bank = PhoneKeyboard(language: "zh-Hans", needed: ["学"], alphabet: GuessAlphabet(language: "zh-Hans", words: ["学校"]), onLetter: { heard.append($0) }, onLack: { _ in })
        let maker = bank.makeCoordinator()
        field.setMarkedText("xu", selectedRange: NSRange(location: 2, length: 0))
        maker.changed(field)
        XCTAssertTrue(heard.isEmpty)
    }

    /// Armenian words in a stack with English ones, or in one whose language is another: every letter of the alphabet counts.
    func testLettersOfAWordInAnotherScriptCount() throws {
        for (language, seed) in [nil, "en", "ru", "hy"].flatMap({ language in (1...8).map { (language as String?, UInt64($0)) } }) {
            let latin = [word("ship", "корабль", language: language), word("bread", "хлеб", language: language), word("milk", "молоко", language: language)]
            let armenian = [word("կատու", "кошка", language: language), word("ջուր", "вода", language: language), word("ծով", "море", language: language)]
            var random = SeededGenerator(seed: seed)
            var game = try XCTUnwrap(GuessGame(words: GameWords(latin + armenian), using: &random))
            XCTAssertTrue(game.puzzles.contains { armenian.contains($0.word) })
            for puzzle in game.puzzles {
                defer { game.next() }
                guard armenian.contains(puzzle.word) else {
                    for letter in puzzle.needed { _ = game.guess(letter) }
                    continue
                }
                for letter in "էփձճժ" { XCTAssertEqual(game.guess(letter), .wrong, "\(letter) in \(game.puzzle.word.word), \(language ?? "no language")") }
                XCTAssertEqual(game.petals, 1)
                XCTAssertFalse(game.puzzle.alphabet.isBank)
                for letter in game.puzzle.needed { _ = game.guess(letter) }
                XCTAssertTrue(game.isWordOver)
            }
        }
    }

    /// The other way round: an English word in a stack whose language has another alphabet.
    func testAnEnglishWordGetsOnlyLatinKeys() {
        for language in ["hy", "ka", "ru", "uk", "el"] {
            let alphabet = GuessAlphabet(language: language, words: ["ship"])
            XCTAssertEqual(alphabet.keys.count, 26, language)
            XCTAssertNil(alphabet.key(for: "փ"), language)
        }
        XCTAssertTrue(GuessAlphabet(language: "de", words: ["ship"]).keys.contains("ä"))
    }

    /// Every alphabet: each of its letters has one key, is opened by it and by nothing else.
    func testEveryLetterOfEveryAlphabetHasItsKey() {
        let samples = [
            "en": "ship", "de": "Straße", "es": "niño", "fr": "garçon", "it": "città", "pt": "ação", "nl": "ijs", "pl": "żółw", "tr": "ışık", "id": "buku",
            "cs": "chléb", "sk": "ľad", "hu": "gyönyörű", "ro": "țară", "hr": "ljubav", "sq": "shtëpi", "lt": "ąžuolas", "lv": "ķēde", "is": "þorp",
            "vi": "đường", "ru": "ёжик", "uk": "їжак", "be": "ўзор", "bg": "къща", "sr": "љубав", "mk": "ѓавол", "kk": "қазақ", "el": "ψάρι", "hy": "ջուր", "ka": "წყალი"
        ]
        for (language, sample) in samples {
            let alphabet = GuessAlphabet(language: language, words: [sample])
            XCTAssertFalse(alphabet.isBank, language)
            XCTAssertEqual(Set(alphabet.keys).count, alphabet.keys.count, language)
            for key in alphabet.keys { XCTAssertEqual(alphabet.key(for: key), key, language + " " + String(key)) }
            for letter in GuessAlphabet.letters(of: sample) { XCTAssertNotNil(alphabet.key(for: letter), language + " " + String(letter)) }
        }
    }

    func testVietnameseTonesBelongToTheirLetter() {
        let alphabet = GuessAlphabet(language: "vi", words: ["cất"])
        for (letter, key) in ["ấ": "â", "ợ": "ơ", "ữ": "ư", "ằ": "ă", "ế": "ê", "á": "a", "ỹ": "y", "đ": "đ"] as [Character: Character] {
            XCTAssertEqual(alphabet.key(for: letter), key, String(letter))
        }
        XCTAssertTrue(alphabet.canGrow("d"), "dd is đ")
        XCTAssertFalse(alphabet.canGrow("b"))
        XCTAssertFalse(GuessAlphabet(language: "en", words: ["ship"]).canGrow("d"))
    }

    func testVowelMarksOfArabicAndHebrewAreNotAskedFor() {
        let arabic = GuessAlphabet(language: "ar", words: ["كِتَاب"])
        XCTAssertEqual(arabic.key(for: "كِ"), arabic.key(for: "ك"))
        XCTAssertFalse(arabic.canGrow("ك"))
        let hebrew = GuessAlphabet(language: "he", words: ["שָׁלוֹם"])
        XCTAssertEqual(hebrew.key(for: "שָׁ"), hebrew.key(for: "ש"))
    }

    /// A sign that the next tap can still change costs nothing until it is finished.
    @MainActor
    func testUnfinishedSignsOfThePhoneKeyboardWait() async throws {
        func typed(_ steps: [(text: String, adds: Bool)], language: String, words: [String]) async throws -> String {
            let alphabet = GuessAlphabet(language: language, words: words), field = UITextField()
            var taken = ""
            let keyboard = PhoneKeyboard(language: language, needed: [], alphabet: alphabet, onLetter: { taken.append($0) }, onLack: { _ in })
            let coordinator = keyboard.makeCoordinator()
            for step in steps {
                // What the keyboard of the system makes of the text that still stands there.
                field.text = step.adds ? (field.text ?? "") + step.text : step.text
                coordinator.changed(field)
            }
            let end = ContinuousClock.now + .seconds(4)
            while field.text?.isEmpty == false, .now < end { try await Task.sleep(for: .milliseconds(50)) }
            return taken
        }
        // Telex: the second "d" turns the first one into "đ".
        let vietnamese = try await typed([("d", false), ("đ", false)], language: "vi", words: ["đường"])
        XCTAssertEqual(vietnamese, "đ")
        let plain = try await typed([("d", false), ("b", true)], language: "vi", words: ["đường"])
        XCTAssertEqual(plain, "db")
        let hindi = try await typed([("क", false), ("ि", true), ("त", true), ("ा", true)], language: "hi", words: ["किताब"])
        XCTAssertEqual(hindi.map(String.init), ["कि", "ता"])
        let thai = try await typed([("น", false), ("้", true), ("ำ", true)], language: "th", words: ["น้ำ"])
        XCTAssertEqual(thai, "น้ำ")
        let korean = try await typed([("ㅎ", false), ("하", false), ("한", false)], language: "ko", words: ["한국"])
        XCTAssertEqual(korean, "한")
        let arabic = try await typed([("ك", false)], language: "ar", words: ["كتاب"])
        XCTAssertEqual(arabic, "ك")
    }

    /// The same sign, drawn as in the language of the word, whatever the language of the phone is.
    @MainActor
    func testSignsHaveTheShapeOfTheirLanguage() throws {
        func picture(_ language: String?) throws -> Data {
            let renderer = ImageRenderer(content: Text(verbatim: "直 骨 令 海").written(in: language).font(.system(size: 60)))
            renderer.scale = 2
            return try XCTUnwrap(renderer.uiImage?.pngData())
        }
        XCTAssertNotEqual(try picture("zh-Hans"), try picture("ja"))
        XCTAssertEqual(try picture("de"), try picture(nil), "other languages stay as they are")
    }

    /// "ու" is one letter: one place in the word, one key, one petal.
    func testArmenianUIsOneLetter() throws {
        XCTAssertEqual(GuessGame.letters(of: word("ջուր", "вода", language: "hy"))?.count, 3)
        XCTAssertEqual(GuessGame.letters(of: word("ՈՒՍԱՆՈՂ", "студент", language: "hy"))?.count, 6)
        XCTAssertNil(GuessGame.letters(of: word("դու", "ты", language: "hy")), "two letters are too few")
        let alphabet = GuessAlphabet(language: "hy", words: ["ջուր"])
        XCTAssertEqual(alphabet.keys.count, 39)
        XCTAssertEqual(alphabet.keys.map(alphabet.shown).filter { $0.count == 2 }, ["Ու"])
        XCTAssertFalse(alphabet.keys.contains("ւ"))
        XCTAssertTrue(GuessAlphabet(language: "hy", words: ["ջուր", "թիւ"]).keys.contains("ւ"), "alone in the old spelling")
        XCTAssertTrue(GuessAlphabet(language: "en", words: ["ship"]).keys.allSatisfy { !alphabet.isHalf($0) })
    }

    /// Typed with two characters on a keyboard. The first one alone is no mistake yet.
    func testArmenianUIsTypedWithTwoCharacters() throws {
        func game(_ asked: String) throws -> GuessGame {
            var random = SeededGenerator(seed: 1)
            let words = [word(asked, "один", language: "hy"), word("կատու", "кошка", language: "hy"), word("գիրք", "книга", language: "hy")]
            var game = try XCTUnwrap(GuessGame(words: GameWords(words), using: &random))
            while game.puzzle.word.word != asked {
                for letter in game.puzzle.needed { _ = game.guess(letter) }
                game.next()
            }
            return game
        }
        func type(_ text: String, in game: inout GuessGame) -> [GuessGame.Event] {
            text.flatMap { game.type($0) }.map { game.guess($0) }
        }
        // In the word: right, and nothing is lost on the way.
        var water = try game("ջուր")
        XCTAssertEqual(type("ո", in: &water), [])
        XCTAssertNotNil(water.held)
        XCTAssertEqual(type("ւ", in: &water), [.right])
        XCTAssertNil(water.held)
        XCTAssertEqual(water.petals, 6)
        XCTAssertEqual(type("ջր", in: &water), [.right, .solved])
        // Not in the word: one petal for one letter.
        var tree = try game("ծառ")
        XCTAssertEqual(type("ու", in: &tree), [.wrong])
        XCTAssertEqual(tree.petals, 5)
        XCTAssertEqual(type("ու", in: &tree).filter { $0 != .none }, [])
        // "ո" itself: it counts with the next letter or when the moment is over.
        XCTAssertEqual(type("ո", in: &tree), [])
        XCTAssertEqual(type("ծ", in: &tree), [.wrong, .right])
        XCTAssertEqual(tree.petals, 4)
        // A right "ո" opens at once, and "ւ" after it still means "ու".
        var sea = try game("որդի")
        XCTAssertEqual(type("ո", in: &sea), [.right])
        XCTAssertEqual(type("ւ", in: &sea), [.wrong])
        XCTAssertEqual(sea.petals, 5)
    }

    /// Letters without a key would be open from the start.
    func testAWordInTwoAlphabetsIsNotAsked() {
        XCTAssertNil(GuessGame.letters(of: word("WiFi-сеть", "wifi network", language: "ru")))
        XCTAssertNil(GuessGame.letters(of: word("Tシャツ", "T-shirt", language: "ja")))
        XCTAssertNotNil(GuessGame.letters(of: word("食べ物", "food", language: "ja")))
        XCTAssertNotNil(GuessGame.letters(of: word("naïve", "наивный", language: "en")))
    }

    func testAlphabetsWithoutCapitalsAndLettersFromAnotherKeyboard() {
        let georgian = GuessAlphabet(language: "ka", words: ["წყალი"])
        XCTAssertEqual(georgian.keys.count, 33)
        XCTAssertEqual(georgian.shown("წ"), "წ")
        let armenian = GuessAlphabet(language: "hy", words: ["Երևան"])
        XCTAssertEqual(armenian.keys.count, 39)
        XCTAssertEqual(Set(armenian.keys).count, 39)
        XCTAssertEqual(armenian.key(for: "Ե"), "ե")
        XCTAssertNil(armenian.key(for: "q"))
        let arabic = GuessAlphabet(language: "ar", words: ["كتاب"])
        XCTAssertNil(arabic.key(for: "q"))
        XCTAssertEqual(arabic.key(for: "ز"), "ز")
    }
}

import XCTest
@testable import flipabulary

final class GameWordsTests: XCTestCase {
    private func word(_ word: String, _ translation: String, stack: UUID, language: String = "en") -> PracticeWord {
        PracticeWord(id: UUID(), stackID: stack, word: word, translation: translation, wordLanguage: language, translationLanguage: "ru")
    }

    func testStacksGiveTheSameNumberAsFarAsTheyGo() {
        let big = UUID(), middle = UUID(), small = UUID()
        let all = (0..<100).map { word("big\($0)", "а\($0)", stack: big) } + (0..<20).map { word("mid\($0)", "б\($0)", stack: middle) }
            + (0..<2).map { word("small\($0)", "в\($0)", stack: small) }
        let words = GameWords(all)
        for seed in 1...20 {
            var generator = SeededGenerator(seed: UInt64(seed))
            let picked = words.pick(10, using: &generator)
            let counts = Dictionary(grouping: picked, by: \.stackID).mapValues(\.count)
            XCTAssertEqual(picked.count, 10)
            XCTAssertEqual(counts[small], 2)
            XCTAssertEqual(counts[big], 4)
            XCTAssertEqual(counts[middle], 4)
        }
    }

    func testOtherWordsAreNewOnesWhileThereAreAny() {
        let stack = UUID()
        let words = GameWords((0..<10).map { word("w\($0)", "п\($0)", stack: stack) })
        var generator = SeededGenerator(seed: 3)
        let first = words.pick(6, using: &generator)
        let second = words.pick(6, after: Set(first.map(\.id)), using: &generator)
        XCTAssertEqual(Set(second.map(\.id)).subtracting(first.map(\.id)).count, 4)
        XCTAssertEqual(second.count, 6)
    }

    /// "dog" is saved as "собака" and once more as "гончая", so "hound" cannot lie beside it.
    func testNoTwoWordsOfABoardCanBeMixedUp() {
        let one = UUID(), two = UUID()
        let all = [
            word("dog", "собака", stack: one), word("dog", "гончая", stack: two), word("hound", "гончая", stack: one),
            word("the Dog", "пёс", stack: two), word("cat", "кошка, кот", stack: one), word("tomcat", "кот", stack: two),
        ]
        let words = GameWords(all)
        XCTAssertTrue(words.collide(all[0].id, all[2].id))
        XCTAssertTrue(words.collide(all[4].id, all[5].id))
        XCTAssertFalse(words.collide(all[0].id, all[4].id))
        for seed in 1...50 {
            var generator = SeededGenerator(seed: UInt64(seed))
            let picked = words.pick(6, using: &generator)
            for first in picked { for second in picked where first.id != second.id { XCTAssertFalse(words.collide(first.id, second.id)) } }
        }
    }

    /// "car / automobile" is not played with, and still "автомобиль" is right for "car".
    func testAWordAmongSeveralOnACardThatIsNotPlayed() {
        let stack = UUID(), car = word("car", "машина", stack: stack)
        let words = GameWords(
            [car, word("vehicle", "автомобиль", stack: stack), word("cat", "кошка", stack: stack)], knowing: [word("car / automobile", "автомобиль", stack: UUID())]
        )
        for seed in 1...50 {
            var generator = SeededGenerator(seed: UInt64(seed))
            XCTAssertEqual(words.wrongTranslation(for: car, using: &generator)?.translation, "кошка")
        }
    }

    /// Letters that would give the wrong one away, also where the languages are not known.
    func testArabicDoesNotStandAmongThai() {
        func plain(_ word: String, _ translation: String) -> PracticeWord {
            PracticeWord(id: UUID(), stackID: UUID(), word: word, translation: translation, wordLanguage: nil, translationLanguage: nil)
        }
        let cat = plain("cat", "แมว"), words = GameWords([cat, plain("dog", "كلب"), plain("house", "บ้าน"), plain("tree", "дерево")])
        for seed in 1...50 {
            var generator = SeededGenerator(seed: UInt64(seed))
            XCTAssertEqual(words.wrongTranslation(for: cat, using: &generator)?.translation, "บ้าน")
        }
    }

    func testAWrongTranslationIsNeverRightOnAnotherCard() {
        let one = UUID(), two = UUID()
        let dog = word("dog", "собака", stack: one)
        let words = GameWords([dog, word("dog", "гончая", stack: two), word("hound", "гончая", stack: one), word("cat", "кошка", stack: one)])
        for seed in 1...50 {
            var generator = SeededGenerator(seed: UInt64(seed))
            XCTAssertEqual(words.wrongTranslation(for: dog, using: &generator)?.translation, "кошка")
        }
        var generator = SeededGenerator(seed: 1)
        XCTAssertNil(GameWords([dog]).wrongTranslation(for: dog, using: &generator))
    }

    func testTenThousandWordsAreReadyInAMoment() {
        let stacks = (0..<5).map { _ in UUID() }
        let all = (0..<10_000).map { word("word number \($0)", "перевод \($0)", stack: stacks[$0 % 5]) }
        let start = Date()
        let words = GameWords(all)
        var generator = SeededGenerator(seed: 1)
        XCTAssertEqual(words.pick(10, using: &generator).count, 10)
        XCTAssertLessThan(Date().timeIntervalSince(start), 6)
        print("GAMEWORDS", Date().timeIntervalSince(start))
    }
}

final class WordSearchGridTests: XCTestCase {
    private func word(_ text: String, _ language: String? = "en") -> PracticeWord {
        PracticeWord(id: UUID(), stackID: UUID(), word: text, translation: "t " + text, wordLanguage: language, translationLanguage: "ru")
    }

    private func laid(_ text: String, _ language: String? = "en") -> String? { WordSearchGrid.letters(of: word(text, language)).map { String($0) } }

    func testWhichWordsGoIntoAGrid() {
        XCTAssertEqual(laid("luggage"), "LUGGAGE")
        XCTAssertEqual(laid("the bridge"), "BRIDGE")
        XCTAssertEqual(laid("der Hund", "de"), "HUND")
        XCTAssertEqual(laid("l'été", "fr"), "ÉTÉ")
        XCTAssertEqual(laid("Straße", "de"), "STRAßE")
        XCTAssertEqual(laid("ılık", "tr"), "ILIK")
        XCTAssertEqual(laid("iyi", "tr"), "İYİ")
        XCTAssertEqual(laid("ёлка", "ru"), "ЁЛКА")
        XCTAssertEqual(laid("լուր", "hy"), "ԼՈՒՐ")
        XCTAssertEqual(laid("映画", "ja"), "映画")
        XCTAssertEqual(laid("bank (river)"), "BANK")
        for (text, language) in [("give up", "en"), ("extraordinary", "en"), ("to", "en"), ("مرحبا", "ar"), ("नमस्ते", "hi"), ("שלום", "he"),
                                 ("สวัสดี", "th"), ("7up", "en"), ("e-mail", "en"), ("食べる", "ja")] {
            XCTAssertNil(laid(text, language), text)
        }
    }

    func testEveryWordLiesWhereTheGridSaysAndIsFoundFromBothEnds() throws {
        let words = ["luggage", "ticket", "bridge", "delay", "tip", "map"].map { word($0) }
        var directions: Set<String> = []
        for seed in 1...60 {
            var generator = SeededGenerator(seed: UInt64(seed))
            let grid = try XCTUnwrap(WordSearchGrid(words: words, size: 9, using: &generator))
            XCTAssertEqual(grid.letters.count, 81)
            XCTAssertEqual(Set(grid.hidden.map(\.id)), Set(words.map(\.id)))
            for hidden in grid.hidden {
                XCTAssertEqual(hidden.places.map { grid[$0] }, hidden.letters)
                let first = hidden.places[0], last = hidden.places[hidden.places.count - 1]
                XCTAssertEqual(grid.line(from: first, to: last), hidden.places)
                XCTAssertEqual(grid.word(along: hidden.places), hidden.id)
                XCTAssertEqual(grid.word(along: hidden.places.reversed()), hidden.id)
                XCTAssertNil(grid.word(along: hidden.places, notIn: [hidden.id]))
                XCTAssertNil(grid.word(along: Array(hidden.places.dropLast())))
                directions.insert("\((last.row - first.row).signum()) \((last.column - first.column).signum())")
            }
        }
        XCTAssertEqual(directions, ["0 1", "1 0", "1 1", "-1 1"])
    }

    func testTheLineFollowsTheFinger() throws {
        var generator = SeededGenerator(seed: 5)
        let grid = try XCTUnwrap(WordSearchGrid(words: [word("bridge")], size: 7, using: &generator))
        let start = WordSearchGrid.Place(row: 3, column: 3)
        XCTAssertEqual(grid.line(from: start, down: 0.2, right: 2.1).map(\.column), [3, 4, 5])
        XCTAssertEqual(grid.line(from: start, down: 2, right: 1.7).last, .init(row: 5, column: 5))
        XCTAssertEqual(grid.line(from: start, down: -9, right: 0.5).last, .init(row: 0, column: 3), "it ends at the edge")
        XCTAssertEqual(grid.line(from: start, down: 0.1, right: 0.2), [start])
        XCTAssertNil(grid.line(from: start, to: .init(row: 4, column: 5)))
    }

    func testWordsThatDoNotGoInAreSaid() {
        var generator = SeededGenerator(seed: 5)
        XCTAssertNil(WordSearchGrid(words: [word("extraordinary")], size: 9, using: &generator))
        XCTAssertNil(WordSearchGrid(words: [word("luggage")], size: 5, using: &generator))
        XCTAssertNotNil(WordSearchGrid(words: [word("映画", "ja"), word("学校", "ja")], size: 5, using: &generator))
    }

    /// Eight words of nine letters, the hardest case the game asks for.
    func testLongWordsFindAPlace() {
        let words = ["adventure", "breakfast", "chocolate", "dangerous", "education", "furniture"].map { word($0) }
        for seed in 1...40 {
            var generator = SeededGenerator(seed: UInt64(seed))
            XCTAssertNotNil(WordSearchGrid(words: words, size: 9, using: &generator), "\(seed)")
        }
    }
}

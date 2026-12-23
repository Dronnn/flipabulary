import XCTest
@testable import flipabulary

final class LetterBoardTests: XCTestCase {
    /// Tiles: 0 n, 1 a, 2 c, 3 x, 4 a, 5 l for "canal" with n a c x a l.
    private var board = LetterBoard(PracticeLetters(answer: Array("canal"), tiles: Array("nacxal")))

    func testTapFillsTheFirstFreePlaceAndTakesBack() {
        board.tap(2); board.tap(1); board.tap(0)
        XCTAssertEqual(board.places, [2, 1, 0, nil, nil])
        board.tap(1)
        XCTAssertEqual(board.places, [2, nil, 0, nil, nil])
        board.tap(4)
        XCTAssertEqual(board.places, [2, 4, 0, nil, nil], "the gap is filled first")
        XCTAssertEqual(board.text, "can")
        XCTAssertFalse(board.isFull)
        board.tap(1); board.tap(5)
        XCTAssertTrue(board.isFull)
        XCTAssertTrue(board.isRight, "either a is right")
        board.tap(3)
        XCTAssertNil(board.place(of: 3), "no place left")
    }

    func testDrop() {
        board.move(5, to: 4)
        XCTAssertEqual(board.places, [nil, nil, nil, nil, 5])
        board.move(5, to: 0)
        XCTAssertEqual(board.places, [5, nil, nil, nil, nil], "to an empty place")
        board.move(2, to: 1)
        board.move(5, to: 1)
        XCTAssertEqual(board.places, [2, 5, nil, nil, nil], "two letters change places")
        board.move(1, to: 1)
        XCTAssertEqual(board.places, [2, 1, nil, nil, nil], "from the tray: the old one goes back")
        XCTAssertNil(board.place(of: 5))
        board.move(1, to: 1)
        board.move(3, to: nil)
        XCTAssertEqual(board.places, [2, 1, nil, nil, nil])
        board.move(1, to: nil)
        XCTAssertEqual(board.places, [2, nil, nil, nil, nil])
    }

    func testHintsSolveTheWordFromAnywhere() {
        board.tap(3); board.tap(1)
        XCTAssertFalse(board.isRight(at: 0))
        XCTAssertTrue(board.isRight(at: 1))
        for step in 1...5 {
            if board.isRight { break }
            board.hint()
            XCTAssertGreaterThanOrEqual(board.answer.indices.filter(board.isRight(at:)).count, step)
        }
        XCTAssertTrue(board.isRight)
        let done = board
        board.hint()
        XCTAssertEqual(board, done)
        // All letters placed in the wrong order.
        var wrong = LetterBoard(PracticeLetters(answer: Array("ab"), tiles: Array("ab")))
        wrong.tap(1); wrong.tap(0)
        wrong.hint()
        XCTAssertTrue(wrong.isRight)
    }

    func testMixedLettersOnlyChangePlaces() {
        var board = LetterBoard(PracticeLetters(answer: Array("noon"), tiles: Array("onno")), isFilled: true)
        XCTAssertTrue(board.isFull)
        board.move(0, to: board.place(of: 1))
        XCTAssertEqual(board.places, [1, 0, 2, 3])
        XCTAssertFalse(board.isRight)
        board.hint()
        XCTAssertTrue(board.isFull)
        XCTAssertTrue(board.isRight)
    }

    func testSentenceBoard() {
        // 0 is, 1 he, 2 what, 3 He, 4 is
        var board = SentenceBoard(PracticeSentence(answer: ["He", "is", "what", "he", "is"], tiles: ["is", "he", "what", "He", "is"], translation: ""))
        board.tap(3); board.tap(2); board.tap(4)
        XCTAssertEqual(board.text, "He what is")
        board.move(4, to: 1)
        XCTAssertEqual(board.text, "He is what")
        board.tap(1); board.tap(0)
        XCTAssertTrue(board.isFull)
        XCTAssertTrue(board.isRight, "either \"is\" is right")
        board.move(2, to: nil)
        XCTAssertEqual(board.text, "He is he is")
        XCTAssertFalse(board.isFull)
        XCTAssertFalse(board.isRight(at: 2))
        for _ in 0..<5 where !board.isRight { board.hint() }
        XCTAssertTrue(board.isRight)
        let done = board
        board.hint()
        XCTAssertEqual(board, done)
        board.tap(3)
        XCTAssertEqual(board.placed.count, 4)
    }

    /// The hint must never fill the last gap while another letter is wrong: a full board is judged at once.
    func testHintsNeverEndTheWordAsAMistake() {
        for wrongTile in [1, 2] {
            var board = LetterBoard(PracticeLetters(answer: Array("cat"), tiles: Array("cat")))
            board.move(wrongTile, to: wrongTile == 1 ? 2 : 1)
            for _ in 0..<5 where !board.isFull { board.hint() }
            XCTAssertTrue(board.isRight)
        }
    }

    func testSignsAndSpacesGoToTheirPlacesAndLettersStay() {
        for isFilled in [false, true] {
            var board = LetterBoard(PracticeLetters(answer: Array("ab (c)."), tiles: Array(".c) (ba")), isFilled: isFilled)
            XCTAssertTrue(board.hasOpenSigns)
            board.placeSigns()
            XCTAssertFalse(board.hasOpenSigns)
            for place in [2, 3, 5, 6] { XCTAssertTrue(board.isRight(at: place)) }
            XCTAssertEqual(board.filledCount, isFilled ? 7 : 4)
            XCTAssertEqual(board.isFull, isFilled)
        }
        XCTAssertFalse(board.hasOpenSigns, "a word of letters has none")
    }
}

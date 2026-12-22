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
}

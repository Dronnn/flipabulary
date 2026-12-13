import XCTest
@testable import flipabulary

final class SwipeAxisLockTests: XCTestCase {
    func testReversingThroughCentreKeepsTrackingHorizontally() {
        var lock = SwipeAxisLock()
        XCTAssertTrue(lock.tracksHorizontal(CGSize(width: -80, height: 24)))
        XCTAssertTrue(lock.tracksHorizontal(CGSize(width: -12, height: 24)))
        XCTAssertTrue(lock.tracksHorizontal(CGSize(width: 0, height: 24)))
        XCTAssertTrue(lock.tracksHorizontal(CGSize(width: 12, height: 24)))
        XCTAssertEqual(lock.axis, .horizontal)
    }

    func testVerticalStartStaysVertical() {
        var lock = SwipeAxisLock()
        XCTAssertFalse(lock.tracksHorizontal(CGSize(width: 8, height: 30)))
        XCTAssertFalse(lock.tracksHorizontal(CGSize(width: 90, height: 4)))
        XCTAssertEqual(lock.axis, .vertical)
    }

    func testResetAllowsANewAxisForTheNextGesture() {
        var lock = SwipeAxisLock()
        XCTAssertFalse(lock.tracksHorizontal(CGSize(width: 4, height: 20)))
        lock.reset()
        XCTAssertTrue(lock.tracksHorizontal(CGSize(width: 20, height: 4)))
    }

    func testInitialFingerJitterDoesNotLockTheWrongAxis() {
        var lock = SwipeAxisLock()
        XCTAssertFalse(lock.tracksHorizontal(CGSize(width: 2, height: 5)))
        XCTAssertNil(lock.axis)
        XCTAssertTrue(lock.tracksHorizontal(CGSize(width: 60, height: 10)))
        XCTAssertEqual(lock.axis, .horizontal)
    }

    func testZeroTranslationDoesNotLockTheAxis() {
        var lock = SwipeAxisLock()
        XCTAssertFalse(lock.tracksHorizontal(.zero))
        XCTAssertNil(lock.axis)
    }

    private func grade(_ width: CGFloat, predicted: CGFloat, height: CGFloat = 0) -> ReviewGrade? {
        SwipeAxisLock.grade(translation: CGSize(width: width, height: height), predictedWidth: predicted, threshold: 100)
    }

    func testSwipePastTheThresholdAnswers() {
        XCTAssertEqual(grade(120, predicted: 130), .good)
        XCTAssertEqual(grade(-120, predicted: -130), .again)
    }

    func testShortFlickAnswersByItsDirection() {
        XCTAssertEqual(grade(40, predicted: 300), .good)
        XCTAssertEqual(grade(-40, predicted: -300), .again)
        XCTAssertNil(grade(40, predicted: 60))
    }

    func testPullingTheCardBackNeverRecordsTheOppositeAnswer() {
        XCTAssertNil(grade(150, predicted: -400))
        XCTAssertNil(grade(-150, predicted: 400))
    }

    func testEditingTheExistingWordKeepsTextTypedForIt() {
        var existing = CardDraft()
        existing.word = "house"
        existing.translation = "дом"
        existing.sourceExample = "My house."
        existing.tagNames = ["a1"]
        var typed = existing
        typed.sourceExample = "A big house."
        typed.phonetic = "haʊs"
        typed.tagNames = ["A1", "home"]
        let result = existing.filled(from: typed)
        XCTAssertEqual(result.sourceExample, "My house.\nA big house.")
        XCTAssertEqual(result.phonetic, "haʊs")
        XCTAssertEqual(result.tagNames, ["a1", "home"])
    }
}

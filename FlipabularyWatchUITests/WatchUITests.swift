import XCTest

final class WatchUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() { continueAfterFailure = false }

    private func launch(_ arguments: String...) {
        app.launchArguments = ["-WatchDemo", "-AppleLanguages", "(en)"] + arguments
        app.launch()
    }

    private var card: XCUIElement { app.buttons["cards.card"] }

    private func expect(_ element: XCUIElement, says text: String, line: UInt = #line) {
        let says = expectation(for: NSPredicate(format: "label == %@", text), evaluatedWith: element)
        XCTAssertEqual(XCTWaiter.wait(for: [says], timeout: 5), .completed, "\(element.label), expected \(text)", line: line)
    }

    func testCardTurnsAndGoesOnAndBack() {
        launch()
        expect(card, says: "die Verabredung")
        card.tap()
        expect(card, says: "die Verabredung, встреча, [fɛɐ̯ˈʔapʁeːdʊŋ], Ich habe heute eine Verabredung.")
        card.tap()
        expect(card, says: "die Verabredung")
        card.tap()
        card.swipeLeft()
        // The next word shows its front.
        expect(card, says: "der Schlüssel")
        card.swipeRight()
        expect(card, says: "die Verabredung")
        // There is nothing before the first word.
        card.swipeRight()
        expect(card, says: "die Verabredung")
    }

    func testListOpensOneTranslationAllOfThemAndLeadsToTheWord() {
        launch()
        app.buttons["cards.list"].tap()
        let row = app.buttons.matching(identifier: "list.row").element(boundBy: 0)
        expect(row, says: "die Verabredung")
        row.tap()
        expect(row, says: "die Verabredung, встреча")
        app.buttons["list.eye"].tap()
        expect(app.buttons.matching(identifier: "list.row").element(boundBy: 1), says: "der Schlüssel, ключ")
        app.swipeUp()
        app.buttons["list.cards"].tap()
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertNotEqual(card.label, "die Verabredung")
    }

    func testChoiceShowsOnlyTheChosenWords() {
        launch()
        app.buttons["cards.choice"].tap()
        let stack = app.buttons["Английский, 2"]
        XCTAssertTrue(stack.waitForExistence(timeout: 5), app.debugDescription)
        stack.tap()
        app.navigationBars.buttons.firstMatch.tap()
        expect(card, says: "to look forward to something")
        XCTAssertTrue(app.buttons["cards.choice"].label.contains("1/2"))
    }

    /// A turned card that is swiped away stays away: it does not turn back in sight.
    func testATurnedCardLeavesInBothDirections() {
        let app = XCUIApplication()
        app.launchArguments = ["-WatchDemo"]
        app.launch()
        let card = app.descendants(matching: .any)["cards.card"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 20))
        for swipe in [card.swipeLeft(velocity:), card.swipeLeft(velocity:), card.swipeRight(velocity:)] {
            card.tap()
            Thread.sleep(forTimeInterval: 1.2)
            let back = card.label
            swipe(.default)
            Thread.sleep(forTimeInterval: 1.2)
            XCTAssertFalse(card.label.contains(", "), "the next card shows its front: \(card.label)")
            XCTAssertFalse(back.hasPrefix(card.label + ","), "it is another card")
        }
    }

    /// Swiped away while it is still turning.
    func testACardLeavesWhileItTurns() {
        let app = XCUIApplication()
        app.launchArguments = ["-WatchDemo"]
        app.launch()
        let card = app.descendants(matching: .any)["cards.card"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 20))
        let middle = card.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)), side = card.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
        for speed in [XCUIGestureVelocity.fast, .slow, .default] {
            middle.tap()
            middle.press(forDuration: 0, thenDragTo: side, withVelocity: speed, thenHoldForDuration: 0)
            Thread.sleep(forTimeInterval: 1.5)
            XCTAssertFalse(card.label.contains(", "), "the next card shows its front: \(card.label)")
        }
    }
}

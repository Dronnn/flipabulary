import XCTest

/// Whole flows, one test per flow.
final class FindingsUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(reset: Bool = true, demo: Bool = true, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestInMemory", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + extra
        if demo { app.launchArguments.append("-UITestDemoData") }
        if reset { app.launchArguments.append("-UITestResetPreferences") }
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        return app
    }

    @MainActor
    private func toast(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    @MainActor
    func testTheLastAnswerCanBeTakenBack() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["words.review"].waitForExistence(timeout: 5))
        app.buttons["words.review"].tap()
        let card = app.descendants(matching: .any)["review.card"].firstMatch
        XCTAssertTrue(app.buttons["review.reveal"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["review.undo"].exists, "nothing to take back yet")
        app.buttons["review.reveal"].tap()
        let answered = card.label
        app.buttons["review.again"].tap()

        XCTAssertTrue(app.buttons["review.undo"].waitForExistence(timeout: 3))
        app.buttons["review.undo"].tap()
        if app.buttons["review.reveal"].waitForExistence(timeout: 2) { app.buttons["review.reveal"].tap() }
        XCTAssertTrue(app.buttons["review.good"].waitForExistence(timeout: 3))
        XCTAssertEqual(card.label, answered)
        XCTAssertFalse(app.buttons["review.undo"].exists, "one step back only")
    }

    /// Words are left for today: the next review is one tap away.
    @MainActor
    func testAReviewGoesOnFromItsSummary() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["words.review"].waitForExistence(timeout: 5))
        app.buttons["words.review"].tap()
        XCTAssertTrue(app.buttons["review.reveal"].waitForExistence(timeout: 5))
        app.buttons["review.reveal"].tap()
        app.buttons["review.good"].tap()
        XCTAssertTrue(app.buttons["review.reveal"].waitForExistence(timeout: 5))
        app.buttons["review.end"].tap()
        XCTAssertTrue(app.buttons["End session"].firstMatch.waitForExistence(timeout: 3))
        app.buttons["End session"].firstMatch.tap()
        let next = app.buttons["review.continue"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "review-continue"
        shot.lifetime = .keepAlways
        add(shot)
        next.tap()
        XCTAssertTrue(app.buttons["review.reveal"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["review.undo"].exists, "a review of its own")
    }

    @MainActor
    func testAWordHeldInTheListLeavesTheUnfinishedReviewAlone() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["words.review"].waitForExistence(timeout: 5))
        app.buttons["words.review"].tap()
        XCTAssertTrue(app.buttons["review.reveal"].waitForExistence(timeout: 5))
        // A widget brings the list back in the middle of the review.
        XCUIDevice.shared.system.open(URL(string: "flipabulary://words")!)
        XCTAssertTrue(app.buttons["words.review.resume"].waitForExistence(timeout: 8))

        app.staticTexts["ubiquitous"].firstMatch.press(forDuration: 0.8)
        XCTAssertTrue(app.buttons["review.reveal"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["review.early"].exists, "the word is not due yet, and the screen says so")
        app.buttons["review.reveal"].tap()
        app.buttons["review.good"].tap()
        XCTAssertTrue(app.buttons["review.done"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["review.undo"].exists, "also from the summary")
        app.buttons["review.done"].tap()
        XCTAssertTrue(app.buttons["words.review.resume"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testTypedTextComesBackAfterTheAppWasClosed() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["words.add"].waitForExistence(timeout: 5))
        app.buttons["words.add"].tap()
        let word = app.textFields["card.word"]
        XCTAssertTrue(word.waitForExistence(timeout: 3))
        word.tap()
        word.typeText("sunrise")
        Thread.sleep(forTimeInterval: 1.5)
        app.terminate()

        let next = XCUIApplication()
        next.launchArguments = ["-UITestInMemory", "-UITestDemoData", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        next.launch()
        XCTAssertTrue(next.textFields["card.word"].waitForExistence(timeout: 10))
        XCTAssertEqual(next.textFields["card.word"].value as? String, "sunrise")
        XCTAssertTrue(toast(next, "Your unsaved text is back.").exists)
        next.buttons["card.close"].tap()
        let discard = next.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Discard'")).firstMatch
        XCTAssertTrue(discard.waitForExistence(timeout: 3))
        discard.tap()
        XCTAssertTrue(next.textFields["card.word"].waitForNonExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        next.terminate()
        next.launch()
        XCTAssertTrue(next.buttons["words.more"].waitForExistence(timeout: 10))
        XCTAssertFalse(next.textFields["card.word"].waitForExistence(timeout: 2), "discarded text stays away")
    }

    @MainActor
    func testALinkWaitsForTheOpenWord() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["words.add"].waitForExistence(timeout: 5))
        app.buttons["words.add"].tap()
        let word = app.textFields["card.word"]
        XCTAssertTrue(word.waitForExistence(timeout: 3))
        word.tap()
        word.typeText("sunrise")
        XCUIDevice.shared.system.open(URL(string: "flipabulary://reminders")!)
        XCTAssertTrue(toast(app, "Save or close this word first.").waitForExistence(timeout: 5))
        XCTAssertEqual(word.value as? String, "sunrise")
        app.buttons["card.close"].tap()
        let discard = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Discard'")).firstMatch
        XCTAssertTrue(discard.waitForExistence(timeout: 3))
        discard.tap()
        XCTAssertTrue(app.navigationBars["Reminders"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testTheRulesSayWhoseTheyAre() throws {
        let app = launch(extra: ["-DebugRoute", "rules"])
        XCTAssertTrue(app.navigationBars["Learning rules"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["rules.stack"].firstMatch.exists)
    }

    @MainActor
    func testTheFullyLearnedMarkCanBeTakenOffWithoutLosingProgress() throws {
        let app = launch()
        XCTAssertTrue(app.staticTexts["mitigate"].waitForExistence(timeout: 5))
        app.staticTexts["mitigate"].firstMatch.tap()
        XCTAssertTrue(app.textFields["card.word"].waitForExistence(timeout: 3))
        let mark = app.buttons["card.markMastered"]
        for _ in 0..<6 where !mark.isHittable { app.swipeUp() }
        mark.tap()
        XCTAssertTrue(toast(app, "Word marked as fully learned.").waitForExistence(timeout: 3), "seen on the open screen")
        mark.tap()
        XCTAssertTrue(toast(app, "The mark is removed. Progress is back.").waitForExistence(timeout: 5))
    }
}

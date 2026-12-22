import XCTest

/// The learner's own recording, with a microphone that is only played.
final class WordSoundUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    private func launch(_ access: String, _ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestInMemory", "-UITestResetPreferences", "-UITestDemoData", "-DebugSound", access] + extra
        app.launch()
        return app
    }

    @MainActor
    private func openWord(_ app: XCUIApplication) {
        XCTAssertTrue(app.staticTexts["ephemeral"].waitForExistence(timeout: 8))
        app.staticTexts["ephemeral"].tap()
        XCTAssertTrue(app.textFields["card.word"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func shot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testRecordingAWordAndHearingItOnTheCard() throws {
        let app = launch("ask")
        openWord(app)
        shot(app, "sound-1-none")
        app.buttons["card.sound.record"].tap()
        let next = app.buttons["microphone.explain.continue"]
        XCTAssertTrue(next.waitForExistence(timeout: 3))
        sleep(1)
        shot(app, "sound-2-permission")
        next.tap()
        XCTAssertTrue(next.waitForNonExistence(timeout: 3))
        XCTAssertFalse(app.buttons["card.sound.stop"].exists, "it starts only with a new tap")
        app.buttons["card.sound.record"].tap()
        XCTAssertTrue(app.staticTexts["card.sound.time"].waitForExistence(timeout: 3))
        sleep(4)
        shot(app, "sound-3-recording")
        app.buttons["card.sound.stop"].tap()
        XCTAssertTrue(app.buttons["card.sound.play"].waitForExistence(timeout: 3))
        shot(app, "sound-4-recorded")
        app.buttons["card.sound.play"].tap()
        XCTAssertEqual(app.buttons["card.sound.play"].label, "Stop")
        app.buttons["card.sound.menu"].tap()
        XCTAssertTrue(app.buttons["Record again"].waitForExistence(timeout: 3))
        sleep(1)
        shot(app, "sound-5-menu")
        app.buttons["Record again"].tap()
        XCTAssertTrue(app.buttons["card.sound.stop"].waitForExistence(timeout: 3))
        sleep(1)
        // The review takes the running recording along.
        app.buttons["card.review"].tap()
        let card = app.descendants(matching: .any)["review.card"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        sleep(1)
        shot(app, "sound-6-front")
        // The button never turns the card over.
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: 0, dy: 68)).tap()
        shot(app, "sound-7-front-playing")
        XCTAssertTrue(app.buttons["review.reveal"].exists)
        app.buttons["review.reveal"].tap()
        XCTAssertTrue(app.buttons["review.good"].waitForExistence(timeout: 3))
        sleep(1)
        shot(app, "sound-8-back")
    }

    @MainActor
    func testClosingWithoutSavingThrowsTheRecordingAway() throws {
        let app = launch("granted")
        openWord(app)
        app.buttons["card.sound.record"].tap()
        XCTAssertTrue(app.buttons["card.sound.stop"].waitForExistence(timeout: 3))
        sleep(1)
        app.buttons["card.sound.stop"].tap()
        XCTAssertTrue(app.buttons["card.sound.play"].waitForExistence(timeout: 3))
        app.buttons["card.close"].tap()
        XCTAssertTrue(app.buttons["Discard draft"].waitForExistence(timeout: 3))
        app.buttons["Discard draft"].tap()
        XCTAssertTrue(app.textFields["card.word"].waitForNonExistence(timeout: 5))
        openWord(app)
        XCTAssertTrue(app.buttons["card.sound.record"].exists)
    }

    @MainActor
    func testKeepEditingKeepsTheRunningRecording() throws {
        let app = launch("granted")
        openWord(app)
        app.buttons["card.sound.record"].tap()
        XCTAssertTrue(app.buttons["card.sound.stop"].waitForExistence(timeout: 3))
        sleep(1)
        app.buttons["card.close"].tap()
        XCTAssertTrue(app.buttons["Discard draft"].waitForExistence(timeout: 3))
        if app.buttons["Keep editing"].exists {
            app.buttons["Keep editing"].tap()
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
        }
        XCTAssertTrue(app.buttons["card.sound.play"].waitForExistence(timeout: 3))
    }

    @MainActor
    func testWithoutTheMicrophoneTheWayToTheSettingsIsShown() throws {
        let app = launch("denied", ["-DebugDark"])
        openWord(app)
        XCTAssertTrue(app.buttons["card.sound.settings"].exists)
        XCTAssertTrue(app.buttons["card.sound.denied"].exists)
        shot(app, "sound-9-denied")
    }
}

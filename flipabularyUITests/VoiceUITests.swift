import XCTest

/// The voice of the phone: in the word, on the card and in the settings.
final class VoiceUITests: XCTestCase {
    private var app = XCUIApplication()

    override func setUp() { continueAfterFailure = false }

    @MainActor
    private func launch(_ arguments: [String]) {
        app = XCUIApplication()
        app.launchArguments = ["-UITestInMemory", "-UITestResetPreferences", "-UITestDemoData", "-DebugSound", "granted"]
        let extra = ProcessInfo.processInfo.environment["SCREENS_ARGS"].map { $0.split(separator: " ").map(String.init) }
        app.launchArguments += extra ?? ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchArguments += arguments
        app.launch()
    }

    @MainActor
    private func shot(_ name: String, after wait: TimeInterval = 0.6) {
        Thread.sleep(forTimeInterval: wait)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    private func scrollUpAboveTheKeyboard() {
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)), to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
        from.press(forDuration: 0.05, thenDragTo: to)
    }

    @MainActor
    private func any(_ name: String) -> XCUIElement { app.descendants(matching: .any)[name].firstMatch }

    @MainActor
    private func tap(_ name: String, line: UInt = #line) {
        XCTAssertTrue(any(name).waitForExistence(timeout: 8), name, line: line)
        any(name).tap()
    }

    @MainActor
    func testSettings() {
        launch(["-DebugRoute", "voice"])
        XCTAssertTrue(any("voice.engine").waitForExistence(timeout: 8))
        shot("settings-1")
        tap("voice.help")
        shot("settings-2-help", after: 1)
        tap("speech.help.done")
        tap("voice.other")
        tap("topic.language.search")
        app.typeText("English")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'English' OR label BEGINSWITH 'Английский'")).firstMatch.tap()
        XCTAssertTrue(any("voice.row").waitForExistence(timeout: 8))
        shot("settings-3-voices", after: 1)
        app.buttons.matching(identifier: "voice.listen").element(boundBy: 1).tap()
        app.buttons.matching(identifier: "voice.row").element(boundBy: 1).tap()
        shot("settings-4-chosen")
    }

    /// The stack does not say its language: asked once, then every word speaks.
    @MainActor
    func testAWordAsksForItsLanguageOnce() {
        launch(["-DebugRoute", "editor"])
        tap("card.word")
        any("card.word").typeText("luggage")
        shot("word-1")
        tap("card.listen")
        XCTAssertTrue(any("speech.language.save").waitForExistence(timeout: 8))
        shot("word-2-language", after: 1)
        any("speech.language.row").tap()
        tap("speech.language.save")
        XCTAssertTrue(any("speech.language.save").waitForNonExistence(timeout: 5))
        shot("word-3-reads", after: 0.8)
        // The choice for one word lies in the details.
        let details = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "More details", "Подробнее")).firstMatch
        // Over the keyboard and the button of the page: on a small phone they take the lower half.
        for _ in 0..<8 where !(details.exists && details.frame.maxY < app.frame.height * 0.42) { scrollUpAboveTheKeyboard() }
        details.tap()
        for _ in 0..<4 where !(any("card.voice").exists && any("card.voice").frame.maxY < app.frame.height * 0.42) { scrollUpAboveTheKeyboard() }
        XCTAssertTrue(any("card.voice").value.map { "\($0)" }?.contains("·") == true)
        tap("card.voice")
        shot("word-4-menu")
        app.buttons.matching(NSPredicate(format: "label IN %@", ["No sound", "Без звука"])).firstMatch.tap()
        XCTAssertTrue(any("card.listen").waitForNonExistence(timeout: 5), "without a sound there is no speaker")
        shot("word-5-silent")
    }

    @MainActor
    func testTheCardOfAReviewReads() {
        launch(["-DebugRoute", "review"])
        XCTAssertTrue(any("review.card").waitForExistence(timeout: 10))
        shot("review-1")
        // Asked once for the stack.
        any("review.card").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        shot("review-2", after: 1)
    }
}

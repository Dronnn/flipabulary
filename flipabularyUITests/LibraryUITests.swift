import XCTest

/// The Library from its entrances to the first review.
final class LibraryUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() { continueAfterFailure = false }

    @MainActor
    private func launch(_ more: String...) {
        app.launchArguments = ["-UITestInMemory", "-UITestResetPreferences"] + more
        let extra = ProcessInfo.processInfo.environment["SCREENS_ARGS"].map { $0.split(separator: " ").map(String.init) }
        app.launchArguments += extra ?? ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
    }

    @MainActor
    private func any(_ identifier: String) -> XCUIElement { app.descendants(matching: .any)[identifier].firstMatch }

    @MainActor
    private func see(_ identifier: String) { XCTAssertTrue(any(identifier).waitForExistence(timeout: 10), identifier) }

    @MainActor
    private func tap(_ identifier: String) {
        see(identifier)
        for _ in 0..<8 where !any(identifier).isHittable { app.swipeUp() }
        any(identifier).tap()
    }

    @MainActor
    private func shot(_ name: String) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    /// Nothing stands between a newcomer and the first card.
    @MainActor
    func testANewcomerComesToTheFirstCard() {
        launch()
        tap("words.empty.library")
        shot("lib-1")
        tap("library.first")
        // The app is in English: the language is asked for once.
        tap("library.language.en")
        see("library.save")
        shot("lib-2-first")
        XCTAssertEqual(any("library.save").label, "Save and start the review")
        tap("library.save")
        XCTAssertTrue(app.buttons["Show answer"].waitForExistence(timeout: 10))
        shot("lib-3-review")
    }

    @MainActor
    func testSavingTakingBackAndSavingAgain() {
        launch("-UITestDemoData", "-DebugRoute", "library", "-DebugTranslation", "load")
        tap("library.language")
        shot("lib-languages")
        // Not in the app: Apple's translator is asked.
        tap("library.language.other")
        tap("topic.language.search")
        any("topic.language.search").typeText("Icelandic")
        tap("topic.language.is")
        tap("library.cafe")
        see("library.load")
        shot("lib-load")
        XCTAssertFalse(any("library.save").isEnabled)
        tap("library.load")
        XCTAssertTrue(any("library.load").waitForNonExistence(timeout: 10))
        // One word is left out.
        any("library.tick").tap()
        XCTAssertEqual(any("library.save").label, "Save 19 words")
        shot("lib-cafe")
        tap("library.save")
        see("library.undo")
        shot("lib-saved")
        tap("library.undo")
        XCTAssertEqual(any("library.save").label, "Save 19 words")
        tap("library.save")
        tap("library.more")
        tap("library.cafe")
        see("library.count")
        XCTAssertEqual(any("library.count").label, "19 of 20 already saved")
        XCTAssertTrue(any("library.stack").label.contains("At the café"), "the rest goes to the same stack")
        shot("lib-rest")
        tap("library.save")
        tap("library.close")
        XCTAssertTrue(app.buttons["words.more"].waitForExistence(timeout: 5))
    }

    /// The translations of our languages are in the app: nothing is loaded.
    @MainActor
    func testACheckedLanguageIsReadyAtOnce() {
        launch("-UITestDemoData", "-DebugRoute", "library", "-DebugTranslation", "load")
        tap("library.language")
        tap("library.language.ru")
        // What is learned stands above it: English, the only one so far.
        XCTAssertTrue(app.buttons["library.learned"].label.contains("English"), app.buttons["library.learned"].label)
        tap("library.family")
        see("library.save")
        XCTAssertTrue(any("library.save").isEnabled)
        XCTAssertFalse(any("library.load").exists)
        shot("lib-family")
        app.navigationBars.buttons.firstMatch.tap()
        see("library.family")
        shot("lib-topics")
        app.swipeUp()
        app.swipeUp()
        shot("lib-end")
        XCTAssertTrue(any("library.questions").isHittable)
    }

    @MainActor
    func testATranslationIsCorrectedBeforeSaving() {
        launch("-UITestDemoData", "-DebugRoute", "libraryCollection", "-DebugCollection", "questions")
        tap("library.row")
        tap("topic.edit.translation")
        any("topic.edit.translation").typeText(" of all")
        shot("lib-edit")
        tap("topic.edit.done")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH 'of all'")).firstMatch.waitForExistence(timeout: 5)
            || app.buttons.matching(NSPredicate(format: "label CONTAINS 'of all'")).firstMatch.exists)
        tap("library.all")
        XCTAssertFalse(any("library.save").isEnabled)
    }

    @MainActor
    func testWhatIsFreeOpensFromTheSettingsAndTheOffer() {
        launch("-UITestDemoData", "-DebugRoute", "settings")
        tap("settings.whatIsFree")
        see("free.cram")
        shot("lib-free")
        tap("free.cram")
        tap("purchase.whatIsFree")
        see("free.done")
        shot("lib-free-over-offer")
        tap("free.done")
        XCTAssertTrue(any("free.done").waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testWhatsNewLeadsToTheLibrary() {
        launch("-UITestDemoData", "-UITestWhatsNew")
        XCTAssertTrue(app.buttons["whatsNew.continue"].waitForExistence(timeout: 10))
        // The second one of 2.0, after the words read aloud.
        let open = app.buttons.matching(identifier: "whatsNew.open").element(boundBy: 1)
        for _ in 0..<4 where !(open.exists && open.isHittable) { app.swipeUp() }
        shot("whats-new-library")
        open.tap()
        see("library.first")
    }

    @MainActor
    func testAudit() throws {
        launch("-UITestDemoData", "-DebugRoute", "library")
        see("library.first")
        // Dark letters on a white card, 9 to 1.
        try app.auditScreen(drawn: "hello")
    }
}

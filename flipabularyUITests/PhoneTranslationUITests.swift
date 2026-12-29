import XCTest

/// The translation of the phone and its dictionary, with answers that are inside the app: the simulator has none.
final class PhoneTranslationUITests: XCTestCase {
    private var app = XCUIApplication()

    override func setUp() { continueAfterFailure = false }

    @MainActor
    private func launch(_ translation: String, route: String, ai: String = "ok", _ more: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-UITestInMemory", "-UITestResetPreferences", "-UITestDemoData", "-DebugTopicSets", ai, "-DebugTopicSetsOpen",
                               "-DebugTranslation", translation, "-DebugRoute", route]
        let extra = ProcessInfo.processInfo.environment["SCREENS_ARGS"].map { $0.split(separator: " ").map(String.init) }
        app.launchArguments += (extra ?? ["-AppleLanguages", "(ru)", "-AppleLocale", "ru_RU"]) + more
        app.launch()
    }

    @MainActor
    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 0.7)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    private func any(_ name: String) -> XCUIElement { app.descendants(matching: .any)[name].firstMatch }

    @MainActor
    private func tap(_ name: String, line: UInt = #line) {
        XCTAssertTrue(any(name).waitForExistence(timeout: 8), name, line: line)
        any(name).tap()
    }

    @MainActor
    private func see(_ name: String, line: UInt = #line) {
        XCTAssertTrue(any(name).waitForExistence(timeout: 10), name, line: line)
    }

    @MainActor
    /// In large type the rows begin below the screen.
    private func seeRows() {
        for _ in 1...4 where !any("import.translated").waitForExistence(timeout: 3) { app.swipeUp() }
        see("import.translated")
    }

    @MainActor
    private func text(_ name: String) -> String { any(name).value as? String ?? "" }

    /// Asked once, the stack keeps them.
    @MainActor
    private func answerLanguages() {
        tap("languages.word")
        app.chooseLanguage("en")
        tap("languages.done")
    }

    @MainActor
    func testAWordIsTranslatedInBothDirections() {
        launch("ok", route: "editor")
        tap("card.word")
        any("card.word").typeText("ladder")
        see("card.translate")
        shot("H0-start")
        tap("card.translate")
        answerLanguages()
        see("card.offer")
        XCTAssertTrue(any("card.offer.note").exists)
        shot("H1-word")
        XCTAssertNotEqual(text("card.translation"), "лестница", "nothing is written without a tap")
        tap("card.offer")
        XCTAssertEqual(text("card.translation"), "лестница")
        XCTAssertTrue(any("card.offer").waitForNonExistence(timeout: 3))

        see("dictionary")
        shot("H5-dictionary-row")
        tap("dictionary")
        Thread.sleep(forTimeInterval: 1.5)
        shot("H5-dictionary-window")
        app.swipeDown(velocity: .fast)
    }

    @MainActor
    func testFromTheOwnLanguageAndFromASentence() {
        launch("ok", route: "editor", ai: "closed")
        tap("card.translation")
        any("card.translation").typeText("стремянка")
        tap("card.translate")
        answerLanguages()
        see("card.offer")
        shot("H2-own")
        tap("card.offer")
        XCTAssertEqual(text("card.word"), "stepladder")
        app.terminate()

        launch("ok", route: "editor")
        tap("card.example.add")
        tap("card.translatedExample")
        any("card.translatedExample").typeText("Поставь лестницу к стене.")
        tap("card.translate")
        answerLanguages()
        tap("card.offer")
        XCTAssertEqual(text("card.sourceExample"), "Put the ladder against the wall.")
        shot("H3-sentence")
        app.buttons.matching(NSPredicate(format: "identifier == 'card.sentenceWord' AND label == 'ladder'")).firstMatch.tap()
        see("card.takeWord")
        shot("H3-marked")
        tap("card.takeWord")
        XCTAssertEqual(text("card.word"), "ladder")
        shot("H3-taken")
    }

    @MainActor
    func testTheLanguagesAreLoadedOnlyAfterATap() {
        launch("load", route: "editor")
        tap("card.word")
        any("card.word").typeText("ladder")
        tap("card.translate")
        answerLanguages()
        see("card.translate.load")
        shot("H4-load")
        tap("card.translate.later")
        XCTAssertTrue(any("card.translate.load").waitForNonExistence(timeout: 3))
        tap("card.translate")
        tap("card.translate.load")
        see("card.offer")
    }

    @MainActor
    func testAnImportIsTranslatedByThePhone() {
        launch("ok", route: "import", ["-DebugPaste", "ladder\\nhammer\\nnail\\nwrench"])
        tap("import.paste")
        see("import.phone")
        shot("H6-ways")
        tap("import.phone")
        answerLanguages()
        seeRows()
        shot("H6-translated")
        tap("import.translated")
        tap("topic.edit.translation")
        any("topic.edit.translation").typeText("!")
        tap("topic.edit.done")
        see("import.phone")
        shot("H6-edited")
        tap("import.confirm")
        XCTAssertTrue(any("import.confirm").waitForNonExistence(timeout: 5))
        shot("H6-done")
    }

    @MainActor
    func testTheDictionaryInAReviewAndInTheExercises() {
        launch("ok", route: "review")
        see("review.card")
        any("review.card").tap()
        shot("H7-review")
        app.terminate()
        launch("ok", route: "practice", ["-DebugPracticeModes", "quiz"])
        // After a right answer the exercise goes on by itself: that is the next test.
        let choice = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'practice.choice' AND identifier != 'practice.choice.right'")).firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 10))
        choice.tap()
        see("dictionary")
        shot("H8-practice")
        tap("dictionary")
        Thread.sleep(forTimeInterval: 1)
        app.swipeDown(velocity: .fast)
        see("practice.continue")
    }

    /// A right answer goes on by itself after three seconds, but not under the window.
    @MainActor
    func testTheExerciseWaitsUnderTheDictionary() {
        launch("ok", route: "practice", ["-DebugPracticeModes", "quiz"])
        tap("practice.choice.right")
        tap("dictionary")
        Thread.sleep(forTimeInterval: 5)
        app.swipeDown(velocity: .fast)
        XCTAssertTrue(any("practice.continue").waitForExistence(timeout: 5))
        XCTAssertFalse(any("practice.continue").waitForNonExistence(timeout: 4), "it goes on only by hand now")
        tap("practice.continue")
        XCTAssertTrue(any("practice.continue").waitForNonExistence(timeout: 5))
    }

    /// The page behind the editor appears again: the stack chosen by hand stays, and so does the row.
    @MainActor
    func testAChosenStackStaysAfterEditingARow() {
        launch("ok", route: "import", ["-DebugPaste", "ladder\\nhammer\\nnail\\nwrench"])
        tap("import.paste")
        tap("import.phone")
        answerLanguages()
        seeRows()
        tap("import.destination")
        let stack = app.collectionViews.buttons.element(boundBy: 1)
        XCTAssertTrue(stack.waitForExistence(timeout: 5))
        let name = stack.label
        stack.tap()
        if any("languages.done").waitForExistence(timeout: 2) { answerLanguages() }
        seeRows()
        tap("import.translated")
        tap("topic.edit.done")
        seeRows()
        let chosen = any("import.destination")
        XCTAssertTrue((chosen.label + (chosen.value as? String ?? "")).contains(name), "still \(name)")
        shot("H6-chosen")
    }
}

import XCTest

/// Completing a stack and an import without translations, with a service that answers at once.
final class StackFillUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() { continueAfterFailure = false }

    @MainActor
    private func launch(_ service: String, _ more: [String]) {
        app.launchArguments = ["-UITestInMemory", "-UITestResetPreferences", "-UITestDemoData", "-DebugTopicSets", service, "-DebugTopicSetsOpen"] + more
        let extra = ProcessInfo.processInfo.environment["SCREENS_ARGS"].map { $0.split(separator: " ").map(String.init) }
        // Russian unless told otherwise: the buttons of a message are found by their words.
        app.launchArguments += extra ?? ["-AppleLanguages", "(ru)", "-AppleLocale", "ru_RU"]
        app.launch()
    }

    @MainActor
    private func any(_ identifier: String) -> XCUIElement { app.descendants(matching: .any)[identifier].firstMatch }

    @MainActor
    private func see(_ identifier: String) { XCTAssertTrue(any(identifier).waitForExistence(timeout: 15), identifier) }

    @MainActor
    private func tap(_ identifier: String) {
        see(identifier)
        any(identifier).tap()
    }

    @MainActor
    private func shot(_ name: String) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    @MainActor
    private func chooseLanguages() {
        tap("fill.language.word")
        app.chooseLanguage("en")
        see("fill.begin")
        // On a phone in English the language of the translation is still open.
        if any("fill.language.translation").label.contains("Choose") {
            tap("fill.language.translation")
            app.chooseLanguage("es")
            see("fill.begin")
        }
    }

    @MainActor
    func testCompletesAStack() {
        launch("ok", ["-DebugRoute", "fill"])
        see("stack.fill")
        shot("C2-stack")
        tap("stack.fill")
        see("fill.begin")
        shot("C3-setup")
        chooseLanguages()
        tap("fill.begin")
        see("fill.save")
        shot("C6-list")
        any("fill.tick").tap()
        tap("fill.save")
        see("fill.done")
        shot("C7-done")
        tap("fill.undo")
        see("stack.fill")
    }

    @MainActor
    func testClosesWhileItWorksAndComesBack() {
        launch("slow", ["-DebugRoute", "fill"])
        tap("stack.fill")
        chooseLanguages()
        tap("fill.begin")
        see("fill.progress")
        shot("C5-work")
        tap("fill.close")
        see("stack.fill")
        shot("C8-stack")
        tap("stack.fill")
        XCTAssertTrue(any("fill.progress").waitForExistence(timeout: 5) || any("fill.save").exists)
    }

    @MainActor
    func testGoesOnAfterNoInternet() {
        launch("offline", ["-DebugRoute", "fill"])
        tap("stack.fill")
        chooseLanguages()
        tap("fill.begin")
        see("fill.goOn")
        shot("C8-offline")
        tap("fill.checkReady")
        see("fill.begin")
    }

    @MainActor
    func testImportsWordsWithoutATranslation() throws {
        let file = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("Tools.csv")
        try Data("word,translation\nladder,лестница\nhammer,молоток\nnail,\nbank,\nzzz,\n".utf8).write(to: file)
        launch("ok", ["-DebugRoute", "import", "-DebugImport", file.path])
        see("import.translate")
        shot("C1-import-off")
        tap("import.translate")
        shot("C1-import-on")
        tap("import.confirm")
        // Two words came with a translation: first the result, and from there on to the rest.
        let next = app.buttons["Заполнить с помощью ИИ"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        next.tap()
        see("fill.begin")
        shot("C3-setup-words")
        chooseLanguages()
        tap("fill.begin")
        see("fill.save")
        shot("C6-list-words")
        tap("fill.save")
        see("fill.done")
        shot("C7-done-words")
        tap("fill.done")
    }

    private let answer = "Here:\\n```\\nWord,Translation,Example\\n\"ladder\",\"лестница\",\"The ladder is short.\"\\n\"hook\",\"крючок\",\"\"\\n```\\nDone!"

    @MainActor
    func testAStackFromAnOwnAI() {
        launch("ok", ["-DebugRoute", "ownAI", "-DebugPaste", answer])
        see("ownAI.topic")
        shot("G1-ownAI")
        any("ownAI.topic").tap()
        any("ownAI.topic").typeText("Fishing")
        app.swipeUp()
        tap("ownAI.paste")
        see("import.confirm")
        shot("G1-preview")
        tap("import.confirm")
        XCTAssertTrue(any("import.confirm").waitForNonExistence(timeout: 5))
        shot("G1-imported")
    }

    @MainActor
    func testPastesAList() {
        launch("ok", ["-DebugRoute", "import", "-DebugPaste", answer])
        see("import.paste")
        shot("G2-import")
        tap("import.paste")
        see("import.confirm")
        tap("import.confirm")
        XCTAssertTrue(any("import.confirm").waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testTheHelperExplainsAndOpensWhatItCanDo() {
        launch("ok", ["-DebugTopicSetsOpen", "-DebugRoute", "aiHelper"])
        see("ai.sets")
        shot("F1-helper")
        tap("ai.sent")
        shot("F1-sent")
        tap("topic.close")
        tap("ai.topic")
        see("topic.left")
        tap("topic.left")
        see("ai.cards")
        XCTAssertFalse(any("ai.topic").exists, "over another window it only explains")
        shot("F1-over-request")
    }

    @MainActor
    func testAStackHasItsLanguagesNameAndDeletion() {
        launch("ok", ["-DebugRoute", "fill"])
        see("stack.language.word")
        shot("F4-stack")
        app.swipeUp(velocity: .fast)
        app.swipeUp(velocity: .fast)
        see("stack.delete")
        shot("F4-stack-end")
        tap("stack.rename")
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText(" 2")
        app.alerts.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout: 5))
        tap("stack.delete")
        app.sheets.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(any("stack.delete").waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testAppSettings() {
        launch("ok", ["-DebugRoute", "settings"])
        see("settings.ai")
        shot("F5-settings-1")
        for number in 2...4 {
            app.swipeUp()
            shot("F5-settings-\(number)")
        }
        XCTAssertFalse(any("settings.rules").exists)
    }
}

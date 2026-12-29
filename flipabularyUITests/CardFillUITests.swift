import XCTest

/// The AI fills in the rest of the open card, with a service inside the app.
final class CardFillUITests: XCTestCase {
    private var app = XCUIApplication()

    override func setUp() { continueAfterFailure = false }

    @MainActor
    private func launch(_ state: String, _ arguments: [String] = ["-DebugTopicSetsOpen"], route: String = "editor") {
        app = XCUIApplication()
        app.launchArguments = ["-UITestInMemory", "-UITestResetPreferences", "-UITestDemoData", "-DebugTopicSets", state, "-DebugRoute", route]
        let extra = ProcessInfo.processInfo.environment["SCREENS_ARGS"].map { $0.split(separator: " ").map(String.init) }
        app.launchArguments += extra ?? ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchArguments += arguments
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
    private func type(_ text: String, into name: String, line: UInt = #line) {
        tap(name, line: line)
        any(name).typeText(text)
    }

    @MainActor
    private func text(_ name: String) -> String { any(name).value as? String ?? "" }

    /// Languages are asked once, only when the stack does not know them.
    @MainActor
    private func answerLanguages() {
        guard any("languages.done").waitForExistence(timeout: 3) else { return }
        shot("A8-languages")
        if any("languages.word").label.contains("Choose") || any("languages.word").label.contains("Выбрать") {
            tap("languages.word")
            tap("topic.language.en")
            see("languages.done")
        }
        tap("languages.done")
        if any("topic.language.search").waitForExistence(timeout: 2) {
            tap("topic.language.es")
            tap("languages.done")
        }
    }

    /// A new word: age, consent, languages, the texts, taking them back, saving.
    @MainActor
    func testANewWordIsFilledInAndSaved() {
        launch("ok", [])
        XCTAssertFalse(any("card.fill").exists, "nothing typed yet")
        type("lighthouse", into: "card.word")
        see("card.fill")
        shot("A1-word")
        tap("card.fill")
        tap("topic.age.adult")
        see("topic.agree")
        shot("E1-consent")
        tap("topic.agree")
        answerLanguages()
        see("card.fill.undo")
        shot("A3-filled")
        XCTAssertEqual(text("card.translation"), "маяк")
        tap("card.fill.undo")
        see("card.fill")
        XCTAssertNotEqual(text("card.translation"), "маяк")
        XCTAssertEqual(text("card.word"), "lighthouse")
        tap("card.fill")
        see("card.fill.undo")
        XCTAssertFalse(any("languages.done").exists, "asked only once")
        tap("card.save")
        XCTAssertTrue(any("card.word").waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testMeaningsAndAMisspeltWord() {
        launch("ok")
        type("bank", into: "card.word")
        tap("card.fill")
        answerLanguages()
        see("card.fill.meaning.1")
        shot("A4-meanings")
        tap("card.fill.meaning.1")
        XCTAssertEqual(text("card.translation"), "берег реки")
        tap("card.fill.undo")
        any("card.word").tap()
        any("card.word").typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 12) + "ligthouse")
        tap("card.fill")
        see("card.fill.fix")
        shot("A5-misspelt")
        tap("card.fill.fix")
        see("card.fill.undo")
        XCTAssertEqual(text("card.word"), "lighthouse")
    }

    @MainActor
    func testTheWaitAndTroubles() {
        launch("slow")
        type("lighthouse", into: "card.word")
        tap("card.fill")
        answerLanguages()
        see("card.fill.cancel")
        shot("A2-working")
        tap("card.fill.cancel")
        see("card.fill")
        app.terminate()
        launch("offline")
        type("lighthouse", into: "card.word")
        tap("card.fill")
        answerLanguages()
        see("card.fill.retry")
        shot("A6-offline")
        app.terminate()
        launch("over")
        type("lighthouse", into: "card.word")
        tap("card.fill")
        see("topic.purchase.close")
        shot("E2-purchase")
        tap("topic.purchase.close")
        XCTAssertEqual(text("card.word"), "lighthouse")
        app.terminate()
        launch("closed")
        type("lighthouse", into: "card.word")
        XCTAssertFalse(any("card.fill").waitForExistence(timeout: 1), "not offered in this country")
    }
}

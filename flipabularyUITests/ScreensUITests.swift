import XCTest

/// Opens every screen, window and question of the app and takes a picture of it, for looking at them after a change
/// of a shared part. The practice modes and the onboarding take theirs in their own tests.
/// `TEST_RUNNER_SCREENS_ARGS` adds arguments to each launch, such as a language, dark colours or the largest text.
final class ScreensUITests: XCTestCase {
    private var app = XCUIApplication()

    override func setUp() { continueAfterFailure = true }

    @MainActor
    private func open(_ arguments: String..., demo: Bool = true) {
        app = XCUIApplication()
        app.launchArguments = ["-UITestInMemory", "-UITestResetPreferences", "-DebugSupportPreview", "-DebugPracticeStore", "plans"]
        if demo { app.launchArguments.append("-UITestDemoData") }
        let extra = ProcessInfo.processInfo.environment["SCREENS_ARGS"].map { $0.split(separator: " ").map(String.init) }
        app.launchArguments += extra ?? ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchArguments += arguments
        app.launch()
        Thread.sleep(forTimeInterval: 1.2)
    }

    @MainActor
    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 0.7)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// The screen and what is below it.
    @MainActor
    private func shots(_ name: String, pages: Int) {
        shot(name + "-1")
        for page in 1..<max(pages, 1) {
            app.swipeUp(velocity: 700)
            shot(name + "-\(page + 1)")
        }
    }

    /// By identifier or by label, scrolling to it when needed.
    @MainActor
    @discardableResult
    private func tap(_ name: String, line: UInt = #line) -> Bool {
        let found = NSPredicate(format: "identifier == %@ OR label == %@", name, name)
        for attempt in 0..<16 {
            for query in [app.buttons, app.switches, app.textFields, app.descendants(matching: .any)] {
                let element = query.matching(found).firstMatch
                if element.exists, element.isHittable {
                    element.tap()
                    Thread.sleep(forTimeInterval: 0.6)
                    return true
                }
            }
            if attempt > 0 { app.swipeUp(velocity: 500) } else { Thread.sleep(forTimeInterval: 1) }
        }
        XCTFail("\(name) is not on the screen", line: line)
        return false
    }

    @MainActor
    func testWords() {
        open()
        shots("words", pages: 2)
        open()
        tap("words.more")
        shot("words-menu")
        open()
        app.textFields.firstMatch.tap()
        app.typeText("zzz")
        shot("words-nothing-found")
        open()
        let row = app.descendants(matching: .any).matching(identifier: "words.row").firstMatch
        if row.waitForExistence(timeout: 3) {
            row.press(forDuration: 1.2)
            shot("words-hold")
        }
        open(demo: false)
        shot("words-empty")
    }

    @MainActor
    func testEditor() {
        open("-DebugRoute", "editor")
        shot("editor-new")
        tap("card.save")
        shot("editor-new-check")
        app.textFields["card.word"].tap()
        app.typeText("ephemeral")
        shot("editor-same-word")
        open("-DebugRoute", "editorEdit")
        shots("editor", pages: 4)
        open("-DebugRoute", "editorEdit")
        tap("card.stack")
        shot("editor-stack")
        open("-DebugRoute", "editorEdit")
        tap("card.tags")
        shot("editor-tags")
        open("-DebugRoute", "editorEdit")
        tap("card.stats.history")
        shot("editor-answers")
        open("-DebugRoute", "editorEdit")
        tap("card.markMastered")
        shot("editor-learned")
        open("-DebugRoute", "editorEdit")
        tap("card.delete")
        shot("editor-delete")
    }

    @MainActor
    private func answerAll(misses: Int) {
        var left = misses
        for _ in 0..<14 {
            if app.buttons["review.done"].waitForExistence(timeout: 1) { return }
            if app.buttons["review.waiting.end"].exists {
                shot("review-waiting")
                app.buttons["review.waiting.end"].tap()
                continue
            }
            if app.buttons["review.reveal"].exists { app.buttons["review.reveal"].tap() }
            let grade = app.buttons[left > 0 ? "review.again" : "review.good"]
            if grade.waitForExistence(timeout: 2) {
                grade.tap()
                left -= 1
            }
        }
    }

    @MainActor
    func testReview() {
        open("-DebugRoute", "review")
        shot("review-question")
        tap("review.settings")
        shots("review-settings", pages: 2)
        open("-DebugRoute", "review", "-DebugReveal")
        shot("review-answer")
        tap("review.close")
        shot("review-stop")
        open("-DebugRoute", "review")
        answerAll(misses: 0)
        shot("review-end-all")
        tap("review.done")
        tap("words.review")
        shot("review-nothing-due")
        open("-DebugRoute", "review")
        answerAll(misses: 1)
        shot("review-end-one-mistake")
        open("-DebugRoute", "review")
        answerAll(misses: 3)
        shots("review-end-mistakes", pages: 2)
        open("-DebugRoute", "editorEdit")
        tap("card.review")
        shot("review-single")
        answerAll(misses: 0)
        shot("review-single-end")
        open("-DebugRoute", "review")
        tap("review.end")
        shot("review-stop-button")
    }

    @MainActor
    func testStacks() {
        open("-DebugRoute", "stacks")
        shots("stacks", pages: 2)
        open("-DebugRoute", "stacks")
        tap("stacks.add")
        shot("stacks-new")
        open("-DebugRoute", "stacks")
        tap("stacks.merge")
        shot("stacks-merge")
        open("-DebugRoute", "stacks")
        tap("stacks.newSet")
        shot("set-new")
        if tap("widget.set.addWords") {
            shot("set-pick")
            app.staticTexts["ephemeral"].firstMatch.tap()
            shot("set-picked")
            app.navigationBars.buttons.allElementsBoundByIndex.last { $0.isHittable }?.tap()
            shot("set-one-word")
        }
        open("-DebugRoute", "stackSettings")
        shots("stack", pages: 3)
        open("-DebugRoute", "stackSettings")
        tap("stack.steps")
        shot("stack-steps")
        open("-DebugRoute", "stackSettings")
        tap("stack.rules")
        shot("stack-rules")
        open("-DebugRoute", "stackSettings")
        tap("stack.statistics")
        shots("stack-statistics", pages: 3)
        open("-DebugRoute", "rules")
        shots("rules", pages: 4)
    }

    @MainActor
    func testSettings() {
        open("-DebugRoute", "settings")
        shots("settings", pages: 4)
        open("-DebugRoute", "statistics")
        shots("statistics", pages: 4)
        open("-DebugRoute", "statistics", demo: false)
        shots("statistics-empty", pages: 2)
        open("-DebugRoute", "reminders")
        shots("reminders", pages: 2)
        open("-DebugRoute", "widgets")
        shots("widgets", pages: 2)
        open("-DebugRoute", "support")
        shots("support", pages: 2)
        open("-DebugRoute", "donation")
        shot("donation")
        open("-UITestWhatsNew")
        shot("whats-new")
        open("-DebugRoute", "import")
        shots("import", pages: 3)
    }

    @MainActor
    func testLockScreen() {
        open("-DebugRoute", "lock")
        shots("lock", pages: 2)
        open("-DebugRoute", "lock", demo: false)
        shot("lock-no-words")
        for (route, pages) in [("lockWord", 2), ("lockLine", 2), ("lockDue", 1), ("lockLive", 3), ("lockSource", 1), ("lockSchedule", 1), ("lockHelp", 2)] {
            open("-DebugRoute", route)
            shots(route, pages: pages)
        }
        open("-UITestWhatsNew")
        shots("whatsnew", pages: 2)
        open("-DebugRoute", "donationLock")
        shot("donation-lock")
    }

    @MainActor
    func testWatch() {
        open("-DebugRoute", "watch")
        shots("watch", pages: 6)
    }

    /// On a simulator that has not been asked yet: the explanation, the question and the switched on reminders.
    @MainActor
    func testRemindersOn() {
        open("-DebugRoute", "reminders")
        app.switches["reminders.enabled"].firstMatch.tap()
        shot("reminders-explain")
        let next = app.buttons["reminders.explain.continue"]
        if next.waitForExistence(timeout: 2) {
            next.tap()
            let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
            if allow.waitForExistence(timeout: 5) { allow.tap() }
        }
        shots("reminders-on", pages: 2)
    }

    @MainActor
    func testStorageFailure() {
        app = XCUIApplication()
        app.launchArguments = ["-DebugStorageFailure", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        Thread.sleep(forTimeInterval: 1)
        shot("storage-failure")
    }

    @MainActor
    func testImportPreview() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("Travel words.csv")
        try "Word,Translation,Example\nlemon,лимон,I drink tea with lemon.\nmilk,молоко,\n,пусто,\ncheese,сыр,".write(to: file, atomically: true, encoding: .utf8)
        open("-DebugRoute", "import", "-DebugImport", file.path)
        shot("import-preview")
        app.buttons["import.confirm"].firstMatch.tap()
        shot("import-done")
    }

    @MainActor
    func testCram() {
        open("-DebugRoute", "practice")
        shots("cram", pages: 3)
        open("-DebugRoute", "practice")
        tap("practice.scope")
        shot("cram-scope")
        open("-DebugRoute", "practice", demo: false)
        shot("cram-empty")
        open("-DebugRoute", "practice", "-DebugPracticeDaysOver")
        shot("cram-days-over")
        tap("practice.start")
        shots("cram-purchase", pages: 2)
        open("-DebugRoute", "practice", "-DebugPracticeModes", "typing")
        tap("practice.close")
        shot("cram-stop")
        // In whatever language: the question has this button and "Continue".
        app.alerts.buttons.matching(NSPredicate(format: "NOT (label IN %@)", ["Continue", "Продолжить"])).firstMatch.tap()
        shot("cram-end-nothing")
    }
}

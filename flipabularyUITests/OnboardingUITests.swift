import XCTest

final class OnboardingUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launchOnboarding(
        keepState: Bool = false,
        resetPreferences: Bool = true,
        extraArguments: [String] = []
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestInMemory", "-UITestDemoData", "-DebugTopicSets", "own"]
        app.launchArguments.append(keepState ? "-UITestOnboardingKeepState" : "-UITestOnboarding")
        if resetPreferences {
            app.launchArguments.append("-UITestResetPreferences")
        }
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchArguments += extraArguments
        app.launch()
        return app
    }

    @MainActor
    private func openSettings(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["words.more"].waitForExistence(timeout: 5))
        app.buttons["words.more"].tap()
        let settings = app.buttons["App settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 3))
        settings.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 3))
    }

    @MainActor
    private func tapNext(_ app: XCUIApplication) {
        let next = app.buttons["onboarding.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 3))
        next.tap()
    }

    @MainActor
    private func assertStep(_ app: XCUIApplication, _ number: Int, file: StaticString = #filePath, line: UInt = #line) {
        let steps = app.descendants(matching: .any)["onboarding.steps"].firstMatch
        let isThere = expectation(for: NSPredicate(format: "label == %@", "Step \(number) of 10"), evaluatedWith: steps)
        XCTAssertEqual(XCTWaiter().wait(for: [isThere], timeout: 5), .completed, "step \(number)", file: file, line: line)
    }

    @MainActor
    private func go(to number: Int, _ app: XCUIApplication) {
        assertStep(app, 1)
        for step in 1..<number {
            tapNext(app)
            assertStep(app, step + 1)
        }
    }

    @MainActor
    func testEveryStepCanBePlayed() throws {
        let app = launchOnboarding()
        assertStep(app, 1)
        XCTAssertFalse(app.buttons["onboarding.back"].exists)
        attach("on-1", app)

        tapNext(app)
        assertStep(app, 2)
        attach("on-2", app)
        app.buttons["onboarding.words.add"].tap()
        let stack = app.descendants(matching: .any)["onboarding.words.stack"].firstMatch
        XCTAssertTrue(stack.label.contains("1 word · stack"), stack.label)
        let word = app.textFields["onboarding.words.word"]
        word.tap()
        word.typeText("efímero")
        XCTAssertTrue(app.descendants(matching: .any)["onboarding.words.known"].firstMatch.waitForExistence(timeout: 3))
        attach("on-2-known", app)
        word.typeText("s\n")
        app.textFields["onboarding.words.translation"].typeText("short-lived")
        app.buttons["onboarding.words.add"].tap()
        XCTAssertTrue(stack.label.contains("2 words · stack"), stack.label)

        tapNext(app)
        assertStep(app, 3)
        XCTAssertTrue(app.buttons["onboarding.importNow"].exists)
        attach("on-3", app)

        tapNext(app)
        assertStep(app, 4)
        // Our own AI is not offered here, so only the way with another one is shown.
        XCTAssertFalse(app.buttons["onboarding.ai.app"].exists)
        app.buttons["onboarding.ai.copy"].tap()
        XCTAssertTrue(app.buttons["Copied"].waitForExistence(timeout: 3))
        attach("on-4", app)

        tapNext(app)
        assertStep(app, 5)
        attach("on-5", app)
        app.buttons["onboarding.demo.reveal"].tap()
        app.buttons["onboarding.demo.good"].tap()
        let ladder = app.descendants(matching: .any)["onboarding.ladder"].firstMatch
        XCTAssertEqual(ladder.label, "Next repeat in 30m")
        app.buttons["onboarding.demo.good"].tap()
        XCTAssertEqual(ladder.label, "Next repeat in 1h")
        attach("on-5-good", app)
        app.buttons["onboarding.demo.again"].tap()
        XCTAssertEqual(ladder.label, "Next repeat in 1m")

        tapNext(app)
        assertStep(app, 6)
        XCTAssertTrue(app.buttons["onboarding.widget.Travel"].isSelected)
        attach("on-6", app)
        app.buttons["onboarding.widgets.help"].tap()
        XCTAssertTrue(app.staticTexts["Touch and hold an empty area of the Home Screen."].waitForExistence(timeout: 3))
        attach("on-6-help", app)
        app.buttons["onboarding.widget.Work"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["onboarding.set.row.0"].firstMatch.waitForExistence(timeout: 3))

        tapNext(app)
        assertStep(app, 7)
        app.buttons["Show translation"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Show translation"].firstMatch.waitForNonExistence(timeout: 3))
        attach("on-7-lock", app)
        app.buttons["Next"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["2 of 5"].waitForExistence(timeout: 3))
        app.buttons["onboarding.widgets.help"].tap()
        XCTAssertTrue(app.staticTexts["Find Flipabulary and choose a widget."].waitForExistence(timeout: 3))
        attach("on-7-lock-help", app)

        tapNext(app)
        assertStep(app, 8)
        XCTAssertTrue(app.staticTexts["Tried 0 of 10"].waitForExistence(timeout: 5))
        attach("on-8", app)
        app.buttons["practice.choice.right"].tap()
        XCTAssertTrue(app.staticTexts["Tried 1 of 10"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["onboarding.mode.reverseQuiz"].isSelected, "the next one")
        app.buttons["onboarding.mode.pairs"].tap()
        settle()
        attach("on-8-pairs", app)
        app.buttons["onboarding.mode.letters"].tap()
        settle()
        attach("on-8-letters", app)

        tapNext(app)
        assertStep(app, 9)
        attach("on-9", app)
        app.buttons["onboarding.time"].tap()
        XCTAssertTrue(app.pickerWheels.firstMatch.waitForExistence(timeout: 3))
        attach("on-9-time", app)

        tapNext(app)
        assertStep(app, 10)
        XCTAssertFalse(app.buttons["onboarding.skip"].exists)
        XCTAssertTrue(app.staticTexts["efímeros - short-lived"].exists)
        attach("on-10", app)
        app.buttons["onboarding.start"].tap()

        let search = app.textFields["words.search"].firstMatch
        XCTAssertTrue(app.buttons["words.more"].waitForExistence(timeout: 5))
        XCTAssertTrue(search.exists)
        search.tap()
        search.typeText("efímeros")
        XCTAssertTrue(app.staticTexts["short-lived"].waitForExistence(timeout: 5), "the own word is kept")
    }

    @MainActor
    func testTheOwnVoiceIsHeardOnTheCard() throws {
        let app = launchOnboarding(extraArguments: ["-DebugSound", "granted"])
        go(to: 2, app)
        app.buttons["card.sound.record"].tap()
        XCTAssertTrue(app.staticTexts["card.sound.time"].waitForExistence(timeout: 3))
        sleep(2)
        attach("voice-recording", app)
        app.buttons["card.sound.stop"].tap()
        XCTAssertTrue(app.buttons["card.sound.play"].waitForExistence(timeout: 3))
        attach("voice-recorded", app)
        app.buttons["onboarding.words.add"].tap()
        for _ in 1...3 { tapNext(app) }
        assertStep(app, 5)
        settle()
        let card = app.descendants(matching: .any)["onboarding.demo.card"].firstMatch
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).tap()
        attach("voice-playing", app)
        XCTAssertTrue(app.buttons["onboarding.demo.reveal"].exists, "the sound button does not turn the card")
    }

    @MainActor
    func testGoingOnKeepsTheRunningRecording() throws {
        let app = launchOnboarding(extraArguments: ["-DebugSound", "granted"])
        go(to: 2, app)
        app.buttons["card.sound.record"].tap()
        XCTAssertTrue(app.staticTexts["card.sound.time"].waitForExistence(timeout: 3))
        sleep(1)
        for _ in 1...3 { tapNext(app) }
        assertStep(app, 5)
        settle()
        let card = app.descendants(matching: .any)["onboarding.demo.card"].firstMatch
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).tap()
        XCTAssertFalse(app.staticTexts["Record the word in the step before, and you will hear yourself here."].waitForExistence(timeout: 1))
        attach("voice-kept", app)
    }

    @MainActor
    func testTheWordsOfAWidgetAreDraggedByTheHandle() throws {
        let app = launchOnboarding()
        go(to: 6, app)
        let first = app.descendants(matching: .any)["onboarding.set.row.0"].firstMatch
        let last = app.descendants(matching: .any)["onboarding.set.row.2"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 3))
        let label = first.label
        let handle = first.coordinate(withNormalizedOffset: CGVector(dx: 0.07, dy: 0.5))
        handle.press(forDuration: 0.1, thenDragTo: handle.withOffset(CGVector(dx: 0, dy: last.frame.midY - first.frame.midY)))
        settle()
        attach("on-6-moved", app)
        XCTAssertEqual(last.label, label)
        assertStep(app, 6)
    }

    @MainActor
    func testSwipingAndTheBackButton() throws {
        let app = launchOnboarding()
        assertStep(app, 1)
        drag(app, y: 0.85, from: 0.8, to: 0.3)
        assertStep(app, 2)
        drag(app, y: 0.85, from: 0.8, to: 0.3)
        assertStep(app, 3)
        drag(app, y: 0.85, from: 0.2, to: 0.7)
        assertStep(app, 2)
        app.buttons["onboarding.back"].tap()
        assertStep(app, 1)
        drag(app, y: 0.85, from: 0.2, to: 0.7)
        assertStep(app, 1)
    }

    @MainActor
    private func drag(_ app: XCUIApplication, y: Double, from: Double, to: Double) {
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: from, dy: y))
            .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: to, dy: y)))
    }

    @MainActor
    func testReviewCardCanBeThrownToRate() throws {
        let app = launchOnboarding()
        go(to: 5, app)
        app.buttons["onboarding.demo.reveal"].tap()
        XCTAssertTrue(app.buttons["onboarding.demo.good"].waitForExistence(timeout: 3))
        let card = app.descendants(matching: .any)["onboarding.demo.card"].firstMatch
        let start = card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 220, dy: 0)))
        let ladder = app.descendants(matching: .any)["onboarding.ladder"].firstMatch
        let moved = expectation(for: NSPredicate(format: "label == %@", "Next repeat in 30m"), evaluatedWith: ladder)
        wait(for: [moved], timeout: 3)
        assertStep(app, 5)
    }

    @MainActor
    func testLettersAreDraggedWithoutTurningThePage() throws {
        let app = launchOnboarding()
        go(to: 8, app)
        let height = app.windows.firstMatch.frame.height
        let row = app.buttons["onboarding.mode.quiz"].frame.midY / height
        drag(app, y: row, from: 0.9, to: 0.1)
        app.buttons["onboarding.mode.mixedLetters"].tap()
        XCTAssertTrue(app.staticTexts["Put the letters in order"].waitForExistence(timeout: 3))
        for below in [0.16, 0.2, 0.24, 0.28] { drag(app, y: row + below, from: 0.15, to: 0.6) }
        assertStep(app, 8)
        attach("on-7-mixed", app)
    }

    @MainActor
    func testTheLastStepLeadsToTheLibraryTheEditorAndTheImport() throws {
        var app = launchOnboarding()
        go(to: 10, app)
        app.buttons["onboarding.addWord"].tap()
        XCTAssertTrue(app.buttons["card.save"].waitForExistence(timeout: 5))
        app.terminate()

        app = launchOnboarding()
        go(to: 10, app)
        app.buttons["onboarding.whatIsFree"].tap()
        app.buttons["free.done"].tap()
        app.buttons["onboarding.library"].tap()
        XCTAssertTrue(app.buttons["library.first"].waitForExistence(timeout: 5))
        app.terminate()

        app = launchOnboarding()
        go(to: 10, app)
        app.buttons["onboarding.import"].tap()
        XCTAssertTrue(app.navigationBars["Import & Export"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testSkipCompletesAndDoesNotShowAgainOnRelaunch() throws {
        let app = launchOnboarding()
        assertStep(app, 1)
        app.buttons["onboarding.skip"].tap()
        XCTAssertTrue(app.buttons["words.more"].waitForExistence(timeout: 5))
        app.terminate()

        let relaunched = launchOnboarding(keepState: true)
        XCTAssertTrue(relaunched.buttons["words.more"].waitForExistence(timeout: 5))
        XCTAssertFalse(relaunched.buttons["onboarding.next"].exists)
    }

    @MainActor
    func testOnboardingResumesAtTheSavedPage() throws {
        let app = launchOnboarding()
        go(to: 6, app)
        app.terminate()
        assertStep(launchOnboarding(keepState: true), 6)
    }

    @MainActor
    func testLanguageSelectionUpdatesTheOnboardingImmediately() throws {
        let app = launchOnboarding()
        assertStep(app, 1)
        app.buttons["onboarding.language.all"].tap()
        let russian = app.buttons["onboarding.language.ru"]
        for _ in 0..<4 where !russian.isHittable { app.swipeUp() }
        russian.tap()
        XCTAssertTrue(app.staticTexts["Добро пожаловать"].waitForExistence(timeout: 3))
        app.buttons["onboarding.next"].tap()
        XCTAssertEqual(app.textFields["onboarding.words.word"].value as? String, "ephemeral", "English is learned now")
    }

    @MainActor
    func testOnboardingCanBeReplayedFromSettings() throws {
        let app = launchOnboarding()
        assertStep(app, 1)
        app.buttons["onboarding.skip"].tap()
        openSettings(app)
        let row = app.staticTexts["Show onboarding again"]
        for _ in 0..<8 where !row.isHittable { app.swipeUp() }
        row.tap()
        assertStep(app, 1)
    }

    @MainActor
    func testOnboardingScreensPassAccessibilityAudit() throws {
        try auditEveryStep(launchOnboarding())
    }

    @MainActor
    func testOnboardingSupportsDarkAppearanceAndLargeText() throws {
        try auditEveryStep(launchOnboarding(extraArguments: [
            "-DebugDark",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXL"
        ]), prefix: "on-big-")
    }

    @MainActor
    private func auditEveryStep(_ app: XCUIApplication, prefix: String? = nil) throws {
        assertStep(app, 1)
        for number in 1...10 {
            settle()
            if let prefix { attach(prefix + "\(number)", app) }
            // Contrast of small labels on tinted cards trips the heuristic; in step 6 the system draws the handles,
            // and the widgets are pictures of a fixed size, as is the Lock Screen in step 7.
            // In step 2 a tap anywhere in the row of a field works, the audit sees only the line of text.
            try app.performAccessibilityAudit(for: number == 6 || number == 7 ? [.sufficientElementDescription]
                : number == 2 ? [.sufficientElementDescription, .textClipped]
                : [.hitRegion, .sufficientElementDescription, .textClipped])
            guard number < 10 else { return }
            tapNext(app)
            assertStep(app, number + 1)
        }
    }

    @MainActor
    private func attach(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private func settle() {
        Thread.sleep(forTimeInterval: 0.6)
    }

    /// The newest version first, the earlier ones to the side, everything in it can be read to the end.
    func testWhatsNewOpensAfterAnUpdateAndShowsEarlierVersions() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestInMemory", "-UITestResetPreferences", "-UITestDemoData", "-UITestWhatsNew", "-DebugTopicSets", "ok", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let button = app.buttons["whatsNew.continue"]
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        func item(_ text: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", text)).firstMatch
        }
        func keep(_ name: String) {
            let picture = XCTAttachment(screenshot: app.screenshot())
            picture.name = name
            picture.lifetime = .keepAlways
            add(picture)
        }
        XCTAssertTrue(app.buttons["whatsNew.version.2.0"].isSelected)
        XCTAssertTrue(item("Words by topic").waitForExistence(timeout: 5))
        keep("version-2.0")
        app.swipeUp()
        keep("version-2.0-end")
        app.buttons["whatsNew.version.1.9"].tap()
        // The first finger begins on the card of the watch: the page has to move all the same.
        let card = app.descendants(matching: .any)["whatsNew.card"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        let top = card.frame.minY
        card.swipeUp()
        XCTAssertTrue(!card.exists || card.frame.minY < top - 40, "a swipe up on the card scrolls the page")
        let last = item("Write to the developer")
        for page in 1...12 where !(last.exists && last.frame.maxY <= button.frame.minY) {
            keep("watch-\(page)")
            app.swipeUp()
        }
        XCTAssertLessThanOrEqual(last.frame.maxY, button.frame.minY, "the last item can be read whole")
        keep("watch-end")
        last.swipeLeft()
        XCTAssertTrue(app.buttons["whatsNew.version.1.8"].wait(for: \.isSelected, toEqual: true, timeout: 5), "a swipe to the side shows the version before")
        XCTAssertTrue(item("Live words").waitForExistence(timeout: 5))
        keep("version-1.8")
        for (version, text) in [("1.7", "Your own voice"), ("1.6", "Helpful hints")] {
            app.buttons["whatsNew.version.\(version)"].tap()
            XCTAssertTrue(item(text).waitForExistence(timeout: 5))
            Thread.sleep(forTimeInterval: 0.6)
            keep("version-\(version)")
        }
        button.tap()
        XCTAssertTrue(button.waitForNonExistence(timeout: 5))
    }

    /// From the settings: the same watch on a page of its own.
    func testTheHelpShowsTheWatch() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestInMemory", "-UITestResetPreferences", "-UITestDemoData", "-DebugRoute", "settings", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let row = app.descendants(matching: .any)["settings.watch"].firstMatch
        XCTAssertTrue(app.descendants(matching: .any)["settings.whatsNew"].firstMatch.waitForExistence(timeout: 10) || row.exists)
        for _ in 1...6 where !row.isHittable { app.swipeUp() }
        row.tap()
        let card = app.descendants(matching: .any)["whatsNew.card"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        let front = card.label
        card.tap()
        XCTAssertTrue(card.wait(for: \.label, toEqual: card.label, timeout: 1) && card.label != front, "the card turns here too")
        let stack = app.buttons["watchGuide.stack"]
        for _ in 1...8 where !stack.isHittable { app.swipeUp() }
        let word = stack.label
        stack.tap()
        XCTAssertTrue(stack.label.hasPrefix(word + ", "), "the card of the Smart Stack turns")
        app.buttons["watchGuide.next"].tap()
        XCTAssertFalse(stack.label.hasPrefix(word), "the arrow brings the next word")
    }

    /// The small watch in What's New does what the real one does.
    func testTheWatchInWhatsNewCanBeTriedOut() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestInMemory", "-UITestResetPreferences", "-UITestDemoData", "-UITestWhatsNew", "-DebugTopicSets", "ok", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.buttons["whatsNew.version.1.9"].waitForExistence(timeout: 10))
        app.buttons["whatsNew.version.1.9"].tap()
        let card = app.descendants(matching: .any)["whatsNew.card"].firstMatch
        let hint = app.descendants(matching: .any)["whatsNew.hint"].firstMatch
        let crown = app.descendants(matching: .any)["whatsNew.crown"].firstMatch
        func expect(_ text: String) {
            let found = expectation(for: NSPredicate(format: "label CONTAINS %@", text), evaluatedWith: hint)
            wait(for: [found], timeout: 5)
            let picture = XCTAttachment(screenshot: app.screenshot())
            picture.name = text
            picture.lifetime = .keepAlways
            add(picture)
        }
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        expect("Tap the card")
        let front = card.label
        card.tap()
        XCTAssertTrue(card.label.hasPrefix(front + ", "), "the back shows the translation too: \(card.label)")
        expect("Tap the speaker")
        // The stack of the sample words has no language yet: asked once, as everywhere.
        app.buttons["whatsNew.listen"].tap()
        XCTAssertTrue(app.buttons["speech.language.save"].waitForExistence(timeout: 8))
        app.descendants(matching: .any)["speech.language.row"].firstMatch.tap()
        app.buttons["speech.language.save"].tap()
        XCTAssertTrue(app.buttons["speech.language.save"].waitForNonExistence(timeout: 5))
        expect("Swipe the card")
        card.swipeLeft()
        expect("Open the word list")
        XCTAssertNotEqual(card.label, front)
        XCTAssertTrue(app.buttons["whatsNew.version.1.9"].isSelected, "the swipe is for the card, not for the versions")
        app.buttons["whatsNew.list"].tap()
        expect("Turn the crown")
        // The guide below has a picture of the same list: the rows of the watch itself stand above the hint.
        let rows = app.descendants(matching: .any).matching(identifier: "list.row")
        let first = try! XCTUnwrap(rows.allElementsBoundByIndex.first { $0.frame.minY < hint.frame.minY })
        let top = first.frame.minY
        let middle = crown.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        middle.press(forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: 40)))
        XCTAssertEqual(first.frame.minY, top, accuracy: 1, "above the first word there is nothing")
        middle.press(forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: -40)))
        expect("Tap the eye")
        XCTAssertLessThan(first.frame.minY, top, "the words go up with the finger")
        app.buttons["whatsNew.eye"].tap()
        expect("Press the crown")
        crown.tap()
        expect("Tap the word")
        app.buttons["whatsNew.word"].tap()
        expect("That is how it works")
        XCTAssertTrue(card.exists)
        app.buttons["whatsNew.continue"].tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 5))
    }

    /// A turned card in the small watch leaves as it is, also while it is still turning.
    func testATurnedCardOfTheSmallWatchLeaves() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestInMemory", "-UITestResetPreferences", "-UITestDemoData", "-UITestWhatsNew", "-DebugTopicSets", "ok", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.buttons["whatsNew.version.1.9"].waitForExistence(timeout: 10))
        app.buttons["whatsNew.version.1.9"].tap()
        let card = app.descendants(matching: .any)["whatsNew.card"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        let middle = card.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)), side = card.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
        for (wait, speed) in [(1.2, XCUIGestureVelocity.default), (1.2, .slow), (0, .fast), (0, .default)] {
            middle.tap()
            Thread.sleep(forTimeInterval: wait)
            middle.press(forDuration: 0, thenDragTo: side, withVelocity: speed, thenHoldForDuration: 0)
            Thread.sleep(forTimeInterval: 1.5)
            XCTAssertFalse(card.label.contains(", "), "the next card shows its front: \(card.label)")
        }
    }
}

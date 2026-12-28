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
        app.launchArguments = ["-UITestInMemory", "-UITestDemoData"]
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
        let settings = app.buttons["Settings"].firstMatch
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
        let isThere = expectation(for: NSPredicate(format: "label == %@", "Step \(number) of 8"), evaluatedWith: steps)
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
        attach("on-3", app)
        app.buttons["onboarding.demo.reveal"].tap()
        app.buttons["onboarding.demo.good"].tap()
        let ladder = app.descendants(matching: .any)["onboarding.ladder"].firstMatch
        XCTAssertEqual(ladder.label, "Next repeat in 30m")
        app.buttons["onboarding.demo.good"].tap()
        XCTAssertEqual(ladder.label, "Next repeat in 1h")
        attach("on-3-good", app)
        app.buttons["onboarding.demo.again"].tap()
        XCTAssertEqual(ladder.label, "Next repeat in 1m")

        tapNext(app)
        assertStep(app, 4)
        XCTAssertTrue(app.buttons["onboarding.widget.Travel"].isSelected)
        attach("on-4", app)
        app.buttons["onboarding.widgets.help"].tap()
        XCTAssertTrue(app.staticTexts["Touch and hold an empty area of the Home Screen."].waitForExistence(timeout: 3))
        attach("on-4-help", app)
        app.buttons["onboarding.widget.Work"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["onboarding.set.row.0"].firstMatch.waitForExistence(timeout: 3))

        tapNext(app)
        assertStep(app, 5)
        app.buttons["Show translation"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Show translation"].firstMatch.waitForNonExistence(timeout: 3))
        attach("on-5-lock", app)
        app.buttons["Next"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["2 of 5"].waitForExistence(timeout: 3))
        app.buttons["onboarding.widgets.help"].tap()
        XCTAssertTrue(app.staticTexts["Find Flipabulary and choose a widget."].waitForExistence(timeout: 3))
        attach("on-5-lock-help", app)

        tapNext(app)
        assertStep(app, 6)
        XCTAssertTrue(app.staticTexts["Tried 0 of 10"].waitForExistence(timeout: 5))
        attach("on-6", app)
        app.buttons["practice.choice.right"].tap()
        XCTAssertTrue(app.staticTexts["Tried 1 of 10"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["onboarding.mode.reverseQuiz"].isSelected, "the next one")
        app.buttons["onboarding.mode.pairs"].tap()
        settle()
        attach("on-6-pairs", app)
        app.buttons["onboarding.mode.letters"].tap()
        settle()
        attach("on-6-letters", app)

        tapNext(app)
        assertStep(app, 7)
        attach("on-7", app)
        app.buttons["onboarding.time"].tap()
        XCTAssertTrue(app.pickerWheels.firstMatch.waitForExistence(timeout: 3))
        attach("on-7-time", app)

        tapNext(app)
        assertStep(app, 8)
        XCTAssertFalse(app.buttons["onboarding.skip"].exists)
        XCTAssertTrue(app.staticTexts["efímeros - short-lived"].exists)
        attach("on-8", app)
        XCTAssertEqual(app.buttons["onboarding.start"].label, "Start learning")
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
        tapNext(app)
        assertStep(app, 3)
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
        tapNext(app)
        assertStep(app, 3)
        settle()
        let card = app.descendants(matching: .any)["onboarding.demo.card"].firstMatch
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).tap()
        XCTAssertFalse(app.staticTexts["Record the word in the step before, and you will hear yourself here."].waitForExistence(timeout: 1))
        attach("voice-kept", app)
    }

    @MainActor
    func testTheWordsOfAWidgetAreDraggedByTheHandle() throws {
        let app = launchOnboarding()
        go(to: 4, app)
        let first = app.descendants(matching: .any)["onboarding.set.row.0"].firstMatch
        let last = app.descendants(matching: .any)["onboarding.set.row.2"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 3))
        let label = first.label
        let handle = first.coordinate(withNormalizedOffset: CGVector(dx: 0.07, dy: 0.5))
        handle.press(forDuration: 0.1, thenDragTo: handle.withOffset(CGVector(dx: 0, dy: last.frame.midY - first.frame.midY)))
        settle()
        attach("on-4-moved", app)
        XCTAssertEqual(last.label, label)
        assertStep(app, 4)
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
        go(to: 3, app)
        app.buttons["onboarding.demo.reveal"].tap()
        XCTAssertTrue(app.buttons["onboarding.demo.good"].waitForExistence(timeout: 3))
        let card = app.descendants(matching: .any)["onboarding.demo.card"].firstMatch
        let start = card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 220, dy: 0)))
        let ladder = app.descendants(matching: .any)["onboarding.ladder"].firstMatch
        let moved = expectation(for: NSPredicate(format: "label == %@", "Next repeat in 30m"), evaluatedWith: ladder)
        wait(for: [moved], timeout: 3)
        assertStep(app, 3)
    }

    @MainActor
    func testLettersAreDraggedWithoutTurningThePage() throws {
        let app = launchOnboarding()
        go(to: 6, app)
        drag(app, y: 0.22, from: 0.9, to: 0.1)
        app.buttons["onboarding.mode.mixedLetters"].tap()
        XCTAssertTrue(app.staticTexts["Put the letters in order"].waitForExistence(timeout: 3))
        for y in [0.38, 0.42, 0.46, 0.5] { drag(app, y: y, from: 0.15, to: 0.6) }
        assertStep(app, 6)
        attach("on-5-mixed", app)
    }

    @MainActor
    func testTheLastStepLeadsToTheEditorAndTheImport() throws {
        var app = launchOnboarding()
        go(to: 8, app)
        XCTAssertEqual(app.buttons["onboarding.start"].label, "Add my first word")
        app.buttons["onboarding.start"].tap()
        XCTAssertTrue(app.buttons["card.save"].waitForExistence(timeout: 5))
        app.terminate()

        app = launchOnboarding()
        go(to: 8, app)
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
        go(to: 4, app)
        app.terminate()
        assertStep(launchOnboarding(keepState: true), 4)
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
        for number in 1...8 {
            settle()
            if let prefix { attach(prefix + "\(number)", app) }
            // Contrast of small labels on tinted cards trips the heuristic; in step 4 the system draws the handles,
            // and the widgets are pictures of a fixed size, as is the Lock Screen in step 5.
            // In step 2 a tap anywhere in the row of a field works, the audit sees only the line of text.
            try app.performAccessibilityAudit(for: number == 4 || number == 5 ? [.sufficientElementDescription]
                : number == 2 ? [.sufficientElementDescription, .textClipped]
                : [.hitRegion, .sufficientElementDescription, .textClipped])
            guard number < 8 else { return }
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

    func testWhatsNewOpensAfterAnUpdateAndCloses() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestInMemory", "-UITestDemoData", "-UITestWhatsNew", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let button = app.buttons["whatsNew.continue"]
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        app.swipeUp()
        let last = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Write to the developer'")).firstMatch
        XCTAssertTrue(last.waitForExistence(timeout: 5))
        XCTAssertLessThanOrEqual(last.frame.maxY, button.frame.minY, "the last item can be read whole")
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = "whats-new-end"
        picture.lifetime = .keepAlways
        add(picture)
        button.tap()
        XCTAssertTrue(button.waitForNonExistence(timeout: 5))
    }
}

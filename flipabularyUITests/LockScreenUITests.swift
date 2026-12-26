import XCTest

/// Live words on the real Lock Screen of the simulator, and the way there through the app.
final class LockScreenUITests: XCTestCase {
    private var app: XCUIApplication!
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// A failed test must not leave the next one behind the Lock Screen.
    override func tearDown() async throws {
        await MainActor.run {
            XCUIDevice.shared.appearance = .light
            app?.activate()
        }
    }

    @MainActor
    private func open(_ arguments: String...) {
        app = XCUIApplication()
        app.launchArguments = [
            "-UITestInMemory", "-UITestDemoData", "-UITestResetPreferences", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"
        ] + arguments
        app.launch()
        // With a card on the Lock Screen iOS may start a newly installed app itself, without these arguments.
        if !app.buttons["lock.live"].exists, app.buttons["onboarding.skip"].waitForExistence(timeout: 2) {
            app.terminate()
            Thread.sleep(forTimeInterval: 2)
            app.launch()
        }
    }

    @MainActor
    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private func choose(_ row: String, _ value: String) {
        let menu = app.buttons[row].firstMatch
        for _ in 0..<4 where !menu.isHittable { app.swipeUp(velocity: .slow) }
        menu.tap()
        app.buttons[value].firstMatch.tap()
    }

    /// The first press turns the screen off, the second one shows the Lock Screen.
    @MainActor
    private func lock() {
        let press = NSSelectorFromString("pressLockButton")
        XCUIDevice.shared.perform(press)
        Thread.sleep(forTimeInterval: 1.5)
        shot("dimmed")
        XCUIDevice.shared.perform(press)
        Thread.sleep(forTimeInterval: 2.5)
    }

    /// Our widgets on the Home Screen have a button "Next" too; the one of the island begins higher.
    @MainActor
    private var islandNext: XCUIElement? {
        springboard.buttons.matching(identifier: "Next").allElementsBoundByIndex.first { $0.exists && $0.frame.minY < 14 + 160 }
    }

    /// iOS closes the island by itself after some seconds.
    @MainActor
    private func openIsland() {
        guard islandNext == nil else { return }
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: -75, dy: 32)).press(forDuration: 1.2)
        let isOpen = NSPredicate { [self] _, _ in MainActor.assumeIsolated { islandNext != nil } }
        wait(for: [expectation(for: isOpen, evaluatedWith: nil)], timeout: 5)
        Thread.sleep(forTimeInterval: 0.6)
    }

    /// A tap during the way back to the app would be lost.
    @MainActor
    private func unlock() {
        app.activate()
        Thread.sleep(forTimeInterval: 1.5)
    }

    /// Next and the translation work on the Lock Screen, and the end takes the card away.
    @MainActor
    func testLiveWordsOnTheLockScreen() {
        open("-DebugRoute", "lockLive")
        let end = app.buttons["lock.live.end"], start = app.buttons["lock.live.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 8) || end.exists)
        if end.exists { end.tap() }
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        XCTAssertTrue(end.waitForExistence(timeout: 8))
        shot("live-running")

        lock()
        shot("lock-1-covered")
        let next = springboard.buttons["Next"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        let place = springboard.staticTexts.matching(NSPredicate(format: "label ENDSWITH ' of 4'")).firstMatch
        let first = place.label
        springboard.buttons["Show translation"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 1.5)
        shot("lock-1-open")
        next.tap()
        // iOS needs a moment to wake the app, on a busy Mac more than a second.
        let isNext = expectation(for: NSPredicate(format: "label != %@", first), evaluatedWith: place)
        wait(for: [isNext], timeout: 8)
        shot("lock-1-next")

        unlock()
        XCTAssertTrue(end.waitForExistence(timeout: 8))
        end.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
    }

    /// A change in the app reaches the card at once.
    @MainActor
    func testFourWordsAndColor() {
        open("-DebugRoute", "lockLive")
        let end = app.buttons["lock.live.end"], start = app.buttons["lock.live.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 8) || end.exists)
        if !end.exists { start.tap() }
        XCTAssertTrue(end.waitForExistence(timeout: 8))
        choose("lock.count", "4")
        let mint = app.buttons["Mint"].firstMatch
        for _ in 0..<4 where !mint.isHittable { app.swipeUp(velocity: .slow) }
        mint.tap()
        Thread.sleep(forTimeInterval: 2)
        shot("color-pairs")

        lock()
        XCTAssertTrue(springboard.staticTexts["1–4 of 4"].waitForExistence(timeout: 5))
        shot("lock-4-covered")
        springboard.buttons["Show all translations"].firstMatch.tap()
        XCTAssertTrue(springboard.buttons["Hide"].waitForExistence(timeout: 4))
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertTrue(springboard.buttons["Hide"].exists, "nothing covers the translations again")
        shot("lock-4-open")
        // Every color has a dark half. iOS does not tell the card its appearance. The buttons bring it along where
        // iOS tells the app in the background (seen on iPhone 18 Pro, not on iPhone 17), else the next opening of the app does.
        for (appearance, name) in [(XCUIDevice.Appearance.dark, "lock-4-dark"), (.light, "lock-4-light-again")] {
            XCUIDevice.shared.appearance = appearance
            Thread.sleep(forTimeInterval: 1.5)
            springboard.buttons["Next"].firstMatch.tap()
            XCTAssertTrue(springboard.buttons["Show all translations"].waitForExistence(timeout: 4))
            Thread.sleep(forTimeInterval: 1)
            shot(name)
            springboard.buttons["Show all translations"].firstMatch.tap()
            XCTAssertTrue(springboard.buttons["Hide"].waitForExistence(timeout: 4))
        }

        unlock()
        for _ in 0..<4 where !end.isHittable { app.swipeDown() }
        end.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
    }

    /// iOS cuts off what is lower than 160 points in the opened Dynamic Island.
    @MainActor
    func testDynamicIslandShowsEverything() throws {
        open("-DebugRoute", "lockLive")
        let end = app.buttons["lock.live.end"], start = app.buttons["lock.live.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 8) || end.exists)
        if !end.exists { start.tap() }
        XCTAssertTrue(end.waitForExistence(timeout: 8))
        for (count, reveal) in [("1", "Show translation"), ("2", "Show all translations"), ("4", "Show all translations")] {
            choose("lock.count", count)
            Thread.sleep(forTimeInterval: 1.5)
            XCUIDevice.shared.press(.home)
            Thread.sleep(forTimeInterval: 1.5)
            openIsland()
            let eye = springboard.buttons[reveal].firstMatch
            shot("island-\(count)-covered")
            // The island begins 14 points below the edge; its lower corners need some room too.
            XCTAssertLessThanOrEqual(try XCTUnwrap(islandNext).frame.maxY, 14 + 160 - 10, "\(count) words")
            eye.tap()
            XCTAssertTrue(eye.waitForNonExistence(timeout: 5), "the translation is there")
            openIsland()
            shot("island-\(count)-open")
            try XCTUnwrap(islandNext).tap()
            Thread.sleep(forTimeInterval: 1)
            openIsland()
            if !eye.waitForExistence(timeout: 4) { openIsland() }
            XCTAssertTrue(eye.waitForExistence(timeout: 4), "the next word is covered")
            unlock()
        }
        for _ in 0..<4 where !end.isHittable { app.swipeDown() }
        end.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
    }

    /// iOS takes the chosen days, and switching the schedule off takes them back.
    @MainActor
    func testSchedule() throws {
        guard #available(iOS 26, *) else { throw XCTSkip("iOS 18 starts through the Shortcuts app") }
        open("-DebugRoute", "lockSchedule")
        let toggle = app.switches["lock.schedule.on"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 8))
        toggle.switches.firstMatch.exists ? toggle.switches.firstMatch.tap() : toggle.tap()
        let planned = app.staticTexts.matching(NSPredicate(format: "label ==[c] 'Planned'")).firstMatch
        XCTAssertTrue(planned.waitForExistence(timeout: 8))
        shot("schedule-on")
        toggle.switches.firstMatch.exists ? toggle.switches.firstMatch.tap() : toggle.tap()
        XCTAssertTrue(planned.waitForNonExistence(timeout: 8))
    }

    /// An empty stack says so instead of offering a start that does nothing. The example has the colors of iOS, not of the app.
    @MainActor
    func testEmptyStackAndColorsOfTheSystem() {
        open("-DebugRoute", "lockLive", "-DebugDark")
        let start = app.buttons["lock.live.start"], end = app.buttons["lock.live.end"]
        // A card of an earlier test may still run.
        if end.waitForExistence(timeout: 2) { end.tap() }
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        shot("app-dark-ios-light")
        let source = app.buttons["lock.source"].firstMatch
        for _ in 0..<4 where !source.isHittable { app.swipeUp(velocity: .slow) }
        source.tap()
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Spanish B1'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["lock.problem.action"].waitForExistence(timeout: 5))
        XCTAssertFalse(start.exists)
        shot("empty-stack")
        app.buttons["lock.problem.action"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'All words'")).firstMatch.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
    }

    @MainActor
    func testWayThroughTheMenu() {
        open()
        app.buttons["words.more"].firstMatch.tap()
        shot("menu")
        app.buttons["Lock Screen"].firstMatch.tap()
        app.buttons["lock.underClock"].firstMatch.tap()
        choose("lock.interval", "Never")
        XCTAssertTrue(app.buttons["lock.word"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["lock.count"].exists)
        app.buttons["lock.word"].firstMatch.tap()
        app.textFields["lock.word.search"].firstMatch.tap()
        app.typeText("ubiq")
        shot("word-choice")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'ubiquitous'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["lock.word"].firstMatch.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["lock.word"].firstMatch.label.contains("ubiquitous"))
        shot("word-stays")
    }
}

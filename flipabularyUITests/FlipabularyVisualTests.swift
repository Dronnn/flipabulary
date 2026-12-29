import XCTest

final class FlipabularyVisualTests: XCTestCase {
    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-UITestInMemory", "-UITestDemoData", "-UITestResetPreferences",
            "-DebugSupportPreview",
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US"
        ]
        app.launch()
        return app
    }

    @MainActor
    private func attach(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Over the list of stacks: the settings of the app hold nothing about one stack.
    @MainActor
    private func openStackSettings(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["words.more"].waitForExistence(timeout: 5))
        app.buttons["words.more"].tap()
        app.buttons["Stacks"].firstMatch.tap()
        let settings = app.buttons["Settings for My words"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        XCTAssertTrue(app.navigationBars["Stack settings"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func openSettings(_ app: XCUIApplication) {
        app.buttons["words.more"].tap()
        app.buttons["App settings"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 3))
    }

    @MainActor
    private func captureStackSettings(_ app: XCUIApplication) {
        openStackSettings(app)
        attach("stack-settings", app)
        let rules = app.buttons["stack.rules"]
        for _ in 0..<5 where !rules.isHittable { app.swipeUp() }
        rules.tap()
        XCTAssertTrue(app.navigationBars["Learning rules"].waitForExistence(timeout: 3))
        attach("learning-rules", app)
        app.buttons["Close"].firstMatch.tap()
        back(app)
        back(app)
    }

    @MainActor
    private func back(_ app: XCUIApplication) {
        let button = app.navigationBars.buttons.element(boundBy: 0)
        if button.exists { button.tap() }
    }

    @MainActor
    func testCaptureReviewPresentation() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["words.due"].waitForExistence(timeout: 5))
        app.buttons["words.review"].tap()
        XCTAssertTrue(app.buttons["review.reveal"].waitForExistence(timeout: 5))
        attach("review-front", app)

        app.buttons["review.reveal"].tap()
        XCTAssertTrue(app.buttons["review.good"].waitForExistence(timeout: 3))
        attach("review-back", app)
    }

    /// The main screens with the largest text: nothing that has to be read or tapped may be missing.
    @MainActor
    func testCaptureLargestText() throws {
        let screens = [
            ("words", "words.add", []),
            ("review", "review.good", ["-DebugRoute", "review", "-DebugReveal"]),
            ("cram", "practice.start", ["-DebugRoute", "practice"]),
            ("quiz", "practice.dontKnow", ["-DebugRoute", "practice", "-DebugPracticeModes", "quiz"]),
            ("letters", "practice.check", ["-DebugRoute", "practice", "-DebugPracticeModes", "letters"]),
            ("stack", "stack.practice", ["-DebugRoute", "stackSettings"]),
            ("settings", "settings.appearance.dark", ["-DebugRoute", "settings"])
        ]
        for (name, button, arguments) in screens {
            let app = XCUIApplication()
            app.launchArguments = [
                "-UITestInMemory", "-UITestDemoData", "-UITestResetPreferences",
                "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
            ] + arguments
            app.launch()
            let element = app.buttons[button]
            XCTAssertTrue(element.waitForExistence(timeout: 8), name)
            XCTAssertTrue(element.isHittable, name)
            attach("largest-\(name)", app)
        }
    }

    /// iPad and an open iPhone Duo, upright and on the side: what answers the question is in sight without scrolling.
    @MainActor
    func testCaptureWideScreens() throws {
        let device = XCUIDevice.shared
        try XCTSkipIf(device.hinge == nil && UIDevice.current.userInterfaceIdiom == .phone, "needs an iPad or an iPhone Duo")
        device.hinge?.angle = .pi
        defer {
            device.orientation = .portrait
            device.hinge?.angle = 0
        }
        let screens = [
            ("words", "words.review", []),
            ("question", "review.reveal", ["-DebugRoute", "review"]),
            ("answer", "review.good", ["-DebugRoute", "review", "-DebugReveal"]),
            ("long", "review.good", ["-DebugRoute", "review", "-DebugReveal", "-DebugLongPhrase"]),
            ("quiz", "practice.dontKnow", ["-DebugRoute", "practice", "-DebugPracticeModes", "quiz"]),
            ("letters", "practice.check", ["-DebugRoute", "practice", "-DebugPracticeModes", "letters"])
        ]
        for (name, button, arguments) in screens {
            let app = XCUIApplication()
            app.launchArguments = [
                "-UITestInMemory", "-UITestDemoData", "-UITestResetPreferences",
                "-AppleLanguages", "(en)", "-AppleLocale", "en_US"
            ] + arguments
            app.launch()
            for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
                device.orientation = orientation
                Thread.sleep(forTimeInterval: 2)
                let title = "wide-\(name)-\(orientation.isLandscape ? "side" : "upright")"
                let element = app.buttons[button]
                XCTAssertTrue(element.waitForExistence(timeout: 8), title)
                let window = app.windows.firstMatch.frame
                XCTAssertLessThanOrEqual(element.frame.maxY, window.maxY, title)
                XCTAssertTrue(element.isHittable, title)
                attach(title, app)
            }
        }
    }

    @MainActor
    func testCaptureDarkAppearance() throws {
        let app = launch()
        XCTAssertTrue(app.staticTexts["Words"].waitForExistence(timeout: 5))
        openSettings(app)
        app.buttons["settings.appearance.dark"].tap()
        XCTAssertTrue(app.buttons["settings.appearance.dark"].isSelected)
        attach("settings", app)
        back(app)
        attach("words", app)
        try app.performAccessibilityAudit(for: [.contrast, .hitRegion, .sufficientElementDescription, .textClipped])

        app.buttons["words.add"].tap()
        XCTAssertTrue(app.textFields["card.word"].waitForExistence(timeout: 3))
        attach("editor", app)
        app.buttons["card.close"].tap()

        XCTAssertTrue(app.buttons["words.due"].waitForExistence(timeout: 5))
        app.buttons["words.review"].tap()
        XCTAssertTrue(app.buttons["review.reveal"].waitForExistence(timeout: 5))
        attach("review-front", app)
        app.buttons["review.reveal"].tap()
        XCTAssertTrue(app.buttons["review.good"].waitForExistence(timeout: 3))
        attach("review-back", app)

        app.buttons["review.close"].tap()
        let end = app.sheets.buttons["End session"]
        if end.waitForExistence(timeout: 2) { end.tap() }
        if app.buttons["review.done"].exists {
            app.buttons["review.done"].tap()
        } else {
            app.buttons["Done"].tap()
        }
        XCTAssertTrue(app.buttons["words.add"].waitForExistence(timeout: 5))

        app.buttons["words.more"].tap()
        app.buttons["Widgets"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Widgets"].waitForExistence(timeout: 3))
        attach("widget-config", app)
        back(app)

        captureStackSettings(app)
        openSettings(app)
        app.staticTexts["Support Flipabulary"].tap()
        XCTAssertTrue(app.navigationBars["Support"].waitForExistence(timeout: 5))
        attach("support", app)
        app.buttons["Close"].tap()
        back(app)
    }

    @MainActor
    func testCaptureAppScreens() throws {
        let app = launch()
        XCTAssertTrue(app.staticTexts["Words"].waitForExistence(timeout: 5))
        attach("words", app)

        app.buttons["words.add"].tap()
        XCTAssertTrue(app.textFields["card.word"].waitForExistence(timeout: 3))
        attach("editor", app)
        app.buttons["card.close"].tap()

        app.buttons["words.more"].tap()
        app.buttons["Widgets"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Widgets"].waitForExistence(timeout: 3))
        attach("widget-config", app)
        back(app)

        captureStackSettings(app)
        openSettings(app)
        attach("settings", app)

        app.staticTexts["Import & Export"].tap()
        XCTAssertTrue(app.navigationBars["Import & Export"].waitForExistence(timeout: 3))
        attach("import-export", app)
        try app.performAccessibilityAudit(for: [.contrast, .hitRegion, .sufficientElementDescription, .textClipped])
        back(app)

        app.staticTexts["Local notifications that respect your review workload."].tap()
        XCTAssertTrue(app.navigationBars["Reminders"].waitForExistence(timeout: 3))
        attach("reminders", app)
        back(app)

        app.staticTexts["Support Flipabulary"].tap()
        XCTAssertTrue(app.navigationBars["Support"].waitForExistence(timeout: 5))
        attach("support", app)
        app.buttons["Close"].tap()

        back(app)
        app.buttons["words.more"].tap()
        app.buttons["Stacks"].tap()
        XCTAssertTrue(app.navigationBars["Stacks"].waitForExistence(timeout: 3))
        attach("stacks", app)
    }
}

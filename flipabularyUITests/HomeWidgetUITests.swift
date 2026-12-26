import XCTest

/// The widgets as they stand on the Home Screen, put there from the gallery.
final class HomeWidgetUITests: XCTestCase {
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    /// Widgets of an earlier test stand where the next one presses and swipes.
    @MainActor
    override func setUp() async throws {
        removeWidgets()
    }

    @MainActor
    override func tearDown() async throws {
        removeWidgets()
    }

    /// A widget is an icon with the name of its app as well, only larger.
    @MainActor
    private func removeWidgets() {
        XCUIDevice.shared.press(.home)
        XCUIDevice.shared.press(.home)
        sleep(1)
        for _ in 0..<12 {
            let widgets = springboard.icons.matching(NSPredicate(format: "label == 'Flipabulary'")).allElementsBoundByIndex
            guard let widget = widgets.first(where: { $0.isHittable && $0.frame.height > 120 }) else { return }
            widget.press(forDuration: 1.5)
            let remove = springboard.buttons["Remove Widget"].firstMatch
            guard remove.waitForExistence(timeout: 4) else { return XCTFail("the menu of a widget has no Remove Widget") }
            remove.tap()
            let confirm = springboard.alerts.buttons["Remove"].firstMatch
            if confirm.waitForExistence(timeout: 4) { confirm.tap() }
            sleep(1)
        }
    }

    private func picture(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    @MainActor
    private func openLibrary() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestInMemory", "-UITestDemoData", "-UITestResetPreferences", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        sleep(3)
        XCUIDevice.shared.press(.home)
        sleep(1)
    }

    /// The page is the place of the widget in the gallery, all sizes of all widgets one after another.
    @MainActor
    private func addWidget(named name: String, size: Int) {
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72)).press(forDuration: 2)
        // A page full of widgets: the press opens the menu of one.
        let menu = springboard.buttons["Edit Home Screen"].firstMatch
        if menu.waitForExistence(timeout: 1) { menu.tap() }
        let edit = springboard.buttons["Edit"].firstMatch
        if edit.waitForExistence(timeout: 4) { edit.tap() }
        let add = springboard.buttons["Add Widget"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 4))
        add.tap()
        let search = springboard.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 6))
        search.tap()
        search.typeText("Flipabulary")
        let row = springboard.collectionViews.cells.containing(NSPredicate(format: "label CONTAINS[c] 'flipabulary'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        let title = springboard.staticTexts[name].firstMatch
        for _ in 0..<12 where !title.isHittable { springboard.swipeLeft(); usleep(600_000) }
        for _ in 0..<size { springboard.swipeLeft(); usleep(600_000) }
        XCTAssertTrue(title.waitForExistence(timeout: 3), name)
        springboard.buttons.matching(NSPredicate(format: "label CONTAINS 'Add Widget'")).firstMatch.tap()
        let done = springboard.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: 3) { done.tap() } else { XCUIDevice.shared.press(.home) }
        sleep(1)
    }

    /// The simulator may stop drawing a widget in the middle of its animation, so the text VoiceOver reads is what counts.
    @MainActor
    func testCardTurnsAndGoesOn() {
        continueAfterFailure = false
        openLibrary()
        addWidget(named: "Word card", size: 1)
        let turn = springboard.buttons["Turn over"].firstMatch
        XCTAssertTrue(turn.waitForExistence(timeout: 8))
        let back = springboard.descendants(matching: .any).matching(NSPredicate(format: "label MATCHES %@", "[a-z]+, [а-яё, ]+")).firstMatch
        XCTAssertFalse(back.exists, "the card starts with its front")
        picture("card front")
        turn.tap()
        XCTAssertTrue(back.waitForExistence(timeout: 8), "the translation is shown")
        picture("card back")
        let word = String(back.label.prefix { $0 != "," })
        springboard.buttons["Next"].firstMatch.tap()
        XCTAssertTrue(back.waitForNonExistence(timeout: 8), "the next word shows its front")
        let others = ["ephemeral", "resilient", "ambiguous", "ubiquitous", "mitigate"].filter { $0 != word }
        XCTAssertTrue(others.contains { springboard.descendants(matching: .any)[$0].exists }, "another word is shown")
        picture("card next")
    }

    /// A widget drawn for the first time with the translation open: no turn has run yet, only the picture tells whether one side shows through.
    @MainActor
    func testANewCardStartsWithTheOpenSide() {
        continueAfterFailure = false
        openLibrary()
        addWidget(named: "Word card", size: 1)
        let turn = springboard.buttons["Turn over"].firstMatch
        XCTAssertTrue(turn.waitForExistence(timeout: 8))
        turn.tap()
        sleep(2)
        addWidget(named: "Word card", size: 0)
        sleep(2)
        picture("card new back")
    }

    @MainActor
    func testListCountdownAndSummary() {
        continueAfterFailure = false
        openLibrary()
        addWidget(named: "Next review", size: 0)
        addWidget(named: "Vocabulary summary", size: 0)
        addWidget(named: "Word list", size: 1)
        sleep(3)
        picture("home")
    }

    /// What a long press on the widget lets the learner choose.
    @MainActor
    func testWidgetsAreSetUpOnTheHomeScreen() {
        continueAfterFailure = false
        openLibrary()
        for (name, choices) in [("Next review", ["Source", "Remind me"]), ("Word card", ["Source", "Look"]), ("Word list", ["Source", "Look"])] {
            addWidget(named: name, size: 0)
            // The newest widget stands first.
            springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.17)).press(forDuration: 1.5)
            let edit = springboard.buttons["Edit Widget"].firstMatch
            XCTAssertTrue(edit.waitForExistence(timeout: 5))
            edit.tap()
            for choice in choices {
                XCTAssertTrue(
                    springboard.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", choice)).firstMatch.waitForExistence(timeout: 5),
                    "\(name): \(choice)"
                )
            }
            sleep(1)
            picture("edit \(name)")
            XCUIDevice.shared.press(.home)
            sleep(2)
        }
    }
}

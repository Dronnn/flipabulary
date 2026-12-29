import XCTest

/// What 2.0 brought is shown, can be tried at once and leads to the real thing.
final class IntroUITests: XCTestCase {
    private var app = XCUIApplication()

    override func setUp() { continueAfterFailure = false }

    @MainActor
    private func launch(_ arguments: [String]) {
        app = XCUIApplication()
        app.launchArguments = ["-UITestInMemory", "-UITestResetPreferences", "-UITestDemoData", "-DebugTopicSets", "ok", "-DebugSound", "granted"]
        let extra = ProcessInfo.processInfo.environment["SCREENS_ARGS"].map { $0.split(separator: " ").map(String.init) }
        app.launchArguments += extra ?? ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchArguments += arguments
        app.launch()
    }

    @MainActor
    private func shot(_ name: String, after wait: TimeInterval = 0.6) {
        Thread.sleep(forTimeInterval: wait)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    private func any(_ name: String) -> XCUIElement { app.descendants(matching: .any)[name].firstMatch }

    /// Every two cards until all pairs are found.
    @MainActor
    private func playTheSample() {
        let cards = app.buttons.matching(identifier: "taste.card")
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 8))
        XCTAssertEqual(cards.count, 6)
        for first in 0..<6 {
            for second in (first + 1)..<6 where !any("taste.again").exists {
                cards.element(boundBy: first).tap()
                cards.element(boundBy: second).tap()
                Thread.sleep(forTimeInterval: 1.6)
            }
        }
        XCTAssertTrue(any("taste.again").waitForExistence(timeout: 5))
    }

    @MainActor
    func testWhatsNewCanBePlayedAndLeadsToTheGames() {
        launch(["-UITestWhatsNew"])
        XCTAssertTrue(any("whatsNew.continue").waitForExistence(timeout: 10))
        shot("new-1")
        playTheSample()
        shot("new-2-played")
        for page in 3...6 {
            app.swipeUp()
            shot("new-\(page)")
        }
        for _ in 0..<5 { app.swipeDown() }
        any("whatsNew.games").tap()
        XCTAssertTrue(any("games.results").waitForExistence(timeout: 8) || app.navigationBars.firstMatch.waitForExistence(timeout: 2))
        shot("new-7-games")
    }

    @MainActor
    func testTheOnboardingHasTheGames() {
        launch(["-UITestOnboarding"])
        let next = any("onboarding.next")
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        var pages = 0
        while !any("onboarding.practice.games").exists, pages < 12 {
            pages += 1
            shot("intro-\(pages)")
            next.tap()
            Thread.sleep(forTimeInterval: 0.6)
        }
        shot("intro-cram")
        any("onboarding.practice.games").tap()
        playTheSample()
        shot("intro-games")
        next.tap()
        shot("intro-after")
    }
}

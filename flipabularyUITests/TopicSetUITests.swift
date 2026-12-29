import XCTest

/// Words by topic from the first launch to the review, with a service and a store inside the app.
final class TopicSetUITests: XCTestCase {
    private var app = XCUIApplication()

    override func setUp() { continueAfterFailure = false }

    @MainActor
    private func launch(_ state: String, _ arguments: [String] = [], demo: Bool = true) {
        app = XCUIApplication()
        app.launchArguments = ["-UITestInMemory", "-UITestResetPreferences", "-DebugTopicSets", state]
        if demo { app.launchArguments.append("-UITestDemoData") }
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
        let element = any(name)
        XCTAssertTrue(element.waitForExistence(timeout: 8), name, line: line)
        for _ in 0..<16 where !element.isHittable { app.swipeUp(velocity: 500) }
        element.tap()
    }

    @MainActor
    private func see(_ name: String, line: UInt = #line) {
        XCTAssertTrue(any(name).waitForExistence(timeout: 10), name, line: line)
    }

    /// From the stacks: always a new one, nothing to choose.
    @MainActor
    func testANewStackFromTheStacks() {
        launch("ok", ["-DebugTopicSetsOpen", "-DebugRoute", "stacks"])
        tap("stacks.topic")
        see("topic.place")
        any("topic.text").tap()
        any("topic.text").typeText("Fishing")
        shot("B2-request")
        tap("topic.get")
        if any("topic.language.search").waitForExistence(timeout: 2) {
            tap("topic.language.es")
            tap("topic.get")
        }
        see("topic.save")
        XCTAssertTrue(any("topic.stack.fixed").exists)
        XCTAssertFalse(any("topic.stack").exists)
        shot("B3-list")
        tap("topic.save")
        see("topic.review")
    }

    /// Everything of a stack made by topic is repeated.
    @MainActor
    func testMoreWordsOnTheTopic() {
        launch("ok", ["-DebugTopicSetsOpen", "-DebugRoute", "topicDone"])
        see("words.moreOnTopic")
        shot("D2-words")
        tap("words.moreOnTopic")
        see("topic.place")
        XCTAssertFalse((any("topic.text").value as? String ?? "").isEmpty)
        shot("D3-request")
        tap("topic.get")
        see("topic.save")
        XCTAssertTrue(any("topic.stack.fixed").exists)
        shot("D4-list")
        tap("topic.save")
        see("topic.done")
        shot("D5-saved")
        tap("topic.done")
        see("words.moreOnTopic")
    }

    /// The first set of a new learner: topic, language, age, consent, list, saving, review.
    @MainActor
    func testFromAnEmptyListToTheReview() {
        launch("ok", demo: false)
        see("words.empty.topic")
        shot("01-empty")
        tap("words.empty.topic")
        see("topic.text")
        XCTAssertFalse(app.buttons["topic.get"].isEnabled)
        shot("03-request-empty")
        tap("topic.kind.phrases")
        shot("03a-phrases")
        tap("topic.kind.words")
        any("topic.text").tap()
        any("topic.text").typeText("A trip: hotel, restaurant, transport")
        shot("03-request-typing")
        // Asked for the language nobody has chosen yet.
        tap("topic.get")
        see("topic.language.search")
        shot("03b-languages")
        any("topic.language.search").tap()
        any("topic.language.search").typeText("Spanish")
        tap("topic.language.es")
        XCTAssertTrue(any("topic.language.search").waitForNonExistence(timeout: 5))
        shot("03-request")
        tap("topic.get")
        see("topic.age.adult")
        shot("04-age")
        tap("topic.age.adult")
        see("topic.agree")
        shot("05-consent")
        tap("topic.agree")
        see("topic.save")
        shot("07-list")
        any("topic.tick").tap()
        shot("07-list-19")
        tap("topic.stack")
        shot("07-stack-menu")
        tap("topic.stack.new")
        app.buttons.matching(identifier: "topic.row").element(boundBy: 1).tap()
        see("topic.edit.done")
        shot("08-edit")
        tap("topic.edit.close")
        tap("topic.add")
        see("topic.edit.done")
        tap("topic.edit.done")
        shot("08-new-errors")
        any("topic.edit.word").tap()
        any("topic.edit.word").typeText("hostel")
        any("topic.edit.translation").tap()
        any("topic.edit.translation").typeText("хостел")
        tap("topic.edit.done")
        see("topic.save")
        shot("07d-end")
        XCTAssertTrue(app.buttons["topic.save"].label.contains("20"), app.buttons["topic.save"].label)
        tap("topic.save")
        see("topic.review")
        shot("09-saved")
        tap("topic.review")
        XCTAssertTrue(any("review.card").waitForExistence(timeout: 8))
        shot("09-review")
    }

    @MainActor
    func testAListIsKeptUntilItIsSavedOrThrownAway() {
        launch("ok", ["-DebugTopicSetsOpen", "-DebugTopicSetsReady", "-DebugRoute", "topic"])
        tap("topic.kind.phrases")
        tap("topic.get")
        see("topic.save")
        XCTAssertTrue(any("topic.row").label.contains("to cost an arm and a leg"), any("topic.row").label)
        XCTAssertTrue(any("topic.count").label.contains("3"), any("topic.count").label)
        shot("07c-phrases")
        tap("topic.close")
        shot("07-close")
        tap("topic.keep")
        see("words.add")
        tap("words.add")
        shot("02-menu")
        tap("words.add.topic")
        see("topic.save")
        XCTAssertTrue(any("topic.count").label.contains("3"), any("topic.count").label)
        tap("topic.close")
        tap("topic.discard")
        see("words.add")
        tap("words.add")
        tap("words.add.topic")
        see("topic.text")
        see("topic.left")
        XCTAssertTrue(any("topic.left").label.contains("2"), any("topic.left").label)
    }

    @MainActor
    func testChildrenAndParents() {
        launch("ok", ["-DebugTopicSetsReady", "-DebugRoute", "topic"])
        tap("topic.get")
        tap("topic.age.teen")
        see("topic.parent.ask")
        shot("04b-parent")
        tap("topic.parent.ask")
        see("topic.parent.leave")
        shot("04d-waiting")
        tap("topic.parent.leave")
        see("words.add")
        launch("ok", ["-DebugTopicSetsReady", "-DebugRoute", "topic"])
        tap("topic.get")
        tap("topic.age.child")
        see("topic.import")
        shot("04a-child")
        tap("topic.addWord")
        see("card.save")
    }

    @MainActor
    func testTroubles() {
        launch("offline", ["-DebugTopicSetsOpen", "-DebugTopicSetsReady", "-DebugRoute", "topic"])
        tap("topic.get")
        see("topic.retry")
        shot("10a-offline")
        for (state, button) in [("senseless", "topic.change"), ("down", "topic.retry"), ("month", "topic.ok")] {
            launch(state, ["-DebugTopicSetsOpen", "-DebugTopicSetsReady", "-DebugRoute", "topic"])
            tap("topic.get")
            see("topic.notice")
            see(button)
            shot("10-\(state)")
        }
    }

    @MainActor
    func testTheWait() {
        launch("slow", ["-DebugTopicSetsOpen", "-DebugTopicSetsReady", "-DebugRoute", "topic"])
        tap("topic.get")
        see("topic.making")
        shot("06-making")
        tap("topic.cancel")
        see("topic.get")
        XCTAssertEqual(any("topic.text").value as? String, "Еду в отпуск: отель, ресторан, транспорт")
    }

    @MainActor
    func testTheSubscription() {
        launch("over", ["-DebugTopicSetsOpen", "-DebugTopicSetsReady", "-DebugRoute", "topic"])
        tap("topic.get")
        see("topic.purchase.price")
        XCTAssertTrue(app.buttons["topic.purchase.buy"].label.contains("$0.99"))
        shot("11-purchase")
        let own = any("topic.purchase.ownAI")
        for _ in 0..<4 where !own.isHittable { app.swipeUp(velocity: 400) }
        shot("11c-purchase-below")
        own.tap()
        see("ownAI.copy")
        shot("11d-own-ai")
        tap("ownAI.done")
        tap("topic.purchase.buy")
        see("topic.purchase.done")
        shot("11-bought")
        tap("topic.purchase.done")
        see("topic.save")
    }

    @MainActor
    func testSettings() {
        launch("ok", ["-DebugTopicSetsOpen", "-DebugRoute", "settings", "-DebugPracticeStore", "plans"])
        let consent = app.switches["settings.sets.consent"]
        XCTAssertTrue(any("settings.haptics").waitForExistence(timeout: 8))
        for _ in 0..<8 where !consent.isHittable { app.swipeUp(velocity: 500) }
        shot("13-settings")
        consent.tap()
        XCTAssertEqual(consent.value as? String, "0")
        // Nobody pays before age and consent.
        let row = any("settings.sets"), bar = app.navigationBars.firstMatch
        for _ in 0..<8 where !row.isHittable { app.swipeUp(velocity: 500) }
        row.tap()
        tap("topic.age.adult")
        tap("topic.agree")
        see("topic.purchase.price")
        tap("topic.purchase.close")
        XCTAssertTrue(any("topic.purchase.close").waitForNonExistence(timeout: 5))
        for _ in 0..<8 where !consent.isHittable { app.swipeDown(velocity: 500) }
        XCTAssertEqual(consent.value as? String, "1")
        // The bar at the top takes the tap when the row lies half under it.
        let cram = any("settings.practice")
        for _ in 0..<8 where !cram.isHittable { app.swipeUp(velocity: 500) }
        for _ in 0..<4 where cram.frame.minY < bar.frame.maxY { app.swipeDown(velocity: 300) }
        cram.tap()
        see("purchase.setsNote")
        shot("11b-cram")
    }

    @MainActor
    func testOnboarding() {
        app = XCUIApplication()
        app.launchArguments = ["-UITestInMemory", "-UITestResetPreferences", "-UITestOnboarding", "-UITestOnboardingKeepState", "-DebugTopicSets", "ok"]
        let extra = ProcessInfo.processInfo.environment["SCREENS_ARGS"].map { $0.split(separator: " ").map(String.init) }
        app.launchArguments += extra ?? ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        tap("onboarding.next")
        see("onboarding.topic")
        shot("12-start")
        // A word typed and not added is not lost by going back and taking the other way.
        tap("onboarding.ownWords")
        tap("onboarding.words.word")
        app.textFields["onboarding.words.word"].typeText("sunrise")
        tap("onboarding.words.translation")
        app.textFields["onboarding.words.translation"].typeText("dawn")
        tap("onboarding.next")
        see("onboarding.importNow")
        shot("12b-import")
        tap("onboarding.next")
        see("onboarding.makeStack")
        shot("12c-ai")
        tap("onboarding.ai.own")
        see("onboarding.ai.copy")
        shot("12d-own-ai")
        for _ in 0..<3 { tap("onboarding.back") }
        tap("onboarding.topic")
        see("topic.text")
        tap("topic.close")
        XCTAssertTrue(app.staticTexts["sunrise"].firstMatch.waitForExistence(timeout: 8))
    }
}

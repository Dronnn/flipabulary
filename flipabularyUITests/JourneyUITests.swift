import XCTest

/// Whole stories of one person across the screens. After every step the right screen is open, and the numbers agree
/// wherever they are shown. The words stay in a library of their own, so that the app can be closed and opened again.
final class JourneyUITests: XCTestCase {
    /// The demo library.
    private static let demo = [
        "ephemeral": "мимолетный", "ubiquitous": "вездесущий", "mitigate": "смягчать", "resilient": "устойчивый", "ambiguous": "двусмысленный"
    ]

    private var app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// The next launch without words removes the library and the settings of this one.
    override func tearDown() async throws {
        await MainActor.run {
            app.terminate()
            app.launchArguments = ["-UITestInMemory", "-UITestResetPreferences"] + Self.english
            app.launch()
            app.terminate()
        }
    }

    // MARK: Stories

    /// F1, F3, F4: from the first screen to the first answer, and the next day everything is still there.
    @MainActor
    func testBeginnerComesFromTheOnboardingToTheFirstAnswer() {
        start("-UITestOnboarding")
        for step in 1...8 {
            wait(any("onboarding.steps"), "label == 'Step \(step) of 9'")
            tap(app.buttons["onboarding.next"])
        }
        wait(any("onboarding.steps"), "label == 'Step 9 of 9'")
        shot("beginner-1-ready")
        tap(app.buttons["onboarding.start"])

        type("serendipity", into: "card.word")
        type("счастливая случайность", into: "card.translation")
        shot("beginner-2-editor")
        tap(app.buttons["card.save"])
        words(saved: 1, due: 1)
        wait(any("words.stat.new"), "label ENDSWITH ', 1'")
        XCTAssertTrue(row("serendipity").label.hasSuffix("New, 0 of 13 repeats"), row("serendipity").label)
        shot("beginner-3-first-word")

        tap(app.buttons["words.review"])
        answer("good", of: ["serendipity": "счастливая случайность"])
        summary(reviewed: 1, good: 1, again: 0)
        shot("beginner-4-summary")
        tap(app.buttons["review.done"])

        words(saved: 1, due: 0)
        wait(any("words.stat.new"), "label ENDSWITH ', 0'")
        wait(any("words.stat.learning"), "label ENDSWITH ', 1'")
        wait(row("serendipity"), "label ENDSWITH 'Learning, 1 of 13 repeats'")
        // Nothing is due: the app says when to come back and why.
        tap(app.buttons["words.review"])
        XCTAssertTrue(text(containing: "Next review").waitForExistence(timeout: 5))
        XCTAssertTrue(text(containing: "This pause is on purpose").exists)
        shot("beginner-5-pause")
        statistics(reviews: 1, good: 1, again: 0) { self.shot("beginner-6-statistics") }

        // Without the usual silence of the onboarding: it is over for good.
        reopen("-UITestOnboardingKeepState")
        XCTAssertTrue(app.buttons["words.due"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["onboarding.next"].exists)
        wait(app.buttons["words.due"], "label CONTAINS ', 1 saved, '")
        wait(row("serendipity"), "label ENDSWITH 'Learning, 1 of 13 repeats'")
        statistics(reviews: 1, good: 1, again: 0)
    }

    /// F2, F4: iOS closes the app in the middle of a review. The same card shows the same side, and a missed word comes back.
    @MainActor
    func testDailyReviewSurvivesTheEndOfTheApp() {
        start("-UITestDemoData")
        words(saved: 5, due: 3)
        wait(app.buttons["words.review"], "label CONTAINS '3 due today'")
        stackCounts("My words", saved: 5, due: 3)
        statistics(reviews: 15, good: 15, again: 0)

        tap(app.buttons["words.review"])
        let known = [answer("good"), answer("good")]
        let missed = reveal()
        XCTAssertEqual(Set(known + [missed]).count, 3, "three different words")
        let card = any("review.card").label
        shot("daily-1-third-card-open")

        reopen()
        XCTAssertTrue(app.buttons["words.review.resume"].waitForExistence(timeout: 15))
        XCTAssertTrue(text(containing: "2 answered · 3 in session").exists)
        words(saved: 5, due: 1)
        shot("daily-2-unfinished")
        tap(app.buttons["words.review.resume"])
        XCTAssertTrue(app.buttons["review.again"].waitForExistence(timeout: 5), "the answer is still open")
        XCTAssertEqual(any("review.card").label, card)

        app.buttons["review.again"].tap()
        XCTAssertTrue(app.buttons["review.waiting.end"].waitForExistence(timeout: 5))
        shot("daily-3-waiting")
        // The first step is a minute; the review goes on by itself.
        XCTAssertTrue(app.buttons["review.reveal"].waitForExistence(timeout: 90))
        XCTAssertEqual(answer("good"), missed, "the missed word is the one that comes back")
        summary(reviewed: 4, good: 3, again: 1)
        XCTAssertEqual(app.buttons.matching(identifier: "review.mistake").count, 1)
        XCTAssertTrue(app.buttons["review.mistake"].label.contains(missed), app.buttons["review.mistake"].label)
        shot("daily-4-summary")
        tap(app.buttons["review.done"])

        words(saved: 5, due: 0)
        XCTAssertFalse(app.buttons["words.review.resume"].exists)
        wait(app.buttons["words.review"], "label CONTAINS 'All caught up'")
        stackCounts("My words", saved: 5, due: 0)
        statistics(reviews: 19, good: 18, again: 1) {
            XCTAssertTrue(self.any("Accuracy, 95%").exists)
            self.shot("daily-5-statistics")
        }
    }

    /// F8, F5, F6: a list comes in, one word is repaired and moved, the stack goes, and no word is lost.
    @MainActor
    func testCollectorBringsAListAndTidiesUp() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("Travel words.csv")
        try "Word,Translation,Example\nlemon,лимон,I drink tea with lemon.\nmilk,молоко,\n,пусто,\ncheese,сыр,\nbread,хлеб,"
            .write(to: file, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: file) }

        start("-UITestDemoData", "-DebugRoute", "import", "-DebugImport", file.path)
        XCTAssertTrue(app.navigationBars["Preview"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["1 row was skipped."].exists)
        shot("collector-1-preview")
        app.navigationBars["Preview"].buttons["Import"].tap()
        // The message with this button goes away by itself.
        tap(app.buttons["toast.action"])
        words("Travel words", saved: 4, due: 4)
        shot("collector-2-new-words")

        // A word that is there already: what was typed goes into the saved one.
        tap(app.buttons["words.add"])
        type("milk", into: "card.word")
        type("молоко", into: "card.translation")
        tap(any("card.sourceExample"))
        any("card.sourceExample").typeText("The milk is cold.")
        tap(app.buttons["card.save"])
        tap(app.alerts["Word already saved"].buttons["Edit existing"])
        XCTAssertTrue(app.navigationBars["Edit word"].waitForExistence(timeout: 5))
        wait(any("card.sourceExample"), "value == 'The milk is cold.'")
        shot("collector-3-existing")
        tap(app.buttons["card.save"])
        XCTAssertTrue(app.buttons["card.close"].waitForNonExistence(timeout: 5))
        words("Travel words", saved: 4, due: 4)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier == 'words.row' AND label BEGINSWITH 'milk, '")).count, 1)

        type("lem", into: "words.search")
        wait(row("lemon"), "exists == true")
        XCTAssertTrue(row("milk").waitForNonExistence(timeout: 5))
        row("lemon").tap()
        type(" (фрукт)", into: "card.translation")
        tap(app.buttons["card.stack"])
        XCTAssertTrue(app.navigationBars["Choose stack"].waitForExistence(timeout: 5))
        shot("collector-4-stacks")
        tap(button(startingWith: "Spanish B1"))
        wait(app.buttons["card.stack"], "label CONTAINS 'Spanish B1'")
        tap(app.buttons["card.save"])
        // The search is still on, and the word has left the stack.
        XCTAssertTrue(app.staticTexts["No matches"].waitForExistence(timeout: 5))
        shot("collector-5-moved")
        app.buttons["words.filter.learned"].tap()
        tap(app.buttons["Reset filters"])
        wait(app.buttons["words.filter.all"], "isSelected == true")
        for word in ["milk", "cheese", "bread"] { wait(row(word), "exists == true") }
        XCTAssertFalse(app.buttons["Clear search"].exists)
        words("Travel words", saved: 3, due: 3)

        open("Stacks")
        wait(button(startingWith: "Spanish B1, "), "label == 'Spanish B1, 1 saved, 1 due'")
        button(startingWith: "Travel words, ").swipeLeft()
        tap(app.buttons["Delete"].firstMatch)
        shot("collector-6-delete")
        tap(button(startingWith: "Move words to"))
        XCTAssertTrue(button(startingWith: "Travel words, ").waitForNonExistence(timeout: 5))
        wait(button(startingWith: "My words, "), "label == 'My words, 8 saved, 6 due'")
        wait(button(startingWith: "All stacks, "), "label == 'All stacks, 9 saved, 7 due'")
        shot("collector-7-stacks")
        tap(button(startingWith: "My words, "))
        words(saved: 8, due: 6)
        for (word, translation) in ["cheese": "сыр", "bread": "хлеб", "milk": "молоко"] {
            type(word, into: "words.search")
            wait(row(word), "label BEGINSWITH '\(word), \(translation), '")
            if word == "milk" { XCTAssertEqual(example(of: word), "The milk is cold.") }
            tap(app.buttons["Clear search"])
        }
        open("Stacks")
        tap(button(startingWith: "Spanish B1, "))
        words("Spanish B1", saved: 1, due: 1)

        open("Import & Export")
        let stack = app.buttons["export.stack"]
        reach(stack)
        stack.tap()
        tap(app.buttons["Spanish B1"].firstMatch)
        let export = button(startingWith: "Export CSV")
        reach(export)
        export.tap()
        let cancel = app.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 15))
        shot("collector-8-export")
        cancel.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Export failed."].exists, "to change one's mind is no error")
        back()

        reopen()
        words("Spanish B1", saved: 1, due: 1)
        wait(row("lemon"), "label BEGINSWITH 'lemon, лимон (фрукт), '")
        XCTAssertEqual(example(of: "lemon"), "I drink tea with lemon.")

        // Two stacks have something to review: the app asks which one, and brings only its words.
        open("Stacks")
        wait(button(startingWith: "My words, "), "label == 'My words, 8 saved, 6 due'")
        tap(button(startingWith: "All stacks, "))
        words("All stacks", saved: 9, due: 7)
        tap(app.buttons["words.review"])
        XCTAssertTrue(app.navigationBars["Review due cards"].waitForExistence(timeout: 5))
        XCTAssertTrue(button(startingWith: "My words, 8 saved · 6 due").exists)
        shot("collector-9-which-stack")
        tap(button(startingWith: "Spanish B1, 1 saved · 1 due"))
        answer("good", of: ["lemon": "лимон (фрукт)"])
        summary(reviewed: 1, good: 1, again: 0)
        tap(app.buttons["review.done"])
        words("All stacks", saved: 9, due: 6)
    }

    /// F6: a new stack with small limits and the other direction. The next review keeps to all three.
    @MainActor
    func testOrganizerSetsUpAStackAndTheReviewFollows() {
        start("-UITestDemoData")
        open("Stacks")
        tap(app.buttons["stacks.add"])
        let name = app.alerts.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.typeText("Kitchen")
        app.alerts.buttons["Create"].tap()
        wait(button(startingWith: "Kitchen, "), "label == 'Kitchen, 0 saved, 0 due'")
        back()
        words("Kitchen", saved: 0, due: 0)

        let pairs = ["spoon": "ложка", "fork": "вилка", "plate": "тарелка", "cup": "чашка"]
        tap(app.buttons["words.add"])
        tap(any("card.addAnother"))
        for (word, translation) in pairs {
            type(word, into: "card.word")
            type(translation, into: "card.translation")
            tap(app.buttons["card.save"])
            wait(app.textFields["card.word"], "value == '' OR value == 'Word'")
        }
        wait(app.buttons["card.stack"], "label CONTAINS 'Kitchen'")
        app.buttons["card.close"].tap()
        words("Kitchen", saved: 4, due: 4)
        shot("organizer-1-words")

        open("Stacks")
        tap(app.buttons["Settings for Kitchen"])
        set("Cards per session", "stack.cardsPerSession", to: 2)
        set("New cards per day", "stack.newCardsPerDay", to: 3)
        let direction = any("stack.translationFirst")
        reach(direction)
        direction.tap()
        shot("organizer-2-settings")
        back()
        wait(button(startingWith: "Kitchen, "), "label == 'Kitchen, 4 saved, 3 due'")
        back()
        words("Kitchen", saved: 4, due: 3)
        wait(app.buttons["words.review"], "label CONTAINS '3 due today' AND label CONTAINS '2 per session'")
        shot("organizer-3-limits")

        tap(app.buttons["words.review"])
        let first = answer("good", of: pairs, translationFirst: true), second = answer("good", of: pairs, translationFirst: true)
        XCTAssertNotEqual(first, second)
        summary(reviewed: 2, good: 2, again: 0)
        wait(any("review.summary.left"), "label == 'Left for today: 1'")
        shot("organizer-4-summary")
        tap(app.buttons["review.continue"])
        XCTAssertFalse([first, second].contains(answer("good", of: pairs, translationFirst: true)), "a word of its own")
        summary(reviewed: 1, good: 1, again: 0)
        XCTAssertFalse(app.buttons["review.continue"].exists, "the limit of the day is reached")
        tap(app.buttons["review.done"])
        words("Kitchen", saved: 4, due: 0)
        wait(any("words.stat.new"), "label ENDSWITH ', 1'")
        wait(any("words.stat.learning"), "label ENDSWITH ', 3'")

        reopen()
        open("Stacks")
        wait(button(startingWith: "My words, "), "label == 'My words, 5 saved, 3 due'")
        tap(app.buttons["Settings for Kitchen"])
        wait(any("stack.cardsPerSession"), "value == '2'")
        wait(any("stack.newCardsPerDay"), "value == '3'")
        reach(any("stack.translationFirst"))
        XCTAssertTrue(any("stack.translationFirst").isSelected)
    }

    /// F15: Cram with a mistake, then only the mistake. It counts in the statistics and never moves the schedule.
    @MainActor
    func testCramRepeatsTheMistakesAndLeavesTheScheduleAlone() {
        start("-UITestDemoData")
        words(saved: 5, due: 3)
        let practised = ["ephemeral", "resilient", "ubiquitous"]
        let before = practised.map { schedule(of: $0) }

        tap(app.buttons["words.practice"])
        XCTAssertTrue(app.buttons["practice.start"].waitForExistence(timeout: 5))
        for mode in ["pairs", "letters"] { tap(app.buttons["practice.mode.\(mode)"]) }
        tap(app.buttons["practice.words"])
        tap(app.buttons["practice.pick.none"])
        for word in practised { tap(app.buttons["practice.pick.\(word)"]) }
        tap(app.buttons["practice.pick.take"])
        XCTAssertTrue(app.staticTexts["Picked by hand: 3"].waitForExistence(timeout: 5))
        shot("cram-1-setup")
        tap(app.buttons["practice.start"])

        let position = any("practice.position"), prompt = any("practice.prompt")
        wait(position, "label CONTAINS '1 of 3'")
        // "resilient" is the one that goes wrong, wherever it comes.
        var missed = false
        for _ in 0..<4 {
            XCTAssertTrue(app.buttons["practice.choice.right"].waitForExistence(timeout: 5))
            let question = prompt.label
            let fails = question.contains("resilient") && !missed
            choose(right: !fails, among: practised)
            if fails {
                missed = true
                shot("cram-2-wrong")
                tap(app.buttons["practice.continue"])
            }
            // A right answer goes on by itself; the missed word can come again at once when it was the last one.
            wait(app, NSPredicate { [app] _, _ in
                MainActor.assumeIsolated {
                    app.buttons["practice.again"].exists || !app.buttons["practice.continue"].exists && (fails || prompt.exists && prompt.label != question)
                }
            })
        }
        XCTAssertTrue(missed)
        XCTAssertTrue(app.buttons["practice.again"].waitForExistence(timeout: 5))
        wait(any("practice.result"), "label CONTAINS '2 of 3'")
        XCTAssertTrue(button(containing: "resilient").exists, "the mistake is listed")
        shot("cram-3-summary")

        tap(app.buttons["practice.onlyMistakes"])
        wait(position, "label CONTAINS '1 of 1'")
        XCTAssertTrue(prompt.label.contains("resilient"), prompt.label)
        choose(right: true, among: ["resilient"])
        wait(any("practice.result"), "label CONTAINS '1 of 1'")
        XCTAssertFalse(app.buttons["practice.onlyMistakes"].exists)
        tap(app.buttons["practice.done"])

        words(saved: 5, due: 3)
        XCTAssertEqual(practised.map { schedule(of: $0) }, before)
        statistics(reviews: 15, good: 15, again: 0) {
            // Three first answers and the one of the second round.
            let answers = self.any("Answers, 4")
            for _ in 0..<8 where !answers.exists || !answers.isHittable { self.app.swipeUp() }
            XCTAssertTrue(answers.exists)
            XCTAssertTrue(self.any("Accuracy, 75%").exists)
            self.shot("cram-4-statistics")
        }
    }

    /// F10, F20, F21: one own set serves the widgets and the Lock Screen, and a tap there leads to the word.
    @MainActor
    func testOwnSetGoesToTheWidgetsAndTheLockScreen() {
        // The Lock Screen has its settings outside of the app: they go back also after a failure.
        addTeardownBlock { @MainActor [self] in
            app.launchArguments = ["-UITestInMemory", "-UITestDemoData", "-UITestResetPreferences", "-DebugRoute", "lockLive"] + Self.english
            app.launch()
            endLiveWords()
            chooseLiveSource("All words")
        }
        // Chosen in the app: with "System" the card takes the language iOS gives the extension, which can be an older one.
        start("-UITestDemoData", "-DebugLanguage", "en")
        open("Widgets")
        // The example shows the chosen stack, here the words that are due first.
        let source = app.buttons["widget.source"]
        for (stack, isThere) in [("Spanish B1", false), ("My words", true)] {
            tap(source)
            tap(app.buttons[stack].firstMatch)
            wait(source, "label CONTAINS '\(stack)'")
            wait(example("ambiguous"), "exists == \(isThere)")
        }
        XCTAssertLessThan(example("ephemeral").frame.minY, example("ambiguous").frame.minY)
        let new = app.buttons["widget.newSet"]
        reach(new)
        new.tap()
        tap(app.buttons["widget.set.addWords"])
        // The example of the widget behind this window shows the same words.
        for word in ["resilient", "ephemeral"] {
            let row = app.collectionViews.buttons.matching(NSPredicate(format: "label CONTAINS %@", word)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 8))
            // The middle of the row, where nothing is drawn.
            row.tap()
            wait(row, "isSelected == true")
        }
        shot("set-1-words")
        tap(app.navigationBars["Add words"].buttons["Done"])
        XCTAssertTrue(app.buttons["widget.set.addWords"].waitForExistence(timeout: 5))
        tap(app.navigationBars["Word set 1"].buttons["Done"])
        XCTAssertTrue(app.buttons["widget.set.addWords"].waitForNonExistence(timeout: 5))
        for _ in 0..<4 where !source.isHittable { app.swipeDown() }
        source.tap()
        tap(app.buttons["Word set 1"].firstMatch)
        wait(source, "label CONTAINS 'Word set 1'")
        wait(example("ambiguous"), "exists == false")
        XCTAssertLessThan(example("resilient").frame.minY, example("ephemeral").frame.minY, "in the order of the set")
        shot("set-2-widgets")
        back()

        open("Lock Screen")
        let live = app.buttons["lock.live"]
        reach(live)
        live.tap()
        let start = app.buttons["lock.live.start"], end = app.buttons["lock.live.end"]
        endLiveWords()
        chooseLiveSource("Word set 1")
        for _ in 0..<4 where !start.isHittable { app.swipeDown() }
        tap(start)
        XCTAssertTrue(end.waitForExistence(timeout: 8))
        shot("set-3-live")

        lock()
        let next = springboard.buttons["Next"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 8))
        let place = springboard.staticTexts.matching(NSPredicate(format: "label ENDSWITH ' of 2'")).firstMatch
        XCTAssertTrue(place.waitForExistence(timeout: 5), "the set has two words")
        let first = place.label
        next.tap()
        wait(place, "label != '\(first)'")
        // In the order of the set.
        let word = place.label == "1 of 2" ? "resilient" : "ephemeral"
        XCTAssertTrue(springboard.staticTexts[word].firstMatch.waitForExistence(timeout: 5))
        shot("set-4-lock-screen")
        // A widget below may show the same word: the one on the card is meant.
        let onCard = springboard.staticTexts.matching(identifier: word).allElementsBoundByIndex.first { abs($0.frame.minY - place.frame.minY) < 60 }
        XCTAssertNotNil(onCard)
        onCard?.tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        wait(app.textFields["card.word"], "value == '\(word)'")
        shot("set-5-word")
        app.buttons["card.close"].tap()

        // Next on the Lock Screen is no review.
        words(saved: 5, due: 3)
        open("Lock Screen")
        reach(live)
        live.tap()
        XCTAssertTrue(end.waitForExistence(timeout: 8), "it still runs")
    }

    /// F12, F11: language, appearance and reminders change at once and are the same after the app was closed.
    @MainActor
    func testSettingsStayAsTheyWereChosen() {
        start("-UITestDemoData")
        open("App settings", title: "Settings")
        tap(app.buttons["settings.appearance.dark"])
        tap(app.buttons["settings.language"])
        tap(app.buttons["Deutsch"].firstMatch)
        XCTAssertTrue(app.navigationBars["Einstellungen"].waitForExistence(timeout: 5))
        shot("settings-1-german-dark")

        let reminders = app.buttons["settings.reminders"]
        reach(reminders)
        reminders.tap()
        let toggle = app.switches["reminders.enabled"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        toggle.tap()
        if app.buttons["reminders.explain.continue"].waitForExistence(timeout: 3) {
            app.buttons["reminders.explain.continue"].tap()
            // iOS asks once in the life of an installation, in the language of the device.
            let allow = springboard.alerts.buttons.element(boundBy: 1)
            if allow.waitForExistence(timeout: 5) { allow.tap() }
        }
        // An earlier test may have refused for good; then the switch stays off and the way to iOS is shown.
        let refused = app.buttons["Einstellungen öffnen"]
        wait(app, NSPredicate { _, _ in MainActor.assumeIsolated { toggle.value as? String == "1" || refused.exists } })
        let isOn = !refused.exists
        XCTAssertEqual(toggle.value as? String, isOn ? "1" : "0")
        let times = app.datePickers.matching(NSPredicate(format: "identifier BEGINSWITH 'reminders.time.'"))
        if isOn {
            tap(app.buttons["reminders.addTime"])
            wait(app, NSPredicate { _, _ in MainActor.assumeIsolated { times.count == 2 } })
        }
        shot("settings-2-reminders")
        back()
        wait(reminders, "label CONTAINS '\(isOn ? ", An" : ", Aus")'")
        back()
        words("Meine Wörter", saved: 5, due: 3, format: "%@, %d gespeichert, %d fällig")

        // As by a tap on the icon: only the app knows its language.
        reopen(language: [])
        words("Meine Wörter", saved: 5, due: 3, format: "%@, %d gespeichert, %d fällig")
        shot("settings-3-reopened")
        open("App-Einstellungen", title: "Einstellungen")
        XCTAssertTrue(app.buttons["settings.appearance.dark"].isSelected)
        wait(app.buttons["settings.language"], "label CONTAINS 'Deutsch'")
        reach(reminders)
        wait(reminders, "label CONTAINS '\(isOn ? ", An" : ", Aus")'")
        reminders.tap()
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, isOn ? "1" : "0")
        if isOn { XCTAssertEqual(times.count, 2) }
    }

    // MARK: Launches

    private static let english = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]

    @MainActor
    private func start(_ arguments: String...) {
        app.launchArguments = ["-UITestInMemory", "-UITestKeepStore", "-UITestResetPreferences"] + Self.english + arguments
        app.launch()
    }

    /// Closed as iOS does it, out of sight, and opened again by hand.
    @MainActor
    private func reopen(_ arguments: String..., language: [String] = english) {
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10) || app.state == .runningBackgroundSuspended)
        app.terminate()
        app.launchArguments = ["-UITestInMemory", "-UITestKeepStore"] + language + arguments
        app.launch()
    }

    /// The first press turns the screen off, the second one shows the Lock Screen. Nothing tells when it is dark.
    @MainActor
    private func lock() {
        let press = NSSelectorFromString("pressLockButton")
        XCUIDevice.shared.perform(press)
        Thread.sleep(forTimeInterval: 1.5)
        XCUIDevice.shared.perform(press)
    }

    // MARK: Numbers

    /// The number of the main screen, which VoiceOver reads with the stack.
    @MainActor
    private func words(
        _ stack: String = "My words", saved: Int, due: Int, format: String = "%@, %d saved, %d due", line: UInt = #line
    ) {
        wait(app.buttons["words.due"], "label == '\(String(format: format, stack, saved, due))'", line: line)
    }

    /// From the main screen to the list of stacks and back.
    @MainActor
    private func stackCounts(_ name: String, saved: Int, due: Int, line: UInt = #line) {
        open("Stacks", line: line)
        wait(button(startingWith: name + ", "), "label == '\(name), \(saved) saved, \(due) due'", line: line)
        back()
    }

    /// From the main screen to the statistics and back.
    @MainActor
    private func statistics(reviews: Int, good: Int, again: Int, line: UInt = #line, more: () -> Void = {}) {
        open("Statistics", line: line)
        for value in ["Reviews, \(reviews)", "Good, \(good)", "Again, \(again)"] {
            XCTAssertTrue(any(value).waitForExistence(timeout: 8), value, line: line)
        }
        more()
        back()
    }

    @MainActor
    private func summary(reviewed: Int, good: Int, again: Int, line: UInt = #line) {
        wait(any("review.summary.reviewed"), "label == 'Reviewed, \(reviewed)'", line: line)
        wait(any("review.summary.good"), "label == 'Good, \(good)'", line: line)
        wait(any("review.summary.again"), "label == 'Again, \(again)'", line: line)
    }

    /// The next review of a word, as its editor shows it.
    @MainActor
    private func schedule(of word: String) -> String { read("card.stats.next", of: word) { $0.label } }

    @MainActor
    private func example(of word: String) -> String { read("card.sourceExample", of: word) { $0.value as? String ?? "" } }

    /// Opens the word, reads and closes it.
    @MainActor
    private func read(_ name: String, of word: String, _ value: (XCUIElement) -> String) -> String {
        tap(row(word))
        wait(app.textFields["card.word"], "value == '\(word)'")
        let element = any(name)
        XCTAssertTrue(element.waitForExistence(timeout: 5), name)
        let result = value(element)
        app.buttons["card.close"].tap()
        XCTAssertTrue(app.buttons["card.close"].waitForNonExistence(timeout: 5), "the word is still open")
        return result
    }

    // MARK: Steps

    /// Turns the card and returns its word. Question and answer belong together, and the answer was not to be seen before.
    @MainActor
    private func reveal(of pairs: [String: String] = demo, translationFirst: Bool = false, line: UInt = #line) -> String {
        XCTAssertTrue(app.buttons["review.reveal"].waitForExistence(timeout: 8), line: line)
        let question = any("review.card").label
        guard let (word, translation) = pairs.first(where: { (question + ", ").hasPrefix((translationFirst ? $0.value : $0.key) + ", ") }) else {
            XCTFail("unknown question: \(question)", line: line)
            return ""
        }
        let answer = translationFirst ? word : translation
        XCTAssertFalse(question.contains(answer), question, line: line)
        app.buttons["review.reveal"].tap()
        wait(any("review.card"), "label BEGINSWITH '\(answer), ' AND label CONTAINS ', \(translationFirst ? translation : word)'", line: line)
        return word
    }

    @MainActor
    @discardableResult
    private func answer(_ grade: String, of pairs: [String: String] = demo, translationFirst: Bool = false, line: UInt = #line) -> String {
        let word = reveal(of: pairs, translationFirst: translationFirst, line: line)
        tap(app.buttons["review.\(grade)"], line: line)
        return word
    }

    /// A quiz: the text that is tapped is compared with the pair, not only the mark the app gives it.
    @MainActor
    private func choose(right: Bool, among words: [String], line: UInt = #line) {
        let prompt = any("practice.prompt").label, asked = words.filter { prompt.contains($0) }
        XCTAssertEqual(asked.count, 1, prompt, line: line)
        let option = app.buttons[right ? "practice.choice.right" : "practice.choice.wrong"].firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 5), line: line)
        let translation = asked.first.flatMap { Self.demo[$0] }
        if right { XCTAssertEqual(option.label, translation, line: line) } else {
            XCTAssertNotEqual(option.label, translation, line: line)
            XCTAssertTrue(Self.demo.values.contains(option.label), option.label, line: line)
        }
        option.tap()
    }

    /// Through the menu of the main screen.
    @MainActor
    private func open(_ screen: String, title: String? = nil, line: UInt = #line) {
        tap(app.buttons["words.more"], line: line)
        tap(app.buttons[screen].firstMatch, line: line)
        XCTAssertTrue(app.navigationBars[title ?? screen].waitForExistence(timeout: 5), screen, line: line)
    }

    @MainActor
    private func back(line: UInt = #line) {
        let left = app.navigationBars.firstMatch.identifier
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars[left].waitForNonExistence(timeout: 5), "\(left) is still open", line: line)
    }

    /// A card of an earlier test may still run.
    @MainActor
    private func endLiveWords() {
        XCTAssertTrue(app.navigationBars["Live words"].waitForExistence(timeout: 10))
        let end = app.buttons["lock.live.end"]
        guard end.waitForExistence(timeout: 3) else { return }
        end.tap()
        XCTAssertTrue(end.waitForNonExistence(timeout: 8))
    }

    @MainActor
    private func chooseLiveSource(_ name: String) {
        let source = app.buttons["lock.source"].firstMatch, missing = app.buttons["lock.problem.action"]
        // The set of an earlier launch is gone with it.
        if missing.exists { missing.tap() } else {
            reach(source)
            source.tap()
        }
        let row = button(startingWith: name)
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        reach(row)
        row.tap()
        wait(source, "label CONTAINS '\(name)'")
    }

    @MainActor
    private func set(_ title: String, _ identifier: String, to value: Int) {
        let stepper = any(identifier)
        reach(stepper)
        var now = (stepper.value as? String).flatMap(Int.init) ?? -1
        XCTAssertTrue((0...100).contains(now), "\(title) has no number")
        // Every tap is one step nearer, so this ends.
        for _ in 0..<abs(now - value) {
            let isDown = now > value
            app.buttons[(isDown ? "Decrease " : "Increase ") + title].tap()
            now += isDown ? -1 : 1
            if stepper.value as? String != "\(now)" { wait(stepper, "value == '\(now)'") }
        }
    }

    @MainActor
    private func type(_ text: String, into field: String) {
        tap(app.textFields[field])
        app.textFields[field].typeText(text)
    }

    /// Scrolls until the element can be tapped.
    @MainActor
    private func reach(_ element: XCUIElement, line: UInt = #line) {
        _ = element.waitForExistence(timeout: 3)
        for _ in 0..<8 where !element.exists || !element.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(element.exists && element.isHittable, element.description, line: line)
    }

    @MainActor
    private func tap(_ element: XCUIElement, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 8), element.description, line: line)
        element.tap()
    }

    @MainActor
    private func wait(_ element: XCUIElement, _ condition: String, line: UInt = #line) {
        let isMet = expectation(for: NSPredicate(format: condition), evaluatedWith: element)
        let result = XCTWaiter().wait(for: [isMet], timeout: 10)
        XCTAssertEqual(result, .completed, "\(condition), but is \(element.exists ? element.label : "not there")", line: line)
    }

    @MainActor
    private func wait(_ app: XCUIApplication, _ condition: NSPredicate, line: UInt = #line) {
        XCTAssertEqual(XCTWaiter().wait(for: [expectation(for: condition, evaluatedWith: app)], timeout: 10), .completed, line: line)
    }

    // MARK: Elements

    /// By identifier or label.
    @MainActor
    private func any(_ name: String) -> XCUIElement { app.descendants(matching: .any)[name].firstMatch }

    /// A word in the example of the widget.
    @MainActor
    private func example(_ word: String) -> XCUIElement {
        any("widget.preview").descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", word)).firstMatch
    }

    @MainActor
    private func row(_ word: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == 'words.row' AND label BEGINSWITH %@", word + ", ")).firstMatch
    }

    @MainActor
    private func button(startingWith text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", text)).firstMatch
    }

    @MainActor
    private func button(containing text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    @MainActor
    private func text(containing text: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    @MainActor
    private func shot(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }
}

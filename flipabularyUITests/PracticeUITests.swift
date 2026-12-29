import StoreKitTest
import XCTest

/// The path through a practice: every mode, right and wrong, to the end.
final class PracticeUITests: XCTestCase {
    /// Words of the demo library.
    private static let translations = [
        "ephemeral": "мимолетный", "ubiquitous": "вездесущий", "mitigate": "смягчать", "resilient": "устойчивый", "ambiguous": "двусмысленный"
    ]

    override func setUp() { continueAfterFailure = false }

    @MainActor
    private func launch(_ modes: String, _ arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-UITestInMemory", "-UITestDemoData", "-UITestResetPreferences", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
            "-DebugRoute", "practice", "-DebugPracticeModes", modes
        ] + arguments
        app.launch()
        XCTAssertTrue(app.buttons["practice.close"].waitForExistence(timeout: 10))
        return app
    }

    @MainActor
    private func shot(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    private func prompt(_ app: XCUIApplication) -> String {
        app.descendants(matching: .any)["practice.prompt"].firstMatch.label
    }

    /// The word asked now, found by either of its sides.
    @MainActor
    private func askedWord(_ app: XCUIApplication) throws -> String {
        let label = prompt(app)
        return try XCTUnwrap(Self.translations.first { label.contains($0.key) || label.contains($0.value) }?.key, label)
    }

    /// A right answer goes on by itself after a moment.
    @MainActor
    private func assertPosition(_ app: XCUIApplication, _ text: String, line: UInt = #line) {
        let position = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier == 'practice.position' AND label CONTAINS %@", text)
        ).firstMatch
        XCTAssertTrue(position.waitForExistence(timeout: 8), line: line)
    }

    /// The X asks first.
    @MainActor
    private func endCram(_ app: XCUIApplication) {
        app.buttons["practice.close"].tap()
        XCTAssertTrue(app.buttons["End Cram"].waitForExistence(timeout: 3))
        app.buttons["End Cram"].tap()
    }

    @MainActor
    private func goOn(_ app: XCUIApplication) {
        app.alerts.buttons["Continue"].tap()
        XCTAssertTrue(app.buttons["End Cram"].waitForNonExistence(timeout: 3))
    }

    @MainActor
    func testAnAnsweredQuestionWaitsForTheX() throws {
        let app = launch("quiz")
        app.buttons["practice.choice.right"].firstMatch.tap()
        app.buttons["practice.close"].tap()
        XCTAssertTrue(app.buttons["End Cram"].waitForExistence(timeout: 3))
        Thread.sleep(forTimeInterval: 3.5)
        assertPosition(app, "1 of 5")
        goOn(app)
        assertPosition(app, "2 of 5")
    }

    @MainActor
    func testAnAnsweredQuestionWaitsForTheApp() throws {
        let app = launch("quiz")
        app.buttons["practice.choice.right"].firstMatch.tap()
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 4)
        app.activate()
        assertPosition(app, "1 of 5")
        // Then the time to look at the answer begins anew.
        assertPosition(app, "2 of 5")
    }

    @MainActor
    func testTheXAsksWhatToEnd() throws {
        let app = launch("quiz,letters")
        assertPosition(app, "1 of 10")
        app.buttons["practice.close"].tap()
        XCTAssertTrue(app.buttons["Skip this mode"].waitForExistence(timeout: 3))
        shot(app, "stop")
        app.buttons["Skip this mode"].tap()
        assertPosition(app, "1 of 5")
        XCTAssertTrue(app.buttons["practice.hint"].waitForExistence(timeout: 3))
        app.buttons["practice.dontKnow"].tap()
        XCTAssertTrue(app.buttons["practice.continue"].waitForExistence(timeout: 3))
        // The last mode: nothing to skip to.
        app.buttons["practice.close"].tap()
        XCTAssertTrue(app.buttons["End Cram"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Skip this mode"].exists)
        app.buttons["End Cram"].tap()
        XCTAssertTrue(app.buttons["practice.again"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["practice.result"].firstMatch.label.contains("0 of 1"))
    }

    @MainActor
    func testQuizRightAndWrong() throws {
        let app = launch("quiz")
        shot(app, "quiz")
        app.buttons["practice.choice.wrong"].firstMatch.tap()
        XCTAssertTrue(app.buttons["practice.continue"].waitForExistence(timeout: 3))
        shot(app, "quiz-wrong")
        app.buttons["practice.continue"].tap()
        for index in 0..<5 {
            let right = app.buttons["practice.choice.right"].firstMatch
            XCTAssertTrue(right.waitForExistence(timeout: 5))
            // The answer before this one is still shown for a moment.
            XCTAssertTrue(app.buttons["practice.continue"].waitForNonExistence(timeout: 8))
            right.tap()
            if index == 0 { shot(app, "quiz-right") }
        }
        XCTAssertTrue(app.buttons["practice.again"].waitForExistence(timeout: 5))
        shot(app, "summary")
        XCTAssertTrue(app.descendants(matching: .any)["practice.result"].firstMatch.label.contains("4 of 5"))
        app.buttons["practice.onlyMistakes"].tap()
        XCTAssertTrue(app.buttons["practice.choice.right"].waitForExistence(timeout: 5))
        endCram(app)
        XCTAssertTrue(app.buttons["review.start"].waitForExistence(timeout: 5) || app.staticTexts["ephemeral"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testPairs() throws {
        let app = launch("pairs")
        shot(app, "pairs")
        let words = Array(Self.translations.keys)
        app.buttons["practice.pairs.word.\(words[0])"].tap()
        app.buttons["practice.pairs.translation.\(words[1])"].tap()
        shot(app, "pairs-wrong")
        // The missed word last: every word has its answer, but one pair is still open.
        for word in words.reversed() {
            if word == words[0] {
                app.buttons["practice.close"].tap()
                XCTAssertTrue(app.buttons["End Cram"].waitForExistence(timeout: 3))
                goOn(app)
                Thread.sleep(forTimeInterval: 3.5)
            }
            app.buttons["practice.pairs.word.\(word)"].tap()
            app.buttons["practice.pairs.translation.\(word)"].tap()
            if word == words[3] { shot(app, "pairs-two") }
        }
        XCTAssertTrue(app.buttons["practice.continue"].waitForExistence(timeout: 2), "nobody has to wait")
        shot(app, "pairs-solved")
        XCTAssertTrue(app.buttons["practice.again"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.descendants(matching: .any)["practice.result"].firstMatch.label.contains("4 of 5"))
    }

    @MainActor
    func testLetters() throws {
        let app = launch("letters")
        shot(app, "letters")
        let word = try askedWord(app)
        for letter in word.dropLast(3) {
            let tiles = app.descendants(matching: .any).matching(identifier: "practice.tile.\(letter)")
            let tile = try XCTUnwrap(tiles.allElementsBoundByIndex.first { $0.isHittable }, "no \(letter)")
            tile.tap()
        }
        XCTAssertEqual(app.descendants(matching: .any)["practice.place.0"].firstMatch.value as? String, String(word.first!))
        // Dragging the first letter to the last place leaves a gap; a hint closes it.
        let first = app.descendants(matching: .any)["practice.place.0"].firstMatch
        let last = app.descendants(matching: .any)["practice.place.\(word.count - 1)"].firstMatch
        first.press(forDuration: 0.1, thenDragTo: last)
        XCTAssertEqual(first.value as? String, "empty")
        XCTAssertEqual(last.value as? String, String(word.first!))
        shot(app, "letters-dragged")
        // Enough hints solve the word; the practice goes on by itself.
        let asked = prompt(app)
        let check = app.buttons["practice.check"]
        XCTAssertFalse(check.isEnabled)
        for _ in 0..<word.count where !check.isEnabled { app.buttons["practice.hint"].tap() }
        for _ in 0..<word.count { app.buttons["practice.hint"].tap() }
        XCTAssertEqual(prompt(app), asked, "a full board waits for the learner")
        check.tap()
        let next = NSPredicate { _, _ in MainActor.assumeIsolated { self.prompt(app) != asked } }
        expectation(for: next, evaluatedWith: nil)
        waitForExpectations(timeout: 8)
        XCTAssertTrue(app.descendants(matching: .any)["practice.position"].firstMatch.label.contains("2 of 5"))
    }

    @MainActor
    func testLettersInTheWrongOrder() throws {
        let app = launch("letters", ["-DebugDark"])
        let word = Array(try askedWord(app))
        // The first two letters change places.
        for letter in [word[1], word[0]] + word.dropFirst(2) {
            let tiles = app.descendants(matching: .any).matching(identifier: "practice.tile.\(letter)")
            try XCTUnwrap(tiles.allElementsBoundByIndex.first { $0.isHittable }, "no \(letter)").tap()
        }
        app.buttons["practice.check"].tap()
        XCTAssertTrue(app.buttons["practice.continue"].waitForExistence(timeout: 3))
        shot(app, "letters-wrong-dark")
    }

    @MainActor
    func testTyping() throws {
        let app = launch("typing")
        let field = app.textFields["practice.answer"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        shot(app, "typing")
        XCTAssertFalse(app.buttons["practice.check"].isEnabled)
        let word = try askedWord(app)
        field.typeText(String(word.dropLast(2)) + String(word.last!))
        app.buttons["practice.check"].tap()
        XCTAssertTrue(app.buttons["practice.continue"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.descendants(matching: .any)["practice.feedback"].firstMatch.label.contains("Almost right"))
        shot(app, "typing-almost")
        app.buttons["practice.continue"].tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("xyz")
        app.buttons["practice.check"].tap()
        XCTAssertTrue(app.buttons["practice.countAsRight"].waitForExistence(timeout: 3))
        shot(app, "typing-wrong")
        app.buttons["practice.countAsRight"].tap()
        XCTAssertTrue(app.buttons["practice.hint"].waitForExistence(timeout: 8))
        app.buttons["practice.hint"].tap()
        XCTAssertEqual((field.value as? String)?.count, 1)
        shot(app, "typing-hint")
    }

    // MARK: Setup

    @MainActor
    private func launchApp(_ arguments: [String] = ["-UITestDemoData"]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestInMemory", "-UITestResetPreferences", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + arguments
        app.launch()
        XCTAssertTrue(app.buttons["words.practice"].waitForExistence(timeout: 20))
        return app
    }

    @MainActor
    func testSetupFromTheWordsScreen() throws {
        let app = launchApp()
        shot(app, "words-row")
        app.buttons["words.practice"].tap()
        let start = app.buttons["practice.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["practice.mode.quiz"].isSelected)
        shot(app, "setup")

        // Without a mode there is nothing to start.
        for mode in ["quiz", "pairs", "letters"] { app.buttons["practice.mode.\(mode)"].tap() }
        XCTAssertFalse(start.isEnabled)
        shot(app, "setup-none")
        app.buttons["practice.mode.typing"].tap()
        XCTAssertTrue(start.isEnabled)

        // Two words picked by hand: too few for a quiz of the whole stack? No, the stack lends the options.
        app.buttons["practice.words"].tap()
        XCTAssertTrue(app.buttons["practice.pick.none"].waitForExistence(timeout: 5))
        app.buttons["practice.pick.none"].tap()
        XCTAssertFalse(app.buttons["practice.pick.take"].isEnabled)
        app.buttons["practice.pick.ephemeral"].tap()
        app.buttons["practice.pick.resilient"].tap()
        shot(app, "pick")
        app.buttons["practice.pick.take"].tap()
        XCTAssertTrue(app.staticTexts["Picked by hand: 2"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["practice.mode.quiz"].isEnabled)

        app.buttons["practice.words"].tap()
        app.buttons["Save as a word set"].tap()
        XCTAssertTrue(app.textFields["practice.setName"].waitForExistence(timeout: 5))
        shot(app, "save-set")
        app.buttons["practice.saveSet"].tap()
        XCTAssertTrue(app.buttons["practice.scope"].label.contains("2 words"), app.buttons["practice.scope"].label)

        // The message lies over the row for a moment.
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Saved as'")).firstMatch.waitForNonExistence(timeout: 10))
        app.buttons["practice.scope"].tap()
        XCTAssertTrue(app.buttons["practice.newSet"].waitForExistence(timeout: 5))
        shot(app, "scopes")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        XCTAssertTrue(app.descendants(matching: .any)["practice.position"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["practice.position"].firstMatch.label.contains("1 of 2"))
        endCram(app)
        XCTAssertTrue(app.buttons["words.practice"].waitForExistence(timeout: 5))

        // The mode is remembered; the note about the schedule was told once.
        app.buttons["words.practice"].tap()
        XCTAssertTrue(app.buttons["practice.mode.typing"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["practice.mode.typing"].isSelected)
        XCTAssertFalse(app.buttons["practice.mode.quiz"].isSelected)
    }

    /// More tiles than fit on the screen: a swipe that starts on a tile scrolls as one beside them.
    @MainActor
    func testALongPhraseCanBeScrolledByItsTiles() throws {
        continueAfterFailure = true
        for mode in ["letters", "mixedLetters", "sentence"] {
            let app = launch(mode, ["-DebugLongPhrase"])
            let prompt = app.descendants(matching: .any)["practice.prompt"].firstMatch
            let top = prompt.frame.minY
            func swipe(from y: CGFloat, by distance: CGFloat) {
                let start = app.coordinate(withNormalizedOffset: .init(dx: 0.3, dy: y))
                start.press(forDuration: 0.02, thenDragTo: start.withOffset(.init(dx: 0, dy: distance)))
            }
            swipe(from: 0.23, by: -120)
            XCTAssertLessThan(prompt.frame.minY, top - 50, "\(mode), beside the tiles")
            swipe(from: 0.45, by: 300)
            XCTAssertEqual(prompt.frame.minY, top, accuracy: 2, "\(mode), back")
            swipe(from: 0.7, by: -300)
            XCTAssertLessThan(prompt.frame.minY, top - 100, "\(mode), on the tiles")
            shot(app, "long-\(mode)-scrolled")
            app.terminate()
        }
    }

    /// Where the question scrolls, a letter is still swapped by two taps, and dragged after a short hold.
    @MainActor
    func testLettersOfALongPhraseAreTappedAndDragged() throws {
        let app = launch("mixedLetters", ["-DebugLongPhrase"])
        let places = (0..<30).map { app.descendants(matching: .any)["practice.place.\($0)"].firstMatch }
        func letter(_ index: Int) -> String { places[index].value as? String ?? "" }
        let first = letter(0)
        let other = try XCTUnwrap((11..<30).first { letter($0) != first })
        let second = letter(other)
        places[0].tap()
        places[other].tap()
        XCTAssertEqual([letter(0), letter(other)], [second, first], "tapped")
        places[0].press(forDuration: 0.5, thenDragTo: places[other])
        XCTAssertEqual([letter(0), letter(other)], [first, second], "dragged")

        // Let go at the upper edge of a place in the second line: the first line is close, but not meant.
        let line = places.indices.filter { places[$0].frame.minY > places[0].frame.maxY && places[$0].frame.minY < places[0].frame.maxY + 20 }
        for target in line.prefix(6) where letter(target) != letter(0) {
            let (moved, replaced) = (letter(0), letter(target))
            places[0].coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.5, thenDragTo: places[target].coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.12)))
            XCTAssertEqual([letter(0), letter(target)], [replaced, moved], "place \(target)")
        }
    }

    /// All ten modes: every one comes to the screen with every word. Where typing is needed, one answer and on to the next mode.
    @MainActor
    func testEveryChosenModeIsPlayedToTheEnd() throws {
        let app = launchApp()
        app.buttons["words.practice"].tap()
        XCTAssertTrue(app.buttons["practice.allModes"].waitForExistence(timeout: 5))
        app.buttons["practice.allModes"].tap()
        XCTAssertTrue(app.staticTexts["10 selected"].waitForExistence(timeout: 3))
        app.buttons["practice.start"].tap()
        let position = app.descendants(matching: .any)["practice.position"].firstMatch
        XCTAssertTrue(position.waitForExistence(timeout: 5))
        let titles = [
            "Quiz", "Reverse quiz", "Pairs", "True or false", "Letters", "Missing letters", "Scrambled letters", "Typing",
            "Fill the gap", "Build the sentence"
        ]
        var seen: Set<String> = []
        for _ in 0..<60 where !app.buttons["practice.again"].exists {
            let label = position.label
            // The longest title first: "Quiz" is a part of "Reverse quiz".
            if let title = titles.sorted(by: { $0.count > $1.count }).first(where: { label.localizedCaseInsensitiveContains($0) }) { seen.insert(title) }
            if app.buttons["practice.choice.right"].exists {
                app.buttons["practice.choice.right"].tap()
            } else if app.descendants(matching: .any)["practice.pairs.found"].firstMatch.exists {
                for word in Self.translations.keys where app.buttons["practice.pairs.word.\(word)"].exists {
                    app.buttons["practice.pairs.word.\(word)"].tap()
                    app.buttons["practice.pairs.translation.\(word)"].tap()
                }
            } else {
                app.buttons["practice.dontKnow"].tap()
                XCTAssertTrue(app.buttons["practice.continue"].waitForExistence(timeout: 3), label)
                app.buttons["practice.close"].tap()
                let skip = app.buttons["Skip this mode"]
                XCTAssertTrue(app.buttons["End Cram"].waitForExistence(timeout: 3), label)
                if skip.exists { skip.tap() } else { app.buttons["End Cram"].tap() }
            }
            // Nobody has to wait after a right answer.
            if app.buttons["practice.continue"].waitForExistence(timeout: 1) { app.buttons["practice.continue"].tap() }
            let moved = NSPredicate { _, _ in MainActor.assumeIsolated { app.buttons["practice.again"].exists || position.label != label } }
            _ = XCTWaiter().wait(for: [expectation(for: moved, evaluatedWith: nil)], timeout: 3)
        }
        XCTAssertTrue(app.buttons["practice.again"].exists)
        XCTAssertEqual(seen, Set(titles))
        XCTAssertTrue(app.descendants(matching: .any)["practice.result"].firstMatch.label.contains("of 4"))
        shot(app, "all-modes-summary")
    }

    /// Switched off in the settings, a right answer stays until "Next".
    @MainActor
    func testARightAnswerWaitsWhenGoingOnIsSwitchedOff() throws {
        let app = launchApp()
        app.buttons["words.more"].tap()
        app.buttons["App settings"].firstMatch.tap()
        let goesOn = app.switches["settings.practice.goesOn"]
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        for _ in 0..<8 where !goesOn.exists || !goesOn.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertEqual(goesOn.value as? String, "1")
        goesOn.tap()
        XCTAssertEqual(goesOn.value as? String, "0")
        shot(app, "settings-goes-on")
        app.navigationBars.buttons.firstMatch.tap()

        app.buttons["words.practice"].tap()
        XCTAssertTrue(app.buttons["practice.start"].waitForExistence(timeout: 5))
        app.buttons["practice.mode.letters"].tap()
        app.buttons["practice.start"].tap()
        let next = app.buttons["practice.continue"]
        // One of the five words is learned and stays out.
        for number in 1...4 {
            XCTAssertTrue(app.buttons["practice.choice.right"].waitForExistence(timeout: 5))
            app.buttons["practice.choice.right"].firstMatch.tap()
            XCTAssertTrue(next.waitForExistence(timeout: 3))
            if number == 1 {
                Thread.sleep(forTimeInterval: 4.5)
                XCTAssertTrue(next.exists, "it waits for the learner")
                assertPosition(app, "1 of 8")
            }
            next.tap()
            XCTAssertTrue(next.waitForNonExistence(timeout: 2))
        }
        for word in Self.translations.keys where app.buttons["practice.pairs.word.\(word)"].exists {
            app.buttons["practice.pairs.word.\(word)"].tap()
            app.buttons["practice.pairs.translation.\(word)"].tap()
        }
        XCTAssertTrue(next.waitForExistence(timeout: 3))
        Thread.sleep(forTimeInterval: 4)
        XCTAssertFalse(app.buttons["practice.again"].exists)
        next.tap()
        XCTAssertTrue(app.buttons["practice.again"].waitForExistence(timeout: 3))
    }

    /// Over the keyboard of a small iPhone the buttons must not slide under "Check".
    @MainActor
    func testHelpIsInSightAboveTheKeyboard() throws {
        for mode in ["missingLetters", "typing"] {
            let app = launchApp()
            app.buttons["words.practice"].tap()
            XCTAssertTrue(app.buttons["practice.start"].waitForExistence(timeout: 5))
            app.buttons["practice.mode.\(mode)"].tap()
            for other in ["quiz", "pairs", "letters"] { app.buttons["practice.mode.\(other)"].tap() }
            app.buttons["practice.start"].tap()
            let help = app.buttons["practice.dontKnow"], check = app.buttons["practice.check"]
            XCTAssertTrue(help.waitForExistence(timeout: 5), mode)
            // The keyboard has lifted "Check".
            let isLifted = NSPredicate { _, _ in MainActor.assumeIsolated { check.frame.maxY < app.frame.height - 200 } }
            guard XCTWaiter().wait(for: [expectation(for: isLifted, evaluatedWith: nil)], timeout: 5) == .completed else {
                throw XCTSkip("No keyboard on the screen")
            }
            let isInSight = NSPredicate { _, _ in MainActor.assumeIsolated { help.frame.maxY <= check.frame.minY } }
            // Twice: the first look can be before the keyboard has come up.
            for _ in 1...2 {
                XCTAssertEqual(XCTWaiter().wait(for: [expectation(for: isInSight, evaluatedWith: nil)], timeout: 5), .completed, "\(mode): \(help.frame), \(check.frame)")
                Thread.sleep(forTimeInterval: 1)
            }
            shot(app, "help-\(mode)")
            help.tap()
            XCTAssertTrue(app.buttons["practice.continue"].waitForExistence(timeout: 5), mode)
        }
    }

    /// A word without an example cannot be picked for "Fill the gap", and the list says why.
    @MainActor
    func testWordsThatDoNotFitStandApartInTheList() throws {
        let app = launchApp()
        app.openNewWord()
        let word = app.textFields["card.word"].firstMatch
        XCTAssertTrue(word.waitForExistence(timeout: 5))
        word.tap()
        word.typeText("wrist (doll)")
        app.textFields["card.translation"].firstMatch.tap()
        app.textFields["card.translation"].firstMatch.typeText("a joint")
        app.buttons["card.save"].firstMatch.tap()
        XCTAssertTrue(app.buttons["words.practice"].waitForExistence(timeout: 5))
        app.buttons["words.practice"].tap()
        XCTAssertTrue(app.buttons["practice.start"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Taking all 5"].waitForExistence(timeout: 5), "every word can be asked, whatever is written in it")

        app.buttons["practice.mode.gap"].tap()
        for mode in ["quiz", "pairs", "letters"] { app.buttons["practice.mode.\(mode)"].tap() }
        XCTAssertTrue(app.staticTexts["Words that fit the chosen modes: 4 of 5"].waitForExistence(timeout: 5))
        app.buttons["practice.words"].tap()
        let unfit = app.descendants(matching: .any)["practice.unfit.wrist (doll)"].firstMatch
        XCTAssertTrue(unfit.waitForExistence(timeout: 5))
        XCTAssertTrue(unfit.label.contains("Needs an example sentence with the word."), unfit.label)
        XCTAssertFalse(app.buttons["practice.pick.wrist (doll)"].exists)
        shot(app, "pick-unfit")
        app.buttons["practice.pick.take"].tap()
        XCTAssertTrue(app.staticTexts["Picked by hand: 4"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testSetupWithManyWords() throws {
        let app = launchApp(["-UITestLargeLibrary", "-DebugDark"])
        app.buttons["words.practice"].tap()
        let slider = app.sliders["practice.count"]
        XCTAssertTrue(slider.waitForExistence(timeout: 10))
        shot(app, "setup-many-dark")
        slider.adjust(toNormalizedSliderPosition: 0.2)
        shot(app, "setup-slider-dark")
        app.buttons["practice.start"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["practice.position"].firstMatch.waitForExistence(timeout: 10))
        shot(app, "many-first-dark")
    }

    @MainActor
    func testAReviewGoesOnAsAPractice() throws {
        let app = launchApp()
        app.buttons["words.review"].tap()
        var misses = true
        for _ in 0..<12 {
            if app.buttons["review.practice"].waitForExistence(timeout: 1) { break }
            if app.buttons["review.reveal"].exists { app.buttons["review.reveal"].tap() }
            let grade = app.buttons[misses ? "review.again" : "review.good"]
            if grade.waitForExistence(timeout: 2) {
                grade.tap()
                misses = false
            }
            // A missed word comes back after a pause.
            if app.buttons["review.waiting.end"].exists { app.buttons["review.waiting.end"].tap() }
        }
        XCTAssertTrue(app.buttons["review.mistake"].waitForExistence(timeout: 5))
        shot(app, "review-end")
        app.buttons["review.mistake"].tap()
        XCTAssertTrue(app.navigationBars.buttons.firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["card.review"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["review.practice"].tap()
        XCTAssertTrue(app.buttons["practice.start"].waitForExistence(timeout: 5))
        shot(app, "setup-review")
        app.buttons["practice.close"].tap()
        XCTAssertTrue(app.buttons["words.practice"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testPracticeShowsUpInTheStatistics() throws {
        let app = launch("quiz,typing")
        app.buttons["practice.dontKnow"].tap()
        app.buttons["practice.continue"].tap()
        XCTAssertTrue(app.buttons["practice.dontKnow"].waitForExistence(timeout: 5))
        app.buttons["practice.dontKnow"].tap()
        endCram(app)
        let mistake = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Quiz' OR label CONTAINS 'Typing'")).firstMatch
        XCTAssertTrue(mistake.waitForExistence(timeout: 5))
        mistake.tap()
        let row = app.buttons["card.stats.practice"]
        // Above the buttons at the bottom, not under them.
        let bar = app.buttons["card.save"].firstMatch
        for _ in 0..<8 where !row.exists || row.frame.maxY > bar.frame.minY - 80 { app.swipeUp() }
        XCTAssertTrue(row.label.contains("1 answer"), row.label)
        shot(app, "word-practice-row")
        row.tap()
        XCTAssertTrue(app.staticTexts["Today"].waitForExistence(timeout: 5))
        shot(app, "word-practice-history")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertFalse(app.buttons["card.review"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["practice.done"].waitForExistence(timeout: 5))
        app.buttons["practice.done"].tap()
        XCTAssertTrue(app.buttons["words.more"].waitForExistence(timeout: 5))
        app.buttons["words.more"].tap()
        app.buttons["Statistics"].tap()
        XCTAssertTrue(app.segmentedControls["statistics.range"].waitForExistence(timeout: 5))
        shot(app, "statistics-top")
        for _ in 0..<5 { app.swipeUp() }
        shot(app, "statistics-practice")
        XCTAssertTrue(app.staticTexts["Only first answers count, repeats after a mistake do not."].exists)
    }

    @MainActor
    func testTrueOrFalse() throws {
        let app = launch("trueFalse")
        shot(app, "true-false")
        app.buttons["practice.choice.wrong"].tap()
        XCTAssertTrue(app.buttons["practice.continue"].waitForExistence(timeout: 3))
        shot(app, "true-false-wrong")
        app.buttons["practice.continue"].tap()
        XCTAssertTrue(app.buttons["practice.continue"].waitForNonExistence(timeout: 5))
        app.buttons["practice.choice.right"].tap()
        assertPosition(app, "3 of 5")
    }

    @MainActor
    func testMissingLetters() throws {
        let app = launch("missingLetters")
        shot(app, "missing")
        let word = try askedWord(app)
        app.typeText("x")
        XCTAssertFalse(app.buttons["practice.check"].isEnabled)
        app.buttons["practice.hint"].tap()
        shot(app, "missing-hint")
        XCTAssertFalse(app.descendants(matching: .any)["practice.places"].firstMatch.label.hasPrefix("empty"))
        // The whole word counts as well.
        app.textFields["practice.answer"].typeText(XCUIKeyboardKey.delete.rawValue + word + "\n")
        assertPosition(app, "2 of 5")
        XCTAssertTrue(app.buttons["practice.continue"].waitForNonExistence(timeout: 5))
        app.typeText("zzz\n")
        XCTAssertTrue(app.buttons["practice.continue"].waitForExistence(timeout: 3))
        shot(app, "missing-wrong")
    }

    @MainActor
    func testMixedLetters() throws {
        let app = launch("mixedLetters")
        let word = Array(try askedWord(app)).map(String.init)
        func place(_ index: Int) -> XCUIElement { app.descendants(matching: .any)["practice.place.\(index)"].firstMatch }
        func letters() -> [String] { word.indices.map { place($0).value as? String ?? "" } }
        place(0).tap()
        shot(app, "mixed")
        place(0).tap()
        // The first swap by dragging, the others by two taps.
        var isFirst = true
        for index in word.indices {
            let now = letters()
            guard now != word, now[index] != word[index],
                  let from = now.indices.first(where: { $0 > index && now[$0] == word[index] }) else { continue }
            if isFirst {
                place(from).press(forDuration: 0.1, thenDragTo: place(index))
            } else {
                place(from).tap()
                place(index).tap()
            }
            isFirst = false
        }
        shot(app, "mixed-right")
        assertPosition(app, "1 of 5")
        app.buttons["practice.check"].tap()
        assertPosition(app, "2 of 5")
        // Checked as it is: a mistake.
        app.buttons["practice.check"].tap()
        XCTAssertTrue(app.buttons["practice.continue"].waitForExistence(timeout: 3))
        shot(app, "mixed-wrong")
    }

    @MainActor
    func testGapInTheSentence() throws {
        let app = launch("gap")
        shot(app, "gap")
        XCTAssertTrue(prompt(app).contains("blank"))
        app.buttons["practice.choice.right"].tap()
        shot(app, "gap-right")
        assertPosition(app, "2 of 5")
    }

    @MainActor
    func testSentence() throws {
        let app = launch("sentence")
        XCTAssertFalse(app.buttons["practice.check"].isEnabled)
        app.buttons["practice.hint"].tap()
        let tiles = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'practice.tile.'"))
        try XCTUnwrap(tiles.allElementsBoundByIndex.first { $0.isHittable }).tap()
        shot(app, "sentence")
        // The second word is dragged before the first.
        let first = app.descendants(matching: .any)["practice.placed.0"].firstMatch
        let second = app.descendants(matching: .any)["practice.placed.1"].firstMatch
        let moved = second.label
        let start = second.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: first.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)))
        XCTAssertEqual(first.label, moved)
        for _ in 0..<12 {
            guard let tile = tiles.allElementsBoundByIndex.first(where: { $0.isHittable }) else { break }
            tile.tap()
        }
        app.buttons["practice.check"].tap()
        XCTAssertTrue(app.buttons["practice.continue"].waitForExistence(timeout: 3))
        shot(app, "sentence-wrong")
        app.buttons["practice.continue"].tap()
        XCTAssertTrue(app.buttons["practice.hint"].waitForExistence(timeout: 3))
        for _ in 0..<12 where !app.buttons["practice.check"].isEnabled { app.buttons["practice.hint"].tap() }
        app.buttons["practice.check"].tap()
        assertPosition(app, "3 of 5")
    }

    // MARK: Payment

    @MainActor
    private func launchSetup(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-UITestInMemory", "-UITestDemoData", "-UITestResetPreferences", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
            "-DebugRoute", "practice"
        ] + arguments
        app.launch()
        XCTAssertTrue(app.buttons["practice.start"].waitForExistence(timeout: 10))
        return app
    }

    @MainActor
    func testAFreeDayIsUsedByTheFirstAnswer() throws {
        let app = launchSetup(["-DebugPracticeStore", "ok"])
        XCTAssertEqual(app.staticTexts["practice.freeDays"].label, "3 days free")
        shot(app, "setup-free")
        app.buttons["practice.start"].tap()
        XCTAssertTrue(app.buttons["practice.close"].waitForExistence(timeout: 5))
        endCram(app)
        XCTAssertTrue(app.staticTexts["3 days free"].waitForExistence(timeout: 5), "closed without an answer")
        shot(app, "words-free")
    }

    @MainActor
    func testBuyingStartsThePractice() throws {
        let app = launchSetup(["-DebugPracticeStore", "ok", "-DebugPracticeDaysOver"])
        XCTAssertEqual(app.staticTexts["practice.freeDays"].label, "The free days are over")
        app.buttons["practice.start"].tap()
        let year = app.buttons["purchase.year"]
        XCTAssertTrue(year.waitForExistence(timeout: 5))
        XCTAssertTrue(year.isSelected)
        shot(app, "purchase")
        app.buttons["purchase.close"].tap()
        XCTAssertTrue(app.buttons["practice.start"].waitForExistence(timeout: 5))
        app.buttons["practice.start"].tap()
        XCTAssertTrue(app.buttons["purchase.more"].waitForExistence(timeout: 5))
        // On a small phone the row lies under the bar with the button.
        app.swipeUp()
        app.buttons["purchase.more"].tap()
        app.swipeUp()
        app.buttons["purchase.halfYear"].tap()
        shot(app, "purchase-all")
        app.buttons["purchase.more"].tap()
        XCTAssertTrue(year.isSelected, "a hidden choice is not bought")
        app.buttons["purchase.forever"].tap()
        app.buttons["purchase.buy"].tap()
        XCTAssertTrue(app.buttons["purchase.done"].waitForExistence(timeout: 5))
        shot(app, "purchase-done")
        app.buttons["purchase.done"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["practice.position"].firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    func testTheStoreCannotBeReached() throws {
        let app = launchSetup(["-DebugPracticeStore", "offline", "-DebugPracticeDaysOver"])
        app.buttons["practice.start"].tap()
        XCTAssertTrue(app.buttons["purchase.retry"].waitForExistence(timeout: 5))
        shot(app, "purchase-offline")
        app.buttons["purchase.restore"].tap()
        XCTAssertTrue(app.staticTexts["No active purchase of Cram was found."].waitForExistence(timeout: 5))
    }

    @MainActor
    func testTheRowInTheSettingsKnowsThePurchase() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "-UITestInMemory", "-UITestDemoData", "-UITestResetPreferences", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
            "-DebugRoute", "settings", "-DebugPracticeStore", "restorable"
        ]
        app.launch()
        let row = app.buttons["settings.practice"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        for _ in 0..<6 where !row.isHittable { app.swipeUp() }
        XCTAssertTrue(row.label.contains("not purchased"), row.label)
        shot(app, "settings-locked")
        XCTAssertFalse(app.buttons["settings.practice.forever"].exists)
        row.tap()
        XCTAssertTrue(app.buttons["purchase.restore"].waitForExistence(timeout: 5))
        app.buttons["purchase.restore"].tap()
        XCTAssertTrue(app.buttons["purchase.done"].waitForExistence(timeout: 5))
        app.buttons["purchase.done"].tap()
        // Bought for good there is nothing left to do: the row is no button any more.
        let bought = app.descendants(matching: .any)["settings.practice"].firstMatch
        XCTAssertTrue(bought.waitForExistence(timeout: 5))
        XCTAssertFalse(row.exists)
        XCTAssertFalse(bought.label.contains("not purchased"), bought.label)
        shot(app, "settings-owned")
        // The purchase window does not open any more; the policy and the terms stay within reach.
        for id in ["settings.write", "settings.rate", "settings.privacy", "settings.terms"] {
            for _ in 0..<6 where !app.buttons[id].isHittable { app.swipeUp() }
            XCTAssertTrue(app.buttons[id].isHittable, id)
        }
        shot(app, "settings-about")
        // The simulator has no mail app: the address is copied instead.
        app.buttons["settings.write"].tap()
        XCTAssertTrue(app.staticTexts["Address copied"].waitForExistence(timeout: 5))
        shot(app, "settings-address-copied")
    }

    /// A subscriber can still buy it for good, and is told to cancel the subscription.
    @MainActor
    func testASubscriberBuysForever() throws {
        let app = launchSetup(["-DebugPracticeStore", "ok", "-DebugPracticeDaysOver"])
        app.buttons["practice.start"].tap()
        XCTAssertTrue(app.buttons["purchase.month"].waitForExistence(timeout: 5))
        app.buttons["purchase.month"].tap()
        app.buttons["purchase.buy"].tap()
        XCTAssertTrue(app.buttons["purchase.done"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["purchase.manage"].exists)
        app.buttons["purchase.done"].tap()
        XCTAssertTrue(app.buttons["practice.close"].waitForExistence(timeout: 5))
        endCram(app)
        XCTAssertTrue(app.buttons["words.more"].waitForExistence(timeout: 5))
        app.buttons["words.more"].tap()
        XCTAssertTrue(app.buttons["App settings"].firstMatch.waitForExistence(timeout: 3))
        app.buttons["App settings"].firstMatch.tap()
        let forever = app.buttons["settings.practice.forever"]
        XCTAssertTrue(app.buttons["settings.practice"].waitForExistence(timeout: 5))
        for _ in 0..<6 where !forever.isHittable { app.swipeUp() }
        shot(app, "settings-subscriber")
        forever.tap()
        XCTAssertTrue(app.buttons["purchase.forever"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["purchase.year"].exists)
        XCTAssertTrue(app.staticTexts["purchase.cancelNote"].exists)
        shot(app, "purchase-forever")
        app.buttons["purchase.buy"].tap()
        XCTAssertTrue(app.buttons["purchase.manage"].waitForExistence(timeout: 5))
        shot(app, "purchase-forever-done")
        app.buttons["purchase.done"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["settings.practice"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(forever.exists)
    }

    /// The real StoreKit code with the local catalogue.
    @MainActor
    func testASubscriptionFromTheAppStore() throws {
        let configuration = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("flipabulary/Resources/Flipabulary.storekit")
        let session = try SKTestSession(contentsOf: configuration)
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true

        var app = launchSetup(["-DebugPracticeDaysOver"])
        app.buttons["practice.start"].tap()
        let year = app.buttons["purchase.year"]
        XCTAssertTrue(year.waitForExistence(timeout: 15))
        XCTAssertTrue(year.label.contains("13.99") && year.label.contains("1.17") && year.label.contains("41%"), year.label)
        app.buttons["purchase.buy"].tap()
        XCTAssertTrue(app.buttons["purchase.done"].waitForExistence(timeout: 15))
        app.terminate()
        // Known again after a new start.
        app = launchSetup(["-DebugPracticeDaysOver"])
        XCTAssertTrue(app.staticTexts["practice.freeDays"].waitForNonExistence(timeout: 10))
        app.buttons["practice.start"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["practice.position"].firstMatch.waitForExistence(timeout: 5))
        app.terminate()
        // It has ended.
        try session.expireSubscription(productIdentifier: "com.mrmaier.flipabulary.practice.year")
        app = launchSetup(["-DebugPracticeDaysOver"])
        app.buttons["practice.start"].tap()
        XCTAssertTrue(app.buttons["purchase.buy"].waitForExistence(timeout: 10))
        session.clearTransactions()
    }
}

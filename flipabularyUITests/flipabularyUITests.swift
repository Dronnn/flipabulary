import XCTest
import StoreKitTest

final class FlipabularyUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(
        demo: Bool = true,
        resetPreferences: Bool = true,
        extraArguments: [String] = []
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestInMemory"]
        if demo { app.launchArguments.append("-UITestDemoData") }
        if resetPreferences { app.launchArguments.append("-UITestResetPreferences") }
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchArguments += extraArguments
        app.launch()
        return app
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
        XCTAssertTrue(app.buttons["words.more"].waitForExistence(timeout: 5))
        app.buttons["words.more"].tap()
        let settings = app.buttons["App settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 3))
        settings.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 3))
    }

    @MainActor
    private func goBack(_ app: XCUIApplication) {
        let back = app.navigationBars.buttons.element(boundBy: 0)
        if back.exists { back.tap() }
    }

    @MainActor
    private func stackRow(_ app: XCUIApplication, name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
    }

    @MainActor
    func testEmptyStateAndAddWordFlow() throws {
        let app = launch(demo: false)
        XCTAssertTrue(app.staticTexts["Start with ready words"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["words.empty.add"].exists)

        app.openNewWord()
        let word = app.textFields["card.word"]
        let translation = app.textFields["card.translation"]
        XCTAssertTrue(word.waitForExistence(timeout: 3))
        word.tap()
        word.typeText("ephemeral")
        translation.tap()
        translation.typeText("мимолетный")
        app.buttons["card.save"].tap()

        XCTAssertTrue(app.staticTexts["ephemeral"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["мимолетный"].exists)
    }

    @MainActor
    func testValidationAndAddAnotherKeepsSheetOpen() throws {
        let app = launch(demo: false)
        app.openNewWord()
        XCTAssertTrue(app.textFields["card.word"].waitForExistence(timeout: 3))

        app.buttons["card.save"].tap()
        XCTAssertTrue(app.staticTexts["Enter a word."].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Enter a translation."].exists)

        app.textFields["card.word"].tap()
        app.textFields["card.word"].typeText("mitigate")
        app.textFields["card.translation"].tap()
        app.textFields["card.translation"].typeText("смягчать")

        let addAnother = app.descendants(matching: .any)["card.addAnother"]
        XCTAssertTrue(addAnother.exists)
        addAnother.tap()
        app.buttons["card.save"].tap()

        XCTAssertTrue(app.staticTexts["Saved. Add another word."].waitForExistence(timeout: 5))
        XCTAssertTrue(app.textFields["card.word"].exists)
        app.buttons["card.close"].tap()
    }

    @MainActor
    func testAddAnotherSavesEveryWord() throws {
        let app = launch(demo: false)
        app.openNewWord()
        XCTAssertTrue(app.textFields["card.word"].waitForExistence(timeout: 3))

        let addAnother = app.descendants(matching: .any)["card.addAnother"]
        XCTAssertTrue(addAnother.exists)
        addAnother.tap()

        for (word, translation) in [("alpha", "one"), ("beta", "two"), ("gamma", "three")] {
            app.textFields["card.word"].tap()
            app.textFields["card.word"].typeText(word)
            app.textFields["card.translation"].tap()
            app.textFields["card.translation"].typeText(translation)
            app.buttons["card.save"].tap()
            XCTAssertTrue(app.staticTexts["Saved. Add another word."].waitForExistence(timeout: 5))
            XCTAssertTrue(app.textFields["card.word"].exists)
        }

        app.buttons["card.close"].tap()
        XCTAssertTrue(app.staticTexts["alpha"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["beta"].exists)
        XCTAssertTrue(app.staticTexts["gamma"].exists)
    }

    @MainActor
    func testImportExportScreenOpens() throws {
        let app = launch()
        app.buttons["words.more"].tap()
        let importExport = app.buttons["Import & Export"].firstMatch
        XCTAssertTrue(importExport.waitForExistence(timeout: 3))
        importExport.tap()
        XCTAssertTrue(app.navigationBars["Import & Export"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["import.csv"].exists)
        XCTAssertTrue(app.buttons["import.anki"].exists)
        XCTAssertTrue(app.buttons["export.stack"].exists)
    }

    @MainActor
    func testSearchAndFiltersUpdateTheList() throws {
        let app = launch()
        XCTAssertTrue(app.staticTexts["Words"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["ephemeral"].exists)

        let search = app.textFields["words.search"]
        search.tap()
        search.typeText("miti")
        XCTAssertTrue(app.staticTexts["mitigate"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["ephemeral"].exists)
        app.buttons["Clear search"].tap()

        app.buttons["words.filter.learned"].tap()
        XCTAssertTrue(app.staticTexts["ubiquitous"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["mitigate"].exists)

        XCTAssertFalse(app.buttons["words.filter.difficult"].exists, "nothing is difficult yet")
        app.staticTexts["ubiquitous"].tap()
        let mark = app.buttons["card.difficultToggle"]
        XCTAssertTrue(mark.waitForExistence(timeout: 3))
        // Out from under the bar at the bottom, which would take the tap.
        for _ in 0..<6 where mark.frame.maxY > app.buttons["card.review"].frame.minY {
            let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
            middle.press(forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: -200)))
        }
        mark.tap()
        app.buttons["card.close"].tap()
        let difficult = app.buttons["words.filter.difficult"]
        XCTAssertTrue(difficult.waitForExistence(timeout: 5))
        difficult.tap()
        XCTAssertTrue(app.staticTexts["ubiquitous"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["mitigate"].exists)
        app.buttons["words.filter.all"].tap()
        XCTAssertTrue(app.staticTexts["mitigate"].waitForExistence(timeout: 3))
    }

    @MainActor
    func testEditExistingCardPreservesIt() throws {
        let app = launch()
        XCTAssertTrue(app.staticTexts["ephemeral"].waitForExistence(timeout: 5))
        app.staticTexts["ephemeral"].tap()

        let translation = app.textFields["card.translation"]
        XCTAssertTrue(translation.waitForExistence(timeout: 3))
        translation.tap()
        translation.typeText("-edited")
        app.buttons["card.save"].tap()

        let edited = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "-edited")).firstMatch
        XCTAssertTrue(edited.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["ephemeral"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testReviewRevealRateEndAndSummary() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["words.due"].waitForExistence(timeout: 5))
        app.buttons["words.review"].tap()

        XCTAssertTrue(app.buttons["review.reveal"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["review.good"].exists)
        app.buttons["review.reveal"].tap()
        XCTAssertTrue(app.buttons["review.good"].waitForExistence(timeout: 3))
        app.buttons["review.good"].tap()

        XCTAssertTrue(app.buttons["review.reveal"].waitForExistence(timeout: 5))
        app.buttons["review.end"].tap()
        let sheetEnd = app.sheets.buttons["End session"]
        if sheetEnd.waitForExistence(timeout: 3) {
            sheetEnd.tap()
        } else {
            let endButtons = app.buttons.matching(identifier: "End session")
            XCTAssertGreaterThan(endButtons.count, 0)
            endButtons.element(boundBy: endButtons.count - 1).tap()
        }

        XCTAssertTrue(app.staticTexts["Session complete"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Reviewed"].exists)
        // The tiles are as high as their numbers, not as the free space.
        let tile = app.descendants(matching: .any)["review.summary.reviewed"].firstMatch
        XCTAssertTrue(tile.exists)
        XCTAssertLessThan(tile.frame.height, 120)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "summary"
        shot.lifetime = .keepAlways
        add(shot)
        if app.buttons["review.done"].exists {
            app.buttons["review.done"].tap()
        } else {
            app.buttons["Done"].tap()
        }
        XCTAssertTrue(app.staticTexts["Words"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testWordsScopeMenuSwitchesStack() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["words.due"].waitForExistence(timeout: 5))
        app.buttons["words.due"].tap()
        let allStacks = app.buttons["All stacks"]
        XCTAssertTrue(allStacks.waitForExistence(timeout: 3))
        allStacks.tap()
        XCTAssertTrue(app.staticTexts["Words"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testTranslationFirstKeepsSourceHiddenUntilReveal() throws {
        let app = launch()
        openStackSettings(app)
        let toggle = app.descendants(matching: .any)["stack.translationFirst"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 3))
        for _ in 0..<5 where !toggle.isHittable { app.swipeUp() }
        toggle.tap()
        goBack(app)
        goBack(app)

        XCTAssertTrue(app.buttons["words.due"].waitForExistence(timeout: 5))
        app.buttons["words.review"].tap()
        XCTAssertTrue(app.buttons["review.reveal"].waitForExistence(timeout: 5))
        let reviewCard = app.descendants(matching: .any)["review.card"].firstMatch
        XCTAssertTrue(reviewCard.exists)
        XCTAssertTrue(reviewCard.label.contains("мимолетный"))
        XCTAssertFalse(reviewCard.label.contains("ephemeral"))
        app.buttons["review.reveal"].tap()
        XCTAssertTrue(reviewCard.label.contains("ephemeral"))
    }

    @MainActor
    func testAppearancePersistsAcrossRelaunch() throws {
        let app = launch()
        openSettings(app)
        app.buttons["settings.appearance.dark"].tap()
        XCTAssertTrue(app.buttons["settings.appearance.dark"].isSelected)
        app.terminate()

        let relaunched = launch(demo: false, resetPreferences: false)
        openSettings(relaunched)
        XCTAssertTrue(relaunched.buttons["settings.appearance.dark"].waitForExistence(timeout: 3))
        XCTAssertTrue(relaunched.buttons["settings.appearance.dark"].isSelected)
    }

    @MainActor
    func testWidgetConfigurationScreenAndToggle() throws {
        let app = launch()
        app.buttons["words.more"].tap()
        app.buttons["Widgets"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Widgets"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.descendants(matching: .any)["widget.preview"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["widget.source"].exists)
        let wordSets = app.staticTexts.matching(NSPredicate(format: "label ==[c] %@", "Word sets")).firstMatch
        XCTAssertTrue(wordSets.exists)
        XCTAssertTrue(app.buttons["widget.newSet"].exists)
    }

    @MainActor
    func testReminderScreenDefaultsAndPermissionPath() throws {
        let app = launch()
        openSettings(app)
        app.staticTexts["Local notifications that respect your review workload."].tap()
        XCTAssertTrue(app.navigationBars["Reminders"].waitForExistence(timeout: 3))
        XCTAssertTrue(
            app.staticTexts
                .matching(NSPredicate(format: "label CONTAINS[c] 'Reminders are local notifications'"))
                .firstMatch.exists
        )
        XCTAssertTrue(app.buttons["reminders.addTime"].exists)

        addUIInterruptionMonitor(withDescription: "Notification permission") { alert in
            for label in ["Don’t Allow", "Don't Allow", "Allow"] {
                if alert.buttons[label].exists {
                    alert.buttons[label].tap()
                    return true
                }
            }
            return false
        }

        let toggle = app.descendants(matching: .any)["reminders.enabled"]
        XCTAssertTrue(toggle.exists)
        toggle.tap()
        let explained = app.buttons["reminders.explain.continue"]
        if explained.waitForExistence(timeout: 3) { explained.tap() }
        app.tap()

        let blocked = app.staticTexts["Notifications are off in system settings"]
        let allowed = app.staticTexts["Allowed"]
        XCTAssertTrue(blocked.waitForExistence(timeout: 5) || allowed.exists)
    }

    @MainActor
    func testOwnWordSetsLiveNextToTheStacks() throws {
        let app = launch(extraArguments: ["-DebugRoute", "stacks"])
        let new = app.buttons["stacks.newSet"]
        XCTAssertTrue(new.waitForExistence(timeout: 5))

        // Closed without a word, the set is not kept.
        new.tap()
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["widget.set.addWords"].waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["stacks.set"].exists)

        new.tap()
        app.buttons["widget.set.addWords"].tap()
        app.staticTexts["ephemeral"].firstMatch.tap()
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.buttons["widget.set.addWords"].waitForExistence(timeout: 5))

        // Taken out and chosen again, the word is back in the list.
        app.staticTexts["ephemeral"].firstMatch.swipeLeft()
        app.buttons["Delete"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["ephemeral"].waitForNonExistence(timeout: 5))
        app.buttons["widget.set.addWords"].tap()
        app.staticTexts["ephemeral"].firstMatch.tap()
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.buttons["widget.set.addWords"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["ephemeral"].exists)
        app.buttons["Done"].firstMatch.tap()
        let row = app.buttons["stacks.set"]
        // The set stands below the stacks and the ways to make one.
        if !row.waitForExistence(timeout: 3) { app.swipeUp() }
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        keep("sets", app)

        row.tap()
        XCTAssertTrue(app.staticTexts["Word set: Word set 1"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "words.row").count, 1)
    }

    @MainActor
    private func keep(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testSupportScreenShowsCatalogOrHonestUnavailableState() throws {
        let app = launch()
        openSettings(app)
        app.staticTexts["Support Flipabulary"].tap()
        XCTAssertTrue(app.navigationBars["Support"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Support Flipabulary"].exists)

        let coffee = app.buttons["support.amount.3"]
        XCTAssertTrue(coffee.waitForExistence(timeout: 5) || app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'available'")).firstMatch.exists)
        if coffee.exists {
            coffee.tap()
            XCTAssertTrue(app.buttons["support.donate"].exists)
            XCTAssertTrue(app.buttons["support.amount.100"].exists)
        }
    }

    /// A donation is a consumable: the same amount can be given again right away, with the
    /// Transaction.updates listener running in the app.
    @MainActor
    func testSameDonationCanBeMadeTwiceInARow() throws {
        let configuration = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("flipabulary/Resources/Flipabulary.storekit")
        let session = try SKTestSession(contentsOf: configuration)
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true

        let app = launch()
        openSettings(app)
        app.staticTexts["Support Flipabulary"].tap()
        let coffee = app.buttons["support.amount.3"]
        XCTAssertTrue(coffee.waitForExistence(timeout: 10))
        coffee.tap()

        let thanks = app.staticTexts["Thank you for supporting Flipabulary."]
        for attempt in 1...2 {
            app.buttons["support.donate"].tap()
            XCTAssertTrue(thanks.waitForExistence(timeout: 15), "donation \(attempt) did not succeed")
            if attempt == 1 {
                coffee.tap() // selecting clears the message before the next donation
                XCTAssertTrue(thanks.waitForNonExistence(timeout: 5))
            }
        }
        let coffees = session.allTransactions().filter { $0.productIdentifier == "com.mrmaier.flipabulary.support.coffee" }
        XCTAssertEqual(coffees.count, 2)
    }

    @MainActor
    func testStackMergeFlowDeletesOriginalsAndKeepsMyWords() throws {
        let app = launch()
        app.buttons["words.more"].tap()
        app.buttons["Stacks"].tap()
        XCTAssertTrue(app.navigationBars["Stacks"].waitForExistence(timeout: 3))

        for name in ["Merge A", "Merge B"] {
            app.buttons["stacks.add"].tap()
            let field = app.alerts.textFields.firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 2))
            field.typeText(name)
            app.alerts.buttons["Create"].tap()
            XCTAssertTrue(stackRow(app, name: name).waitForExistence(timeout: 3))
        }

        // The ways to a new stack stand above it.
        for _ in 0..<4 where !app.buttons["stacks.merge"].exists || !app.buttons["stacks.merge"].isHittable { app.swipeUp() }
        app.buttons["stacks.merge"].tap()
        let mergeAction = app.buttons["stacks.merge.action"]
        XCTAssertTrue(mergeAction.waitForExistence(timeout: 3))
        XCTAssertFalse(mergeAction.isEnabled)

        let rowA = stackRow(app, name: "Merge A")
        let rowB = stackRow(app, name: "Merge B")
        XCTAssertTrue(rowA.waitForExistence(timeout: 3))
        rowA.tap()
        XCTAssertFalse(mergeAction.isEnabled)
        rowB.tap()
        XCTAssertTrue(mergeAction.isEnabled)

        mergeAction.tap()
        let nameField = app.alerts.textFields.firstMatch
        XCTAssertTrue(nameField.waitForExistence(timeout: 3))
        XCTAssertEqual(nameField.value as? String, "Merged stack")
        app.alerts.buttons["Continue"].tap()

        let deleteOriginals = app.buttons["Delete originals"]
        XCTAssertTrue(deleteOriginals.waitForExistence(timeout: 3))
        deleteOriginals.tap()

        XCTAssertTrue(stackRow(app, name: "Merged stack").waitForExistence(timeout: 5))
        XCTAssertFalse(stackRow(app, name: "Merge A").waitForExistence(timeout: 2))
        XCTAssertFalse(stackRow(app, name: "Merge B").waitForExistence(timeout: 2))
        XCTAssertTrue(stackRow(app, name: "My words").exists)
    }

    @MainActor
    private func openStacks(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["words.more"].waitForExistence(timeout: 5))
        app.buttons["words.more"].tap()
        app.buttons["Stacks"].tap()
        XCTAssertTrue(app.navigationBars["Stacks"].waitForExistence(timeout: 3))
    }

    @MainActor
    private func addWords(_ app: XCUIApplication, _ pairs: [(String, String)]) {
        app.openNewWord()
        XCTAssertTrue(app.textFields["card.word"].waitForExistence(timeout: 3))
        let addAnother = app.descendants(matching: .any)["card.addAnother"]
        XCTAssertTrue(addAnother.exists)
        addAnother.tap()
        for (word, translation) in pairs {
            app.textFields["card.word"].tap()
            app.textFields["card.word"].typeText(word)
            app.textFields["card.translation"].tap()
            app.textFields["card.translation"].typeText(translation)
            app.buttons["card.save"].tap()
            XCTAssertTrue(app.staticTexts["Saved. Add another word."].waitForExistence(timeout: 5), "saving \(word)")
        }
        app.buttons["card.close"].tap()
    }

    /// A reversed pair gets a quiet hint while typing and can still be saved without any alert.
    @MainActor
    func testReversedPairShowsQuietHintAndSavesWithoutAlert() throws {
        let app = launch(demo: false)
        addWords(app, [("house", "дом")])

        app.openNewWord()
        let word = app.textFields["card.word"]
        XCTAssertTrue(word.waitForExistence(timeout: 3))
        app.descendants(matching: .any)["card.addAnother"].tap()
        word.tap()
        word.typeText("дом")
        app.textFields["card.translation"].tap()
        app.textFields["card.translation"].typeText("house")

        let hint = app.descendants(matching: .any)["card.reversedPairHint"]
        XCTAssertTrue(hint.waitForExistence(timeout: 3))
        app.buttons["card.save"].tap()
        XCTAssertTrue(app.staticTexts["Saved. Add another word."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.alerts.firstMatch.exists, "a reversed pair must never block saving")
        XCTAssertTrue(hint.waitForNonExistence(timeout: 3), "the hint goes away once the fields are cleared")
    }

    /// The same word with another meaning gets a soft hint that goes away by itself; saving still works.
    @MainActor
    func testSameWordWithAnotherTranslationShowsAHintThatHidesItself() throws {
        let app = launch(demo: false)
        addWords(app, [("bank", "берег")])

        app.openNewWord()
        let word = app.textFields["card.word"]
        XCTAssertTrue(word.waitForExistence(timeout: 3))
        word.tap()
        word.typeText("Bank")

        let hint = app.descendants(matching: .any)["card.sameWordHint"]
        XCTAssertTrue(hint.waitForExistence(timeout: 3))
        XCTAssertTrue(hint.label.contains("берег"), hint.label)
        XCTAssertTrue(hint.waitForNonExistence(timeout: 9), "the hint hides itself")

        app.textFields["card.translation"].tap()
        app.textFields["card.translation"].typeText("банк")
        app.buttons["card.save"].tap()
        XCTAssertFalse(app.alerts.firstMatch.waitForExistence(timeout: 2), "the hint never blocks saving")
    }

    /// The tester's report: merging two stacks that both contain words. Covers a reversed duplicate too.
    @MainActor
    func testStackMergeFlowWithWordsInBothStacksDeduplicatesAndKeepsEveryWord() throws {
        let app = launch(demo: false)
        openStacks(app)
        for name in ["Merge A", "Merge B"] {
            app.buttons["stacks.add"].tap()
            let field = app.alerts.textFields.firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 2))
            field.typeText(name)
            app.alerts.buttons["Create"].tap()
            XCTAssertTrue(stackRow(app, name: name).waitForExistence(timeout: 3))
        }

        stackRow(app, name: "Merge A").tap()
        addWords(app, [("alpha", "один"), ("house", "дом")])
        openStacks(app)
        stackRow(app, name: "Merge B").tap()
        addWords(app, [("beta", "два"), ("дом", "house")])
        // Progress on B's two words must survive: the reviewed reversed duplicate wins over A's new "house".
        app.buttons["words.review"].tap()
        for _ in 0..<2 {
            XCTAssertTrue(app.buttons["review.reveal"].waitForExistence(timeout: 5))
            app.buttons["review.reveal"].tap()
            XCTAssertTrue(app.buttons["review.good"].waitForExistence(timeout: 3))
            app.buttons["review.good"].tap()
        }
        XCTAssertTrue(app.buttons["review.done"].waitForExistence(timeout: 5))
        app.buttons["review.done"].tap()

        openStacks(app)
        XCTAssertTrue(app.buttons["Merge A, 2 saved, 2 due"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Merge B, 2 saved, 0 due"].exists)
        // The ways to a new stack stand above it.
        for _ in 0..<4 where !app.buttons["stacks.merge"].exists || !app.buttons["stacks.merge"].isHittable { app.swipeUp() }
        app.buttons["stacks.merge"].tap()
        stackRow(app, name: "Merge A").tap()
        stackRow(app, name: "Merge B").tap()
        let mergeAction = app.buttons["stacks.merge.action"]
        XCTAssertTrue(mergeAction.isEnabled)
        mergeAction.tap()
        XCTAssertTrue(app.alerts.textFields.firstMatch.waitForExistence(timeout: 3))
        app.alerts.buttons["Continue"].tap()
        let deleteOriginals = app.buttons["Delete originals"]
        XCTAssertTrue(deleteOriginals.waitForExistence(timeout: 3))
        deleteOriginals.tap()

        let merged = stackRow(app, name: "Merged stack")
        XCTAssertTrue(merged.waitForExistence(timeout: 5))
        XCTAssertEqual(merged.label, "Merged stack, 3 saved, 1 due", "only the new alpha is due; reviewed progress is kept")
        XCTAssertFalse(stackRow(app, name: "Merge A").exists)
        XCTAssertFalse(stackRow(app, name: "Merge B").exists)

        merged.tap()
        for word in ["alpha", "beta", "house"] {
            XCTAssertTrue(app.staticTexts[word].waitForExistence(timeout: 5), "\(word) survives the merge")
        }
    }

    @MainActor
    func testStackMergeFlowCanKeepOriginals() throws {
        let app = launch()
        app.buttons["words.more"].tap()
        app.buttons["Stacks"].tap()
        XCTAssertTrue(app.navigationBars["Stacks"].waitForExistence(timeout: 3))

        for name in ["Keep A", "Keep B"] {
            app.buttons["stacks.add"].tap()
            let field = app.alerts.textFields.firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 2))
            field.typeText(name)
            app.alerts.buttons["Create"].tap()
            XCTAssertTrue(stackRow(app, name: name).waitForExistence(timeout: 3))
        }

        // The ways to a new stack stand above it.
        for _ in 0..<4 where !app.buttons["stacks.merge"].exists || !app.buttons["stacks.merge"].isHittable { app.swipeUp() }
        app.buttons["stacks.merge"].tap()
        let rowA = stackRow(app, name: "Keep A")
        let rowB = stackRow(app, name: "Keep B")
        XCTAssertTrue(rowA.waitForExistence(timeout: 3))
        rowA.tap()
        rowB.tap()
        let mergeAction = app.buttons["stacks.merge.action"]
        XCTAssertTrue(mergeAction.isEnabled)
        mergeAction.tap()

        XCTAssertTrue(app.alerts.textFields.firstMatch.waitForExistence(timeout: 3))
        app.alerts.buttons["Continue"].tap()
        let keepOriginals = app.buttons["Keep originals"]
        XCTAssertTrue(keepOriginals.waitForExistence(timeout: 3))
        keepOriginals.tap()

        XCTAssertTrue(stackRow(app, name: "Merged stack").waitForExistence(timeout: 5))
        XCTAssertTrue(stackRow(app, name: "Keep A").exists)
        XCTAssertTrue(stackRow(app, name: "Keep B").exists)
        XCTAssertTrue(stackRow(app, name: "My words").exists)
    }

    @MainActor
    func testHapticsToggleIsAvailableAndPersists() throws {
        let app = launch()
        openSettings(app)
        let haptics = app.switches["settings.haptics"]
        XCTAssertTrue(haptics.waitForExistence(timeout: 3))
        XCTAssertEqual(haptics.value as? String, "1")
        haptics.tap()
        XCTAssertEqual(haptics.value as? String, "0")
        app.terminate()

        let relaunched = launch(demo: false, resetPreferences: false)
        openSettings(relaunched)
        let persisted = relaunched.switches["settings.haptics"]
        XCTAssertTrue(persisted.waitForExistence(timeout: 3))
        XCTAssertEqual(persisted.value as? String, "0")
    }

    @MainActor
    func testLearningRulesExplainSequentialReviews() throws {
        let app = launch()
        openStackSettings(app)
        let rules = app.buttons["stack.rules"]
        for _ in 0..<5 where !rules.isHittable { app.swipeUp() }
        rules.tap()
        XCTAssertTrue(app.staticTexts["Complete every learning interval before starting long-term reviews. Change learning steps in stack settings."].waitForExistence(timeout: 3), app.debugDescription)
        XCTAssertTrue(app.staticTexts["Good advances to the next interval. Again at any stage restarts learning from the first interval."].exists)
        app.swipeUp()
        XCTAssertTrue(app.staticTexts["You can also move a word by hand: open it and tap a bar of its ladder."].exists)
    }

    @MainActor
    func testStackCreationReachableFromMoreMenu() throws {
        let app = launch()
        app.buttons["words.more"].tap()
        app.buttons["Stacks"].tap()
        XCTAssertTrue(app.navigationBars["Stacks"].waitForExistence(timeout: 3))
        app.buttons["stacks.add"].tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 2))
        field.typeText("Spanish B1")
        app.alerts.buttons["Create"].tap()
        XCTAssertTrue(app.staticTexts["Spanish B1"].waitForExistence(timeout: 3))
    }


    @MainActor
    func testCardFlipsRepeatedlyAndSwipesLeftToAgain() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["words.due"].waitForExistence(timeout: 5))
        app.buttons["words.review"].tap()
        XCTAssertTrue(app.buttons["review.reveal"].waitForExistence(timeout: 5))

        let initialLabel = app.descendants(matching: .any)["review.card"].firstMatch.label
        XCTAssertFalse(initialLabel.isEmpty)

        app.descendants(matching: .any)["review.card"].firstMatch.tap()
        XCTAssertTrue(app.buttons["review.good"].waitForExistence(timeout: 3))
        XCTAssertNotEqual(app.descendants(matching: .any)["review.card"].firstMatch.label, initialLabel)

        app.descendants(matching: .any)["review.card"].firstMatch.tap()
        XCTAssertTrue(app.buttons["review.reveal"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["review.good"].exists)
        XCTAssertEqual(app.descendants(matching: .any)["review.card"].firstMatch.label, initialLabel)

        app.buttons["review.reveal"].tap()
        XCTAssertTrue(app.buttons["review.good"].waitForExistence(timeout: 3))
        app.descendants(matching: .any)["review.card"].firstMatch.swipeLeft()
        XCTAssertTrue(app.buttons["review.reveal"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testSwipeRightRatesGood() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["words.due"].waitForExistence(timeout: 5))
        app.buttons["words.review"].tap()
        XCTAssertTrue(app.buttons["review.reveal"].waitForExistence(timeout: 5))
        app.buttons["review.reveal"].tap()
        XCTAssertTrue(app.buttons["review.good"].waitForExistence(timeout: 3))
        app.descendants(matching: .any)["review.card"].firstMatch.swipeRight()
        XCTAssertTrue(app.buttons["review.reveal"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testReviewSettingsKeepsTheRevealedCard() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["words.due"].waitForExistence(timeout: 5))
        app.buttons["words.review"].tap()
        XCTAssertTrue(app.buttons["review.reveal"].waitForExistence(timeout: 5))
        app.buttons["review.reveal"].tap()
        XCTAssertTrue(app.buttons["review.good"].waitForExistence(timeout: 3))

        app.buttons["review.settings"].tap()
        XCTAssertTrue(app.navigationBars["Session settings"].waitForExistence(timeout: 3))
        app.buttons["Close"].tap()
        XCTAssertTrue(app.buttons["review.good"].waitForExistence(timeout: 3))
        let card = app.descendants(matching: .any)["review.card"].firstMatch
        XCTAssertTrue(card.exists)
        XCTAssertTrue(card.label.contains("мимолетный") || card.label.contains("ephemeral"))
    }

    @MainActor
    func testLargeLibraryOpensCardsAndScrolls() throws {
        let app = launch(demo: false, extraArguments: ["-UITestLargeLibrary"])
        let firstRow = app.buttons.matching(identifier: "words.row").firstMatch
        XCTAssertTrue(firstRow.waitForExistence(timeout: 20))

        firstRow.tap()
        XCTAssertTrue(app.textFields["card.word"].waitForExistence(timeout: 5))
        app.buttons["card.close"].tap()
        XCTAssertTrue(firstRow.waitForExistence(timeout: 5))

        for _ in 0..<5 {
            app.swipeUp()
        }
        XCTAssertTrue(app.buttons.matching(identifier: "words.row").firstMatch.exists)
    }

    @MainActor
    func testLongPressOnAWordStartsItsReview() throws {
        let app = launch(demo: false, extraArguments: ["-UITestLargeLibrary"])
        let rows = app.buttons.matching(identifier: "words.row")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 20))

        rows.element(boundBy: 1).press(forDuration: 1)
        XCTAssertTrue(app.buttons["review.reveal"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["review.card"].firstMatch.label.contains("word 1"))
        XCTAssertFalse(app.textFields["card.word"].exists)

        app.buttons["review.close"].tap()
        let leave = app.buttons["End session"].firstMatch
        if leave.waitForExistence(timeout: 2) { leave.tap() }
        if app.buttons["review.done"].waitForExistence(timeout: 2) { app.buttons["review.done"].tap() }
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5))

        // A drag that starts on a row scrolls the list, a short tap still opens the word, a swipe deletes.
        let row = rows.element(boundBy: 2)
        let before = row.frame.minY
        row.press(forDuration: 0.05, thenDragTo: rows.firstMatch)
        XCTAssertNotEqual(row.frame.minY, before)
        XCTAssertFalse(app.buttons["review.reveal"].exists)
        rows.element(boundBy: 2).swipeLeft()
        XCTAssertTrue(app.buttons["Delete"].waitForExistence(timeout: 3))
        rows.element(boundBy: 2).swipeRight()
        rows.element(boundBy: 2).tap()
        XCTAssertTrue(app.textFields["card.word"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testABarOfTheLadderMovesTheWord() throws {
        let app = launch()
        XCTAssertTrue(app.staticTexts["ephemeral"].waitForExistence(timeout: 5))
        app.staticTexts["ephemeral"].tap()
        let ladder = app.descendants(matching: .any)["card.stats.ladder"].firstMatch
        let bottom = app.buttons["card.delete"]
        /// A tap finds the bars only on a page that has come to rest.
        func showLadder() {
            for _ in 0..<12 where !(ladder.exists && ladder.frame.maxY < bottom.frame.minY - 40) {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
                    .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
            }
            var place = CGFloat.nan
            while ladder.frame.minY != place {
                place = ladder.frame.minY
                Thread.sleep(forTimeInterval: 0.3)
            }
        }
        showLadder()
        let next = app.descendants(matching: .any)["card.stats.next"].firstMatch
        let title = ladder.label, position = ladder.value as? String, date = next.label
        func tapBar(_ index: Int) {
            // Eight short intervals and five long ones; the space between the two parts is 18 points.
            let slot = (ladder.frame.width - 18) / 13
            let x = slot * (CGFloat(index) + 0.5) + (index < 8 ? 0 : 18)
            ladder.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0)).withOffset(CGVector(dx: x, dy: ladder.frame.height - 50)).tap()
        }
        func wait(_ value: String) {
            let changed = NSPredicate { _, _ in MainActor.assumeIsolated { ladder.value as? String == value } }
            expectation(for: changed, evaluatedWith: nil)
            waitForExpectations(timeout: 3)
        }
        tapBar(8)
        wait("10 of 13")
        XCTAssertNotEqual(next.label, date)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "ladder-moved"
        shot.lifetime = .keepAlways
        add(shot)
        // The last done bar goes one step back.
        tapBar(8)
        wait("9 of 13")
        // A finger that slides along: saved where it is lifted, and the page does not move.
        func bar(_ index: Int) -> XCUICoordinate {
            let slot = (ladder.frame.width - 18) / 13
            return ladder.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: slot * (CGFloat(index) + 0.5) + (index < 8 ? 0 : 18), dy: ladder.frame.height - 50))
        }
        let top = ladder.frame.minY
        bar(2).press(forDuration: 0.05, thenDragTo: bar(11))
        wait("13 of 13")
        bar(11).press(forDuration: 0.05, thenDragTo: bar(4))
        wait("6 of 13")
        XCTAssertEqual(ladder.frame.minY, top, accuracy: 1)
        // Up and down still scrolls.
        // Down: on a large iPhone the page is at its end already.
        bar(5).press(forDuration: 0.05, thenDragTo: bar(5).withOffset(CGVector(dx: 0, dy: 60)))
        XCTAssertGreaterThan(ladder.frame.minY, top + 20)
        XCTAssertEqual(ladder.value as? String, "6 of 13")
        // Back where it was, with the old date. The page has slid on by itself.
        showLadder()
        let old = try XCTUnwrap(position.flatMap { Int($0.prefix { $0.isNumber }) })
        tapBar(old - 2)
        wait(try XCTUnwrap(position))
        XCTAssertEqual(ladder.label, title)
        XCTAssertEqual(next.label, date)
    }

    @MainActor
    func testAnswerHistoryOpensFromTheWordAndKeepsUnsavedChanges() throws {
        let app = launch()
        XCTAssertTrue(app.staticTexts["ephemeral"].waitForExistence(timeout: 5))
        app.staticTexts["ephemeral"].tap()
        let word = app.textFields["card.word"]
        XCTAssertTrue(word.waitForExistence(timeout: 5))
        word.tap()
        word.typeText("zz")
        let changed = word.value as? String
        XCTAssertTrue(changed?.contains("zz") == true)

        let history = app.buttons["card.stats.history"]
        // Rows behind the bottom buttons count as hittable, but a tap there does not reach them.
        let bottomButtons = app.buttons["card.delete"]
        for _ in 0..<12 where !(history.exists && history.isHittable && history.frame.maxY < bottomButtons.frame.minY) {
            // Above the keyboard, which would take the swipe.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.13)))
        }
        XCTAssertTrue(history.isHittable)
        history.tap()
        XCTAssertTrue(app.navigationBars["Answer history"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        XCTAssertFalse(app.buttons["card.save"].exists && app.buttons["card.save"].isHittable)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Good, '")).firstMatch.waitForExistence(timeout: 3))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.lifetime = .keepAlways
        add(shot)

        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(history.waitForExistence(timeout: 3))
        for _ in 0..<8 where !(word.exists && word.isHittable) { app.swipeDown() }
        XCTAssertEqual(word.value as? String, changed)
    }

    @MainActor
    func testWordStatisticsShowsSwipeCountsAndTime() throws {
        let app = launch()
        XCTAssertTrue(app.staticTexts["ephemeral"].waitForExistence(timeout: 5))
        app.staticTexts["ephemeral"].tap()

        let good = app.descendants(matching: .any)["card.stats.good"]
        let again = app.descendants(matching: .any)["card.stats.again"]
        let totalTime = app.descendants(matching: .any)["card.stats.totalTime"]
        XCTAssertTrue(good.waitForExistence(timeout: 5))
        XCTAssertTrue(good.label.contains("3"))
        XCTAssertTrue(again.label.contains("0"))
        XCTAssertTrue(totalTime.exists)
        XCTAssertFalse(totalTime.label.hasSuffix(", 0s"))
        let faces = app.descendants(matching: .any)["card.stats.faces"]
        XCTAssertTrue(faces.exists)
        XCTAssertFalse(faces.label.contains("0s / 0s"))
    }

    @MainActor
    func testSingleCardSwipeGoodUpdatesSummaryAndStatistics() throws {
        let app = launch()
        XCTAssertTrue(app.staticTexts["ephemeral"].waitForExistence(timeout: 5))
        app.staticTexts["ephemeral"].tap()
        XCTAssertTrue(app.buttons["card.review"].waitForExistence(timeout: 3))
        app.buttons["card.review"].tap()
        XCTAssertTrue(app.buttons["review.reveal"].waitForExistence(timeout: 5))

        app.descendants(matching: .any)["review.card"].firstMatch.swipeRight()
        XCTAssertTrue(app.buttons["review.done"].waitForExistence(timeout: 8))

        let good = app.descendants(matching: .any)["review.summary.good"]
        let reviewed = app.descendants(matching: .any)["review.summary.reviewed"]
        XCTAssertTrue(good.exists)
        XCTAssertTrue(reviewed.exists)
        XCTAssertTrue(good.label.contains("1"))
        XCTAssertTrue(reviewed.label.contains("1"))
        app.buttons["review.done"].tap()

        XCTAssertTrue(app.staticTexts["ephemeral"].waitForExistence(timeout: 5))
        app.staticTexts["ephemeral"].tap()
        let wordGood = app.descendants(matching: .any)["card.stats.good"]
        XCTAssertTrue(wordGood.waitForExistence(timeout: 5))
        XCTAssertTrue(wordGood.label.contains("4"))
    }

    @MainActor
    func testRevealedSingleCardSwipeGoodUpdatesSummary() throws {
        let app = launch()
        XCTAssertTrue(app.staticTexts["ephemeral"].waitForExistence(timeout: 5))
        app.staticTexts["ephemeral"].tap()
        XCTAssertTrue(app.buttons["card.review"].waitForExistence(timeout: 3))
        app.buttons["card.review"].tap()
        XCTAssertTrue(app.buttons["review.reveal"].waitForExistence(timeout: 5))
        app.buttons["review.reveal"].tap()
        XCTAssertTrue(app.buttons["review.good"].waitForExistence(timeout: 3))

        let card = app.descendants(matching: .any)["review.card"].firstMatch
        let start = card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.15, thenDragTo: start.withOffset(CGVector(dx: 220, dy: 8)))
        XCTAssertTrue(app.buttons["review.done"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.descendants(matching: .any)["review.summary.good"].label.contains("1"))
        XCTAssertTrue(app.descendants(matching: .any)["review.summary.reviewed"].label.contains("1"))
    }

    /// A new word is the last of the list, below the first screen.
    @MainActor
    private func openLastWord(_ word: String, _ app: XCUIApplication) {
        XCTAssertTrue(app.textFields["card.word"].waitForNonExistence(timeout: 5))
        app.swipeUp()
        XCTAssertTrue(app.staticTexts[word].waitForExistence(timeout: 5))
        // "Word added" lies over the end of the list for some seconds.
        XCTAssertTrue(app.staticTexts["Word added."].waitForNonExistence(timeout: 8))
        app.staticTexts[word].tap()
    }

    @MainActor
    func testNewWordSingleCardSwipeGoodUpdatesSummary() throws {
        let app = launch()
        app.openNewWord()
        XCTAssertTrue(app.textFields["card.word"].waitForExistence(timeout: 3))
        app.textFields["card.word"].tap()
        app.textFields["card.word"].typeText("swipeword")
        app.textFields["card.translation"].tap()
        app.textFields["card.translation"].typeText("свайп")
        app.buttons["card.save"].tap()
        openLastWord("swipeword", app)
        XCTAssertTrue(app.buttons["card.review"].waitForExistence(timeout: 3))
        app.buttons["card.review"].tap()
        XCTAssertTrue(app.buttons["review.reveal"].waitForExistence(timeout: 5))

        let card = app.descendants(matching: .any)["review.card"].firstMatch
        let start = card.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.5))
        start.press(forDuration: 0.2, thenDragTo: start.withOffset(CGVector(dx: 180, dy: 20)))
        XCTAssertTrue(app.buttons["review.done"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.descendants(matching: .any)["review.summary.good"].label.contains("1"))
        XCTAssertTrue(app.descendants(matching: .any)["review.summary.reviewed"].label.contains("1"))
    }

    @MainActor
    func testRealReviewUpdatesGoodCountAndTime() throws {
        let app = launch()
        app.openNewWord()
        XCTAssertTrue(app.textFields["card.word"].waitForExistence(timeout: 3))
        app.textFields["card.word"].tap()
        app.textFields["card.word"].typeText("timedword")
        app.textFields["card.translation"].tap()
        app.textFields["card.translation"].typeText("время")
        app.buttons["card.save"].tap()
        openLastWord("timedword", app)

        let review = app.buttons["card.review"]
        XCTAssertTrue(review.waitForExistence(timeout: 3))
        review.tap()
        XCTAssertTrue(app.buttons["review.reveal"].waitForExistence(timeout: 5))
        app.buttons["review.reveal"].tap()
        sleep(2)
        app.buttons["review.good"].tap()

        let summaryGood = app.descendants(matching: .any)["review.summary.good"]
        XCTAssertTrue(summaryGood.waitForExistence(timeout: 5))
        XCTAssertTrue(summaryGood.label.contains("1"))
        if app.buttons["review.done"].waitForExistence(timeout: 5) {
            app.buttons["review.done"].tap()
        } else {
            app.buttons["Close"].firstMatch.tap()
        }
        XCTAssertTrue(app.staticTexts["timedword"].waitForExistence(timeout: 5))
        app.staticTexts["timedword"].tap()

        let good = app.descendants(matching: .any)["card.stats.good"]
        let time = app.descendants(matching: .any)["card.stats.totalTime"]
        XCTAssertTrue(good.waitForExistence(timeout: 5))
        XCTAssertTrue(good.label.contains("1"))
        XCTAssertFalse(time.label.hasSuffix(", 0s"))
    }

    @MainActor
    func testDuplicateWordAlertNamesTheExistingStack() throws {
        let app = launch()
        app.openNewWord()
        XCTAssertTrue(app.textFields["card.word"].waitForExistence(timeout: 3))
        app.textFields["card.word"].tap()
        app.textFields["card.word"].typeText("ephemeral")
        app.textFields["card.translation"].tap()
        app.textFields["card.translation"].typeText("мимолетный")
        app.buttons["card.save"].tap()

        XCTAssertTrue(app.alerts["Word already saved"].waitForExistence(timeout: 5))
        XCTAssertTrue(
            app.alerts.staticTexts
                .matching(NSPredicate(format: "label CONTAINS[c] %@", "My words"))
                .firstMatch.exists
        )
    }

    @MainActor
    func testStatisticsScreenOpens() throws {
        let app = launch()
        app.buttons["words.more"].tap()
        let statistics = app.buttons["Statistics"].firstMatch
        XCTAssertTrue(statistics.waitForExistence(timeout: 3))
        statistics.tap()
        XCTAssertTrue(app.navigationBars["Statistics"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["statistics.range"].exists)
        XCTAssertTrue(app.staticTexts["Reviews"].exists)
        XCTAssertTrue(app.staticTexts["Good"].exists)
        XCTAssertTrue(app.staticTexts["Again"].exists)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "statistics"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    @MainActor
    func testWordCanBeMarkedFullyLearnedFromEditor() throws {
        let app = launch()
        XCTAssertTrue(app.staticTexts["ephemeral"].waitForExistence(timeout: 5))
        app.staticTexts["ephemeral"].tap()
        let mastery = app.buttons["card.markMastered"]
        XCTAssertTrue(mastery.waitForExistence(timeout: 5))
        mastery.tap()
        XCTAssertTrue(app.staticTexts["Fully learned"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["card.close"].exists)
    }

    @MainActor
    func testSwipeDeleteRemovesWordFromMainList() throws {
        let app = launch()
        let row = app.buttons
            .matching(identifier: "words.row")
            .matching(NSPredicate(format: "label CONTAINS[c] %@", "ephemeral"))
            .firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.swipeLeft()
        let delete = app.buttons["Delete"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 3))
        delete.tap()
        let confirm = app.alerts.buttons["Delete word"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 3), "a swipe must not delete learning history without asking")
        confirm.tap()
        XCTAssertFalse(app.staticTexts["ephemeral"].waitForExistence(timeout: 2))
    }

    @MainActor
    func testDeleteWordRequiresConfirmationAndRemovesRow() throws {
        let app = launch()
        XCTAssertTrue(app.staticTexts["ephemeral"].waitForExistence(timeout: 5))
        app.staticTexts["ephemeral"].tap()
        XCTAssertTrue(app.buttons["card.delete"].waitForExistence(timeout: 3))
        app.buttons["card.delete"].tap()
        let delete = app.alerts.buttons["Delete word"]
        XCTAssertTrue(delete.waitForExistence(timeout: 3))
        delete.tap()
        XCTAssertTrue(app.staticTexts["Words"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["ephemeral"].exists)
    }

    /// An iPhone stays upright, an iPad turns. What was typed is kept.
    @MainActor
    func testRotationPreservesEditorDraft() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["words.add"].waitForExistence(timeout: 5))
        app.openNewWord()
        let word = app.textFields["card.word"]
        XCTAssertTrue(word.waitForExistence(timeout: 3))
        word.tap()
        word.typeText("rotate")

        XCUIDevice.shared.orientation = .landscapeLeft
        addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(app.textFields["card.word"].waitForExistence(timeout: 3))
        XCTAssertEqual((app.textFields["card.word"].value as? String), "rotate")
        XCTAssertTrue(app.buttons["card.save"].exists)
        let turns = UIDevice.current.userInterfaceIdiom == .pad
        let window = app.windows.firstMatch
        let isTurned = NSPredicate { _, _ in MainActor.assumeIsolated { window.frame.width > window.frame.height } }
        if turns {
            expectation(for: isTurned, evaluatedWith: nil)
            waitForExpectations(timeout: 5)
        } else {
            Thread.sleep(forTimeInterval: 1.5)
            XCTAssertLessThan(window.frame.width, window.frame.height)
        }

        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(app.textFields["card.word"].waitForExistence(timeout: 3))
        app.buttons["card.close"].tap()
        let discard = app.buttons["Discard draft"]
        if discard.waitForExistence(timeout: 2) { discard.tap() }
    }


    @MainActor
    func testLanguageSwitchingIsLive() throws {
        let app = launch()
        openSettings(app)
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 3))

        let language = app.descendants(matching: .any)["settings.language"]
        XCTAssertTrue(language.waitForExistence(timeout: 3))
        language.tap()
        XCTAssertTrue(app.buttons["Deutsch"].waitForExistence(timeout: 3))
        app.buttons["Deutsch"].tap()
        XCTAssertTrue(app.navigationBars["Einstellungen"].waitForExistence(timeout: 5))
        let germanAppearance = app.staticTexts.matching(NSPredicate(format: "label ==[c] %@", "Darstellung")).firstMatch
        XCTAssertTrue(germanAppearance.waitForExistence(timeout: 5))

        let germanLanguage = app.descendants(matching: .any)["settings.language"]
        XCTAssertTrue(germanLanguage.waitForExistence(timeout: 3))
        germanLanguage.tap()
        XCTAssertTrue(app.buttons["Español"].waitForExistence(timeout: 3))
        app.buttons["Español"].tap()
        XCTAssertTrue(app.navigationBars["Ajustes"].waitForExistence(timeout: 5))
        let spanishAppearance = app.staticTexts.matching(NSPredicate(format: "label ==[c] %@", "Apariencia")).firstMatch
        XCTAssertTrue(spanishAppearance.waitForExistence(timeout: 5))

        app.descendants(matching: .any)["settings.language"].tap()
        XCTAssertTrue(app.buttons["English"].waitForExistence(timeout: 3))
        app.buttons["English"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testAccessibilityAuditOnWords() throws {
        let app = launch()
        XCTAssertTrue(app.staticTexts["Words"].waitForExistence(timeout: 5))
        // A short list: what the edge of the screen cuts or blurs cannot be measured, and the audit does not name it.
        app.buttons["words.filter.learned"].tap()
        XCTAssertTrue(app.staticTexts["mitigate"].waitForNonExistence(timeout: 3))
        try app.auditScreen()
    }

    @MainActor
    func testLargestAccessibilityTextKeepsActionsReachable() throws {
        let app = launch(
            extraArguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        )
        XCTAssertTrue(app.staticTexts["Words"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["words.add"].isHittable)
        XCTAssertTrue(app.buttons["words.review"].isHittable)
        app.openNewWord()
        XCTAssertTrue(app.textFields["card.word"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["card.save"].exists)
    }
}

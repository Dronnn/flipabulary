import XCTest

/// Every game from its first page to the result, played by the rules.
final class GameUITests: XCTestCase {
    private var app = XCUIApplication()
    private let words = Dictionary(uniqueKeysWithValues: """
    cat кошка,house дом,bread хлеб,water вода,friend друг,summer лето,winter зима,window окно,table стол,chair стул,garden сад,river река,forest лес,bridge мост,street улица,school школа,teacher учитель,doctor врач,market рынок,ticket билет,train поезд,plane самолёт,ship корабль,bicycle велосипед,morning утро,evening вечер,night ночь,cloud облако,rain дождь,snow снег,apple яблоко,cheese сыр,butter масло,spoon ложка,knife нож,mirror зеркало
    """.split(separator: ",").map { pair in
        let parts = pair.split(separator: " ").map(String.init)
        return (parts[0], parts[1])
    })

    override func setUp() { continueAfterFailure = false }

    @MainActor
    private func launch(_ game: String, words: String = "en", _ arguments: [String] = ["-DebugGameKnown"]) {
        app = XCUIApplication()
        app.launchArguments = ["-UITestInMemory", "-UITestResetPreferences", "-UITestDemoData", "-DebugRoute", "game", "-DebugGame", game, "-DebugGameWords", words]
        let extra = ProcessInfo.processInfo.environment["SCREENS_ARGS"].map { $0.split(separator: " ").map(String.init) }
        app.launchArguments += extra ?? ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchArguments += arguments
        app.launch()
    }

    @MainActor
    private func shot(_ name: String, after wait: TimeInterval = 0) {
        Thread.sleep(forTimeInterval: wait)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    private func any(_ name: String) -> XCUIElement { app.descendants(matching: .any)[name].firstMatch }

    @MainActor
    private func tap(_ name: String, line: UInt = #line) {
        XCTAssertTrue(any(name).waitForExistence(timeout: 8), name, line: line)
        any(name).tap()
    }

    @MainActor
    private func button(_ name: String, _ label: String) -> XCUIElement {
        app.buttons.matching(identifier: name).matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    /// Past the count before a game with a clock.
    @MainActor
    private func start(_ first: String, line: UInt = #line) {
        tap("game.start", line: line)
        XCTAssertTrue(any(first).waitForExistence(timeout: 10), first, line: line)
        let count = any("game.count")
        if count.exists { XCTAssertTrue(count.waitForNonExistence(timeout: 8), line: line) }
    }

    @MainActor
    private func seeResult(_ name: String, line: UInt = #line) {
        XCTAssertTrue(any("game.stars").waitForExistence(timeout: 15), "result", line: line)
        shot(name, after: 2)
        XCTAssertTrue(any("game.again").exists, line: line)
        any("game.done").tap()
        XCTAssertTrue(any("games.results").waitForExistence(timeout: 8), line: line)
    }

    @MainActor
    func testMemory() {
        launch("memory", [])
        // The rules come by themselves once.
        tap("game.start")
        shot("memory-0-rules", after: 1)
        tap("rules.play")
        XCTAssertTrue(any("memory.card").waitForExistence(timeout: 8))
        shot("memory-1-board", after: 1)
        let cards = app.buttons.matching(identifier: "memory.card"), count = cards.count
        var known: [String: Int] = [:], open = Set<Int>(), step = 0
        for index in 0..<count where !open.contains(index) {
            // The first of the pair may have been met before.
            cards.element(boundBy: index).tap()
            let text = cards.element(boundBy: index).value as? String ?? ""
            let partner = words[text] ?? words.first { $0.value == text }?.key ?? ""
            XCTAssertFalse(partner.isEmpty, text)
            known[text] = index
            if let place = known[partner] {
                cards.element(boundBy: place).tap()
                open.formUnion([index, place])
            } else if let next = (index + 1..<count).first(where: { !open.contains($0) }) {
                cards.element(boundBy: next).tap()
                let other = cards.element(boundBy: next).value as? String ?? ""
                known[other] = next
                if other == partner { open.formUnion([index, next]) }
            }
            step += 1
            if step == 2 { shot("memory-2-two") }
            if step == 4 { shot("memory-3-later", after: 0.6) }
        }
        // What is known now is joined.
        for index in 0..<count where !open.contains(index) {
            guard let text = known.first(where: { $0.value == index })?.key, let place = known[words[text] ?? words.first { $0.value == text }?.key ?? ""] else { continue }
            cards.element(boundBy: index).tap()
            cards.element(boundBy: place).tap()
            open.formUnion([index, place])
        }
        seeResult("memory-4-result")
    }

    @MainActor
    func testPairs() {
        launch("pairs")
        start("pairs.word")
        shot("pairs-1-board")
        let first = app.buttons.matching(identifier: "pairs.word").element(boundBy: 0).label
        let wrong = app.buttons.matching(identifier: "pairs.translation").allElementsBoundByIndex.first { $0.label != words[first] }
        button("pairs.word", first).tap()
        wrong?.tap()
        shot("pairs-2-wrong")
        var tries = 0, done: [String] = []
        while !any("game.stars").exists, tries < 30 {
            tries += 1
            // By the word, not by the value of the tile: that one is in the language of the app.
            let free = app.buttons.matching(identifier: "pairs.word").matching(NSPredicate(format: "NOT (label IN %@)", done)).firstMatch
            guard free.exists, free.isHittable else { Thread.sleep(forTimeInterval: 0.3); continue }
            let word = free.label
            free.tap()
            button("pairs.translation", words[word] ?? "").tap()
            done.append(word)
            if tries == 3 { shot("pairs-3-half") }
        }
        seeResult("pairs-4-result")
    }

    @MainActor
    func testSprint() {
        launch("sprint")
        start("sprint.card")
        shot("sprint-1-board")
        for step in 0..<70 {
            guard !any("game.stars").exists else { break }
            // Read in one picture of the screen: two questions one after the other could see two cards.
            guard let screen = try? app.snapshot() else { continue }
            let cards = Self.all("sprint.card", in: screen)
            guard let card = cards.last else { continue }
            let isRight = card.value as? String == "true"
            // The third answer is wrong on purpose.
            let button = any((step == 2) != isRight ? "sprint.right" : "sprint.wrong")
            guard button.exists, button.isHittable else { continue }
            button.tap()
            // The right translation is shown for a moment.
            if step == 2 {
                shot("sprint-2-wrong", after: 0.2)
                Thread.sleep(forTimeInterval: 1.6)
            }
            if step == 11 { shot("sprint-3-double", after: 0.2) }
        }
        XCTAssertTrue(any("game.stars").waitForExistence(timeout: 70))
        XCTAssertLessThanOrEqual(app.buttons.matching(identifier: "game.word").count, 2, "Only the mistake made on purpose")
        seeResult("sprint-4-result")
    }

    @MainActor
    private static func all(_ name: String, in tree: XCUIElementSnapshot) -> [XCUIElementSnapshot] {
        (tree.identifier == name ? [tree] : []) + tree.children.flatMap { all(name, in: $0) }
    }

    @MainActor
    func testOddOneOut() {
        launch("odd")
        start("odd.tile")
        shot("odd-1-board", after: 0.6)
        for step in 0..<10 {
            let odd = app.buttons.matching(identifier: "odd.tile").matching(NSPredicate(format: "value == 'odd'")).firstMatch
            XCTAssertTrue(odd.waitForExistence(timeout: 8), "question \(step)")
            if step == 1 {
                app.buttons.matching(identifier: "odd.tile").matching(NSPredicate(format: "value != 'odd'")).firstMatch.tap()
                shot("odd-2-wrong", after: 0.4)
            }
            odd.tap()
            if step == 0 { shot("odd-3-right", after: 0.5) }
            tap("odd.next")
        }
        seeResult("odd-4-result")
    }

    @MainActor
    func testBingo() {
        launch("bingo")
        start("bingo.tile")
        shot("bingo-1-board", after: 0.5)
        var last = "", calls = 0
        let end = Date().addingTimeInterval(150)
        while !any("game.stars").exists, Date() < end {
            let call = any("bingo.call")
            guard call.exists, call.label != last, let translation = words[call.label] else { Thread.sleep(forTimeInterval: 0.2); continue }
            last = call.label
            calls += 1
            if calls == 2 {
                app.buttons.matching(identifier: "bingo.tile").matching(NSPredicate(format: "label != %@", translation)).firstMatch.tap()
                shot("bingo-2-wrong", after: 0.3)
            }
            button("bingo.tile", translation).tap()
            if any("bingo.stamp").waitForExistence(timeout: 0.6) { shot("bingo-3-line-\(calls)", after: 0.3) }
        }
        seeResult("bingo-4-result")
    }

    @MainActor
    func testFallingWords() {
        launch("fall")
        start("fall.word")
        shot("fall-1-board", after: 1.5)
        var last = ""
        // A word stays through a fall of eight or more, then the others are left alone.
        // With VoiceOver nothing falls: the game is over after twenty caught words.
        for step in 0..<(UIAccessibility.isVoiceOverRunning ? 20 : 12) {
            let word = any("fall.word")
            for _ in 0..<20 where !word.exists || word.label == last { Thread.sleep(forTimeInterval: 0.1) }
            last = word.label
            guard let translation = words[last] else { XCTFail(last); return }
            if step == 1 {
                app.buttons.matching(identifier: "fall.answer").matching(NSPredicate(format: "label != %@", translation)).firstMatch.tap()
                shot("fall-2-wrong", after: 0.2)
            }
            button("fall.answer", translation).tap()
            if step == 7 { shot("fall-3-faster", after: 0.2) }
        }
        shot("fall-4-lost", after: 7.4)
        XCTAssertTrue(any("game.stars").waitForExistence(timeout: 60))
        seeResult("fall-5-result")
    }

    @MainActor
    func testWordSearch() {
        launch("search")
        start("search.grid")
        shot("search-1-board", after: 0.8)
        let grid = any("search.grid"), rows = (grid.value as? String ?? "").split(separator: "/").map(Array.init)
        XCTAssertGreaterThan(rows.count, 5)
        let slips = app.buttons.matching(identifier: "search.slip").allElementsBoundByIndex.map { $0.label.components(separatedBy: ",")[0] }
        XCTAssertGreaterThan(slips.count, 2)
        tap("search.help")
        shot("search-2-help", after: 0.6)
        for (index, translation) in slips.enumerated() {
            guard let word = words.first(where: { $0.value == translation })?.key, let line = place(of: word, in: rows) else { XCTFail(translation); return }
            func point(_ place: (Int, Int)) -> XCUICoordinate {
                let frame = grid.frame, cell = (frame.width - 20) / Double(rows.count)
                return grid.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 10 + (Double(place.1) + 0.5) * cell, dy: 10 + (Double(place.0) + 0.5) * cell))
            }
            if UIAccessibility.isVoiceOverRunning {
                point(line.0).tap()
                point(line.1).tap()
            } else {
                point(line.0).press(forDuration: 0.05, thenDragTo: point(line.1))
            }
            if index == 1 { shot("search-3-found", after: 0.9) }
        }
        seeResult("search-4-result")
    }

    private func place(of word: String, in rows: [[Character]]) -> ((Int, Int), (Int, Int))? {
        let letters = Array(word.uppercased())
        for row in rows.indices {
            for column in rows.indices {
                for (down, right) in [(0, 1), (1, 0), (1, 1), (-1, 1), (0, -1), (-1, 0), (-1, -1), (1, -1)] {
                    let end = (row + down * (letters.count - 1), column + right * (letters.count - 1))
                    guard rows.indices.contains(end.0), rows.indices.contains(end.1) else { continue }
                    if letters.indices.allSatisfy({ rows[row + down * $0][column + right * $0] == letters[$0] }) { return ((row, column), end) }
                }
            }
        }
        return nil
    }

    /// The keyboard of the phone counts every letter, as the keys on the screen do.
    @MainActor
    func testEveryLetterOfThePhoneKeyboardCounts() {
        launch("guess")
        start("guess.key")
        tap("guess.phone")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        // None of these is in a word of the test.
        for (index, letter) in "qxzjv".enumerated() {
            app.keyboards.keys[String(letter)].firstMatch.tap()
            XCTAssertEqual(any("guess.flower").label, index == 4 ? "1 petal" : "\(5 - index) petals", String(letter))
        }
    }

    /// The alphabet with the most letters: all of its keys are on the screen and can be tapped.
    @MainActor
    func testTheArmenianAlphabetFits() {
        launch("guess", words: "hy")
        start("guess.key")
        shot("guess-armenian", after: 0.8)
        let keys = app.buttons.matching(identifier: "guess.key")
        XCTAssertGreaterThanOrEqual(keys.count, 38)
        for index in [0, keys.count - 1] { XCTAssertTrue(keys.element(boundBy: index).isHittable, "\(index)") }
    }

    /// "ու" is one letter, though the keyboard needs two characters for it: one petal at most.
    @MainActor
    func testArmenianUIsOneLetterOnTheKeyboard() {
        let armenian = [
            "кошка": "կատու", "школа": "դպրոց", "яблоко": "խնձոր", "вода": "ջուր", "друг": "ընկեր", "время": "ժամանակ", "море": "ծով",
            "небо": "երկինք", "дерево": "ծառ", "стул": "աթոռ", "сумка": "պայուսակ", "молоко": "կաթ", "больница": "հիվանդանոց", "библиотека": "գրադարան"
        ]
        launch("guess", words: "hy")
        start("guess.key")
        XCTAssertTrue(app.buttons["ու"].exists)
        tap("guess.phone")
        for step in 0..<5 {
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8))
            Thread.sleep(forTimeInterval: 0.8)
            guard let word = armenian[any("guess.translation").label] else { return XCTFail(any("guess.translation").label) }
            app.typeText("ու")
            Thread.sleep(forTimeInterval: 0.5)
            XCTAssertEqual(any("guess.flower").label, word.contains("ու") ? "6 petals" : "5 petals", word)
            if step == 0 { shot("guess-armenian-phone") }
            app.typeText(word)
            XCTAssertTrue(any("guess.next").waitForExistence(timeout: 5), word)
            XCTAssertEqual(any("guess.flower").label, word.contains("ու") ? "6 petals" : "5 petals", word)
            shot("guess-armenian-\(step)")
            any("guess.next").tap()
        }
    }

    @MainActor
    func testGuessTheWord() {
        launch("guess")
        start("guess.key")
        shot("guess-1-board", after: 0.8)
        for step in 0..<5 {
            XCTAssertTrue(any("guess.translation").waitForExistence(timeout: 8))
            let translation = any("guess.translation").label
            guard let word = words.first(where: { $0.value == translation })?.key else { XCTFail(translation); return }
            if step == 0 {
                tap("guess.open")
                for letter in "zqx" { button("guess.key", String(letter)).tap() }
                shot("guess-2-petals", after: 1)
            }
            if step == 1 {
                // The keyboard of the phone.
                tap("guess.phone")
                XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8))
                shot("guess-3-phone", after: 0.8)
                app.typeText(word)
            }
            // The keyboard that was chosen stays for the next word.
            if step == 2 {
                XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8))
                tap("guess.keys")
                XCTAssertTrue(any("guess.key").waitForExistence(timeout: 5))
            }
            for letter in Set(word) where !any("guess.next").exists {
                let key = button("guess.key", String(letter))
                if key.exists, key.isEnabled { key.tap() }
            }
            XCTAssertTrue(any("guess.next").waitForExistence(timeout: 5), word)
            if step == 0 { shot("guess-4-solved", after: 0.8) }
            any("guess.next").tap()
            Thread.sleep(forTimeInterval: 0.4)
        }
        seeResult("guess-5-result")
    }

    @MainActor
    func testPauseChoiceAndResults() {
        launch("pairs")
        tap("game.words")
        XCTAssertTrue(any("games.take").waitForExistence(timeout: 8))
        shot("words-choice", after: 0.6)
        tap("games.take")
        start("pairs.word")
        app.buttons.matching(identifier: "pairs.word").firstMatch.tap()
        tap("game.close")
        XCTAssertTrue(any("game.goOn").waitForExistence(timeout: 5))
        shot("pause", after: 0.6)
        any("game.goOn").tap()
        XCTAssertTrue(any("game.goOn").waitForNonExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 3)
        tap("game.close")
        tap("game.end")
        XCTAssertTrue(any("games.pairs").waitForExistence(timeout: 8))
        XCTAssertFalse(any("games.results").exists, "A game that was not finished has no result")
        shot("list", after: 0.8)
    }

    @MainActor
    func testANewStackFromMyWords() {
        launch("memory")
        app.terminate()
        app.launchArguments[app.launchArguments.firstIndex(of: "game")!] = "stacksWithWords"
        app.launch()
        tap("stacks.fromWords")
        XCTAssertTrue(any("gather.word").waitForExistence(timeout: 10))
        shot("gather-1-words", after: 0.6)
        XCTAssertFalse(app.buttons["gather.next"].isEnabled)
        any("gather.search").tap()
        any("gather.search").typeText("tr")
        tap("gather.selectAll")
        shot("gather-2-search", after: 0.4)
        app.buttons["Clear search"].firstMatch.exists ? app.buttons["Clear search"].firstMatch.tap() : ()
        app.buttons.matching(identifier: "gather.word").element(boundBy: 0).tap()
        tap("gather.next")
        XCTAssertTrue(any("gather.name").waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The name can be typed at once, with reduced motion too")
        any("gather.name").typeText("For the test")
        shot("gather-3-name", after: 0.8)
        any("gather.create").tap()
        XCTAssertTrue(app.staticTexts["For the test"].waitForExistence(timeout: 8))
        shot("gather-4-done", after: 0.6)
    }
}

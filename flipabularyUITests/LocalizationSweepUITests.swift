import XCTest

/// Walks the app with Russian chosen in the app while the device stays in English, and fails on any
/// visible text or VoiceOver label that is still an English catalog string (or built from one).
final class LocalizationSweepUITests: XCTestCase {
    private static let catalogURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("flipabulary/Resources/Localizable.xcstrings")

    /// English templates that read differently in Russian, as full-match patterns.
    private static let englishTemplates: [(key: String, regex: NSRegularExpression)] = {
        guard let data = try? Data(contentsOf: catalogURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let strings = json["strings"] as? [String: Any] else { return [] }
        let specifier = try! NSRegularExpression(pattern: #"%(?:\d+\$)?(?:lld|ld|d|@|lf|f|\.\d+f)"#)
        return strings.compactMap { key, value in
            let ru = ((value as? [String: Any])?["localizations"] as? [String: Any])?["ru"] as? [String: Any]
            let translation = (ru?["stringUnit"] as? [String: Any])?["value"] as? String
            guard let translation, translation != key else { return nil }
            let range = NSRange(key.startIndex..., in: key)
            let fixedText = specifier.stringByReplacingMatches(in: key, range: range, withTemplate: "")
            // Templates with too little fixed text ("%@, %@", "%@ %lld") would match anything.
            guard fixedText.unicodeScalars.filter(CharacterSet.letters.contains).count >= 3 else { return nil }
            var pattern = ""
            var last = key.startIndex
            for match in specifier.matches(in: key, range: range) {
                let r = Range(match.range, in: key)!
                pattern += NSRegularExpression.escapedPattern(for: String(key[last..<r.lowerBound])) + ".+?"
                last = r.upperBound
            }
            pattern += NSRegularExpression.escapedPattern(for: String(key[last...]))
            guard let regex = try? NSRegularExpression(pattern: "^" + pattern + "$", options: [.dotMatchesLineSeparators]) else { return nil }
            return (key, regex)
        }
    }()

    /// The samples of the onboarding: English words are what a Russian learner sees on purpose.
    private static let learnedEnglish: Set<String> = [
        "ephemeral", "ubiquitous", "mitigate", "resilient", "ambiguous", "lemon", "milk", "friend", "cheese", "monkey",
        "Success can be ephemeral.", "Phones are ubiquitous today.", "Trees can mitigate the heat.", "Cats are resilient.",
        "His message was ambiguous.", "I drink tea with lemon.", "The cat stole my milk.", "My friend sings in the shower.",
        "The mouse dreams of cheese.", "The monkey took my hat."
    ]

    private var leaks: [String: Set<String>] = [:]

    @MainActor
    private func launch(_ extra: [String] = [], demo: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        // The device stays in English; the app hands its language to the system, so text drawn by iOS
        // (the back button) follows from the next launch, as it does for a learner who picks a language.
        app.launchArguments = ["-UITestInMemory", "-UITestResetPreferences", "-DebugSupportPreview",
                               "-DebugLanguage", "ru"]
        if demo { app.launchArguments.append("-UITestDemoData") }
        app.launchArguments += extra
        app.launch()
        return app
    }

    /// Every label and value on screen, taken from one accessibility snapshot.
    @MainActor
    private func check(_ app: XCUIApplication, _ screen: String) {
        let description = app.debugDescription
        let regex = try! NSRegularExpression(pattern: #"(?:label|value|placeholderValue): '((?:[^'\\]|\\.)*)'"#)
        let range = NSRange(description.startIndex..., in: description)
        for match in regex.matches(in: description, range: range) {
            guard let r = Range(match.range(at: 1), in: description) else { continue }
            let text = String(description[r])
            guard text.rangeOfCharacter(from: .letters) != nil else { continue }
            let textRange = NSRange(text.startIndex..., in: text)
            for template in Self.englishTemplates where !Self.learnedEnglish.contains(template.key) && template.regex.firstMatch(in: text, range: textRange) != nil {
                leaks["\(text)  [\(template.key)]", default: []].insert(screen)
            }
        }
    }

    @MainActor
    private func reportLeaks() {
        let lines = leaks.keys.sorted().map { "\($0) on \(leaks[$0]!.sorted().joined(separator: ", "))" }
        XCTAssertTrue(lines.isEmpty, "English text in a Russian app:\n" + lines.joined(separator: "\n"))
    }

    @MainActor
    func testEveryMainScreenIsRussianWhenRussianIsChosenInTheApp() throws {
        XCTAssertFalse(Self.englishTemplates.isEmpty, "catalog not found at \(Self.catalogURL.path)")

        var app = launch()
        XCTAssertTrue(app.buttons["words.due"].waitForExistence(timeout: 8))
        app.terminate()
        app = launch()
        XCTAssertTrue(app.buttons["words.due"].waitForExistence(timeout: 8))
        check(app, "Words")

        for route in ["settings", "rules", "widgets", "reminders", "stacks", "stackSettings", "editor", "editorEdit", "support", "review"] {
            app.terminate()
            app = launch(["-DebugRoute", route])
            // A route that silently fails leaves the Words screen up, and the sweep would check it again.
            let opened: XCUIElement = switch route {
            case "editor", "editorEdit": app.textFields["card.word"]
            case "review": app.descendants(matching: .any)["review.card"]
            case "support": app.descendants(matching: .any)["support.donate"]
            default: app.navigationBars.firstMatch
            }
            XCTAssertTrue(opened.waitForExistence(timeout: 8), "route \(route) did not open")
            sleep(1)
            check(app, route)
            if route == "review" {
                let card = app.descendants(matching: .any)["review.card"]
                if card.waitForExistence(timeout: 3) {
                    card.tap()
                    sleep(1)
                    check(app, "review (answer)")
                }
            }
            if route == "editor" {
                let word = app.textFields["card.word"]
                if word.waitForExistence(timeout: 3) {
                    app.buttons["card.save"].firstMatch.tap()
                    sleep(1)
                    check(app, "editor (validation)")
                }
            }
            if route == "settings" {
                let statistics = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Статистика'")).firstMatch
                if statistics.waitForExistence(timeout: 3) {
                    statistics.tap()
                    sleep(3)
                    check(app, "statistics")
                }
            }
        }

        app.terminate()
        app = launch(["-UITestOnboarding", "-DebugTopicSets", "ok"])
        let next = app.buttons["onboarding.next"]
        var step = 0
        while next.waitForExistence(timeout: 3), step < 12 {
            check(app, "onboarding \(step + 1)")
            next.tap()
            step += 1
            sleep(1)
        }
        reportLeaks()
    }
}

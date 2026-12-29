import XCTest

extension XCUIApplication {
    /// "+" shows all ways to new words, the first one is a word written by oneself.
    @MainActor
    func openNewWord() {
        buttons["words.add"].firstMatch.tap()
        let word = buttons["words.add.word"].firstMatch
        XCTAssertTrue(word.waitForExistence(timeout: 5))
        word.tap()
    }

    /// Contrast, size of the buttons, descriptions and cut texts of what is on the screen.
    @MainActor
    func auditScreen() throws {
        let screen = windows.firstMatch.frame
        try performAccessibilityAudit(for: [.contrast, .hitRegion, .sufficientElementDescription, .textClipped]) { issue in
            // What the edge of the screen cuts off has no picture to measure: the rest of it is black.
            guard issue.auditType == .contrast, let element = issue.element else { return false }
            return !screen.contains(element.frame)
        }
    }

    /// The list of languages is long: the learner finds one by its name, in English too.
    @MainActor
    func chooseLanguage(_ code: String, line: UInt = #line) {
        let search = descendants(matching: .any)["topic.language.search"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5), line: line)
        search.tap()
        search.typeText(Locale(identifier: "en").localizedString(forLanguageCode: code) ?? code)
        let language = descendants(matching: .any)["topic.language.\(code)"].firstMatch
        XCTAssertTrue(language.waitForExistence(timeout: 5), "\(code) is not in the list", line: line)
        language.tap()
    }
}

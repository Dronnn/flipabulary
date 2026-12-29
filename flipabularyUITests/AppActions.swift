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
}

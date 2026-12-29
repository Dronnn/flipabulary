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
}

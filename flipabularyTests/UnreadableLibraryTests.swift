import XCTest
@testable import flipabulary

final class UnreadableLibraryTests: XCTestCase {
    /// A library that cannot be opened must never be replaced by an empty or temporary one.
    @MainActor
    func testUnreadableLibraryIsReportedAndLeftUntouched() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("unreadable-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("library.store")
        let content = Data(repeating: 7, count: 8_192)
        try content.write(to: url)

        XCTAssertNil(PersistenceContainer.make(at: url))
        XCTAssertEqual(try Data(contentsOf: url), content)
    }
}

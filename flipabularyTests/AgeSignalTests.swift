import DeclaredAgeRange
import XCTest
@testable import flipabulary

@MainActor
final class AgeSignalTests: XCTestCase {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "AgeSignalTests")
    private var marker: URL { folder.appending(path: "asked") }
    private var requests = 0

    override func setUp() async throws { reset() }
    override func tearDown() async throws { reset() }

    private func reset() {
        try? FileManager.default.removeItem(at: folder)
        requests = 0
    }

    /// One launch of the app.
    private func launch(
        required: Result<Bool, any Error> = .success(true), isFree: Bool = true, failure: (any Error)? = nil
    ) async {
        await AgeSignal(marker: marker, isRequired: { try required.get() }).askIfRequired(mayAsk: { isFree }) {
            requests += 1
            if let failure { throw failure }
        }
    }

    func testAsksOnceWhereTheLawWantsIt() async {
        await launch()
        await launch()
        XCTAssertEqual(requests, 1)
    }

    func testDoesNotAskElsewhereButAsksAfterMoving() async {
        await launch(required: .success(false))
        XCTAssertEqual(requests, 0)
        await launch()
        XCTAssertEqual(requests, 1)
    }

    func testAsksLaterWhenTheSystemDoesNotKnow() async {
        await launch(required: .failure(URLError(.unknown)))
        XCTAssertEqual(requests, 0)
        await launch()
        XCTAssertEqual(requests, 1)
    }

    func testARefusalIsAnAnswer() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("iOS 27") }
        for refusal in [AgeRangeService.Error.notAvailable, .declinedOnboarding] {
            reset()
            await launch(failure: refusal)
            await launch()
            XCTAssertEqual(requests, 1)
        }
    }

    func testAsksAgainAfterAFailure() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("iOS 27") }
        for failure in [AgeRangeService.Error.network, .invalidAccount, .invalidRequest] {
            reset()
            await launch(failure: failure)
            await launch()
            XCTAssertEqual(requests, 2)
        }
    }

    func testWaitsWhenAnotherScreenHasOpened() async {
        await launch(isFree: false)
        XCTAssertEqual(requests, 0)
        await launch()
        XCTAssertEqual(requests, 1)
    }

    func testTwoWindowsAskOnce() async {
        let signal = AgeSignal(marker: marker, isRequired: { await Task.yield(); return true })
        let first = Task { await signal.askIfRequired(mayAsk: { true }) { requests += 1 } }
        let second = Task { await signal.askIfRequired(mayAsk: { true }) { requests += 1 } }
        await first.value
        await second.value
        XCTAssertEqual(requests, 1)
    }

    func testTheMarkerIsEmptyAndStaysOnThisDevice() async throws {
        await launch()
        XCTAssertEqual(try Data(contentsOf: marker), Data())
        XCTAssertEqual(try marker.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
    }
}

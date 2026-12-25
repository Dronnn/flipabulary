import DeclaredAgeRange
import XCTest
@testable import flipabulary

@MainActor
final class AgeSignalTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "AgeSignalTests"
    private var requests = 0

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
        requests = 0
    }

    override func tearDown() async throws { defaults.removePersistentDomain(forName: suite) }

    /// One launch of the app.
    private func launch(required: Result<Bool, any Error> = .success(true), failure: (any Error)? = nil) async {
        let signal = AgeSignal(defaults: defaults, isRequired: { try required.get() }, request: { _ in
            self.requests += 1
            if let failure { throw failure }
        })
        await signal.askIfRequired(in: UIViewController())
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
            defaults.removePersistentDomain(forName: suite)
            requests = 0
            await launch(failure: refusal)
            await launch()
            XCTAssertEqual(requests, 1)
        }
    }

    func testAsksAgainAfterAFailure() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("iOS 27") }
        for failure in [AgeRangeService.Error.network, .invalidAccount, .invalidRequest] {
            defaults.removePersistentDomain(forName: suite)
            requests = 0
            await launch(failure: failure)
            await launch()
            XCTAssertEqual(requests, 2)
        }
    }

    func testNothingButTheQuestionIsKept() async {
        await launch()
        XCTAssertEqual(defaults.persistentDomain(forName: suite)?.keys.sorted(), [AgeSignal.askedKey])
    }
}

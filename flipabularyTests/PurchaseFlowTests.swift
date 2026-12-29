import StoreKit
import StoreKitTest
import XCTest
@testable import flipabulary

/// Money: the StoreKit code of the app itself with the local catalogue.
@MainActor
final class PurchaseFlowTests: XCTestCase {
    private static var isHeard = false
    private var session: SKTestSession!
    private var defaults: UserDefaults!
    private var tipsBefore: [String]?
    private let suite = "PurchaseFlowTests"
    private let tipsKey = "flipabulary.support.processedTransactions.v1"
    private let clock = MutableClock(now: testDate("2026-12-22T10:00:00Z"))
    private let forever = PracticeTariff.forever.productID
    private let coffee = "com.mrmaier.flipabulary.support.coffee"
    private let lunch = "com.mrmaier.flipabulary.support.lunch"
    private let month = PracticeTariff.month.productID
    private let offline = StoreKitError.networkError(URLError(.notConnectedToInternet))

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
        session = try SKTestSession(configurationFileNamed: "Flipabulary")
        try await reset()
        if !Self.isHeard {
            try await waitUntilStoreKitIsHeard()
            try await reset()
        }
        tipsBefore = UserDefaults.standard.stringArray(forKey: tipsKey)
        UserDefaults.standard.removeObject(forKey: tipsKey)
    }

    override func tearDown() async throws {
        try await reset()
        session = nil
        defaults.removePersistentDomain(forName: suite)
        UserDefaults.standard.set(tipsBefore, forKey: tipsKey)
    }

    /// Once in a process: StoreKit tells nothing of what happens in the moment the first listener begins.
    private func waitUntilStoreKitIsHeard() async throws {
        let listener = Task {
            for await update in Transaction.updates {
                await update.unsafePayloadValue.finish()
                Self.isHeard = true
            }
        }
        defer { listener.cancel() }
        for slot in SupportSlot.all where !Self.isHeard {
            try await session.buyProduct(identifier: slot.productID)
            for _ in 0..<20 where !Self.isHeard { try await Task.sleep(for: .milliseconds(50)) }
        }
        XCTAssertTrue(Self.isHeard, "StoreKit is not connected to the test session")
    }

    private func reset() async throws {
        session.resetToDefaultState()
        session.disableDialogs = true
        try await session.setSimulatedError(nil, forAPI: .loadProducts)
        try await session.setSimulatedError(nil, forAPI: .purchase)
        try await session.setSimulatedError(nil, forAPI: .verification)
        try await session.setSimulatedError(nil, forAPI: .appStoreSync)
        for transaction in session.allTransactions() { try session.deleteTransaction(identifier: transaction.identifier) }
        try await wait("nothing is left of the last test") {
            try? await self.settle()
            for await _ in Transaction.all { return false }
            return true
        }
    }

    // MARK: - Words by topic

    func testTheSetsAreBoughtApartFromCram() async throws {
        let store = StoreKitTopicStore()
        let price = await store.price()
        XCTAssertEqual(price, "$0.99")
        let before = await store.proof()
        XCTAssertNil(before)

        let outcome = try await store.purchase()
        XCTAssertEqual(outcome, .bought)
        try await wait("the sets are paid") { await store.proof() != nil }
        let owned = await StoreKitPracticeStore().owned()
        XCTAssertTrue(owned.isEmpty, "The sets do not open Cram")

        try session.refundTransaction(identifier: XCTUnwrap(session.allTransactions().first).identifier)
        try await wait("money given back closes the sets") { await store.proof() == nil }
    }

    func testCramDoesNotOpenTheSets() async throws {
        try await session.buyProduct(identifier: month)
        let store = StoreKitTopicStore()
        try await wait("Cram is paid") {
            for await item in Transaction.currentEntitlements where item.unsafePayloadValue.productID == self.month { return true }
            return false
        }
        let proof = await store.proof()
        XCTAssertNil(proof)

        // Two groups: one subscription must not end the other.
        let products = try await Product.products(for: [month, StoreKitTopicStore.productID])
        XCTAssertEqual(Set(products.compactMap(\.subscription?.subscriptionGroupID)).count, 2)
        try await session.buyProduct(identifier: StoreKitTopicStore.productID)
        try await wait("both are paid") {
            var paid: Set<String> = []
            for await item in Transaction.currentEntitlements { paid.insert(item.unsafePayloadValue.productID) }
            return paid.isSuperset(of: [self.month, StoreKitTopicStore.productID])
        }
    }

    func testAPurchaseOfTheSetsOutsideTheAppIsHeardAndFinished() async throws {
        let store = StoreKitTopicStore()
        var heard = 0
        store.observe { heard += 1 }
        try await session.buyProduct(identifier: StoreKitTopicStore.productID)
        try await wait("the purchase is heard") { heard > 0 }
        try await wait("nothing is left unfinished") {
            for await _ in Transaction.unfinished { return false }
            return true
        }
    }

    /// The app after a start. The free days are over unless a test needs them.
    private func launch(
        usedDays: [String] = ["2000-01-01", "2000-01-02", "2000-01-03"], loadsOffers: Bool = true, store: PracticePurchasing? = nil
    ) async throws -> PracticeAccess {
        defaults.set(usedDays, forKey: "flipabulary.practice.freeDays.v1")
        let access = PracticeAccess(store: store ?? StoreKitPracticeStore(), defaults: defaults, clock: clock, calendar: { testCalendar() })
        await access.refresh()
        if loadsOffers {
            try await settle()
            _ = try await access.store.offers()
        }
        return access
    }

    /// The store of the app, counting how often it was read. A deaf one passes no news on.
    private final class WatchedStore: PracticePurchasing {
        private let real = StoreKitPracticeStore()
        private let isDeaf: Bool
        private(set) var readings = 0

        init(isDeaf: Bool = false) { self.isDeaf = isDeaf }

        func offers() async throws -> [PracticeOffer] { try await real.offers() }
        func purchase(_ tariff: PracticeTariff) async throws -> PracticePurchaseOutcome { try await real.purchase(tariff) }
        func restore() async throws -> Bool { try await real.restore() }
        func observe(_ onChange: @escaping @MainActor () async -> Void) { if !isDeaf { real.observe(onChange) } }
        func owned() async -> Set<PracticeTariff> {
            let owned = await real.owned()
            readings += 1
            return owned
        }
    }

    /// The app reads at the start by itself, and `launch` once more. After both only news or a request can open Cram.
    private func launchAndWaitForTheReadings(_ store: WatchedStore) async throws -> PracticeAccess {
        let access = try await launch(store: store)
        try await wait("the readings of the start are over") { store.readings == 2 }
        XCTAssertFalse(access.isUnlocked)
        return access
    }

    private func transaction(of productID: String, file: StaticString = #filePath, line: UInt = #line) throws -> SKTestTransaction {
        let found = session.allTransactions().filter { $0.productIdentifier == productID }
        XCTAssertEqual(found.count, 1, "one purchase of \(productID)", file: file, line: line)
        return try XCTUnwrap(found.first, file: file, line: line)
    }

    private func wait(
        _ what: String, file: StaticString = #filePath, line: UInt = #line, until isTrue: () async -> Bool
    ) async throws {
        for _ in 0..<100 {
            if await isTrue() { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTFail("Waited in vain: \(what)", file: file, line: line)
    }

    private func isEverythingFinished() async -> Bool {
        for await _ in Transaction.unfinished { return false }
        return true
    }

    /// What is not finished comes again at every start. For tips and the purchase forever.
    ///
    /// The list on the device can be older than the finishing, also for good; asking the store brings it up to date.
    private func assertEverythingIsFinished(file: StaticString = #filePath, line: UInt = #line) async throws {
        try await wait("everything is finished", file: file, line: line) {
            if await self.isEverythingFinished() { return true }
            try? await self.settle()
            return await self.isEverythingFinished()
        }
    }

    /// For subscriptions: the simulated store lists them as unfinished again whenever it is asked. The app finishes
    /// at every start what it finds.
    private func assertAStartFinishesEverything(file: StaticString = #filePath, line: UInt = #line) async throws {
        var starts: [StoreKitPracticeStore] = []
        try await wait("a start finishes everything", file: file, line: line) {
            if await self.isEverythingFinished() { return true }
            starts.append(StoreKitPracticeStore())
            starts.last?.observe {}
            return false
        }
    }

    /// Between two events: the simulated store loses one that comes while it still works on the last.
    private func settle() async throws { try await AppStore.sync() }

    // MARK: Cram

    func testEveryTariffOpensCramAtOnceAndAfterARestart() async throws {
        for (index, tariff) in PracticeTariff.allCases.enumerated() {
            var access = try await launch()
            let before = await access.canStart()
            XCTAssertFalse(before, "\(tariff)")
            let outcome = try await access.purchase(tariff)
            XCTAssertEqual(outcome, .bought, "\(tariff)")
            XCTAssertEqual(access.owned, [tariff])
            XCTAssertEqual(session.allTransactions().count, index + 1, "paid once")
            if tariff == .forever { try await assertEverythingIsFinished() }
            try await settle()
            access = try await launch(loadsOffers: false)
            XCTAssertEqual(access.owned, [tariff], "after a restart")
            try await assertAStartFinishesEverything()
            if tariff == .forever {
                try session.refundTransaction(identifier: transaction(of: forever).identifier)
            } else {
                try session.expireSubscription(productIdentifier: tariff.productID)
            }
            clock.advance(by: 61)
            try await wait("\(tariff) is over") { await access.refresh(); return !access.isUnlocked }
            try await settle()
        }
    }

    func testPurchasesFromOutsideAreHeardOf() async throws {
        let access = try await launchAndWaitForTheReadings(WatchedStore())
        try await session.buyProduct(identifier: PracticeTariff.year.productID)
        try await wait("heard of from outside") { access.owned == [.year] }
    }

    func testACancelledPurchaseOpensNothing() async throws {
        let access = try await launch()
        try await session.setSimulatedError(.generic(.userCancelled), forAPI: .purchase)
        let outcome = try await access.purchase(.year)
        XCTAssertEqual(outcome, .cancelled)
        let canStart = await access.canStart()
        XCTAssertFalse(canStart || access.isPending || access.isPurchasing)
    }

    func testAFailedPurchaseOpensNothingAndCanBeRepeated() async throws {
        let access = try await launch()
        for failure in [SKTestFailures.Purchase.generic(offline), .purchase(.purchaseNotAllowed), .purchase(.productUnavailable)] {
            try await session.setSimulatedError(failure, forAPI: .purchase)
            do {
                let outcome = try await access.purchase(.year)
                XCTFail("\(failure) was reported as \(String(describing: outcome))")
            } catch {
                XCTAssertFalse(error is CancellationError || error.localizedDescription.isEmpty, "the window shows this text")
            }
            let canStart = await access.canStart()
            XCTAssertFalse(canStart || access.isPending || access.isPurchasing)
        }
        try await session.setSimulatedError(nil, forAPI: .purchase)
        let outcome = try await access.purchase(.year)
        XCTAssertEqual(outcome, .bought)
    }

    func testAPurchaseWithAWrongSignatureOpensNothing() async throws {
        let access = try await launch()
        try await session.setSimulatedError(.verification(.invalidSignature), forAPI: .verification)
        do {
            let outcome = try await access.purchase(.forever)
            XCTFail("reported as \(String(describing: outcome))")
        } catch SupportPurchaseError.unverified {}
        let canStart = await access.canStart()
        XCTAssertFalse(canStart)
    }

    func testAParentApprovesWhileTheAppIsOpen() async throws {
        var access = try await launch()
        session.askToBuyEnabled = true
        let outcome = try await access.purchase(.forever)
        XCTAssertEqual(outcome, .pending)
        let canStart = await access.canStart()
        XCTAssertFalse(canStart, "not paid yet")
        XCTAssertTrue(access.isPending)
        let waiting = try transaction(of: forever)
        try session.approveAskToBuyTransaction(identifier: waiting.identifier)
        try await wait("the approval opens Cram by itself") { access.isUnlocked }
        XCTAssertFalse(access.isPending)
        try await assertEverythingIsFinished()
        access = try await launch(loadsOffers: false)
        XCTAssertEqual(access.owned, [.forever])
    }

    func testAParentApprovesWhileTheAppIsClosed() async throws {
        var access: PracticeAccess? = try await launch()
        session.askToBuyEnabled = true
        _ = try await access?.purchase(.forever)
        access = nil
        let waiting = try transaction(of: forever)
        try session.approveAskToBuyTransaction(identifier: waiting.identifier)
        let next = try await launch(loadsOffers: false)
        try await wait("open after the start") { next.owned == [.forever] }
        try await assertEverythingIsFinished()
    }

    func testAParentDeclinesAndCramStaysClosed() async throws {
        let access = try await launch()
        session.askToBuyEnabled = true
        _ = try await access.purchase(.forever)
        let waiting = try transaction(of: forever)
        try session.declineAskToBuyTransaction(identifier: waiting.identifier)
        var canStart = await access.canStart()
        XCTAssertFalse(canStart)
        session.askToBuyEnabled = false
        let outcome = try await access.purchase(.month)
        XCTAssertEqual(outcome, .bought, "another try is possible")
        canStart = await access.canStart()
        XCTAssertTrue(canStart)
        XCTAssertFalse(access.isPending)
    }

    func testWithoutTheStoreNothingIsSoldAndWhatIsPaidStaysOpen() async throws {
        try await session.setSimulatedError(.generic(offline), forAPI: .loadProducts)
        let access = try await launch(loadsOffers: false)
        let offers = try? await access.store.offers()
        XCTAssertEqual(offers ?? [], [])
        do {
            let outcome = try await access.purchase(.year)
            XCTFail("reported as \(String(describing: outcome))")
        } catch SupportPurchaseError.productUnavailable {}
        let canStart = await access.canStart()
        XCTAssertFalse(canStart)
        XCTAssertEqual(session.allTransactions().count, 0)

        try await session.setSimulatedError(nil, forAPI: .loadProducts)
        let found = try await access.store.offers()
        XCTAssertEqual(Set(found.map(\.tariff)), Set(PracticeTariff.allCases), "try again")
        _ = try await access.purchase(.forever)
        try await session.setSimulatedError(.generic(offline), forAPI: .loadProducts)
        let next = try await launch(loadsOffers: false)
        let nextOffers = try? await next.store.offers()
        XCTAssertEqual(nextOffers ?? [], [], "still no store")
        let isOpen = await next.canStart()
        XCTAssertTrue(isOpen, "paid and opened without internet")
        XCTAssertEqual(next.owned, [.forever])
    }

    func testARenewalKeepsCramOpenAndTheEndClosesIt() async throws {
        let access = try await launch()
        _ = try await access.purchase(.month)
        try await settle()
        clock.advance(by: 61)
        try session.forceRenewalOfSubscription(productIdentifier: month)
        try await wait("the renewal is there") { self.session.allTransactions().count == 2 }
        try await settle()
        let next = try await launch(loadsOffers: false)
        XCTAssertEqual(next.owned, [.month])
        try await assertAStartFinishesEverything()
        var canStart = await access.canStart()
        XCTAssertTrue(canStart)
        try session.expireSubscription(productIdentifier: month)
        try await wait("the end is noticed before the next practice") { await !access.canStart() }
        XCTAssertFalse(access.hasSubscription)
        let outcome = try await access.purchase(.month)
        XCTAssertEqual(outcome, .bought, "it can be bought again")
        canStart = await access.canStart()
        XCTAssertTrue(canStart)
    }

    func testARefundClosesCramWhileTheAppIsOpen() async throws {
        let access = try await launch()
        _ = try await access.purchase(.forever)
        try await assertEverythingIsFinished()
        clock.advance(by: 61)
        let paid = try transaction(of: forever)
        try session.refundTransaction(identifier: paid.identifier)
        try await wait("closed by itself") { !access.isUnlocked }
        let next = try await launch(loadsOffers: false)
        XCTAssertFalse(next.isUnlocked)
        try await assertEverythingIsFinished()
    }

    func testForeverStaysAfterTheSubscriptionBesideItEnds() async throws {
        let access = try await launch()
        _ = try await access.purchase(.month)
        try await settle()
        _ = try await access.purchase(.forever)
        XCTAssertEqual(session.allTransactions().count, 1, "nobody pays twice without knowing it")
        let outcome = try await access.purchase(.forever, besideSubscription: true)
        XCTAssertEqual(outcome, .bought)
        XCTAssertTrue(access.isForever && access.hasSubscription)
        try await settle()
        clock.advance(by: 61)
        try session.expireSubscription(productIdentifier: month)
        try await wait("the subscription is over") { await access.refresh(); return !access.hasSubscription }
        XCTAssertEqual(access.owned, [.forever])
    }

    func testRestoring() async throws {
        // Deaf: only restoring itself can find the purchase.
        let access = try await launchAndWaitForTheReadings(WatchedStore(isDeaf: true))
        var isFound = try await access.restore()
        XCTAssertEqual(isFound, false, "nothing was bought")
        try await session.setSimulatedError(.generic(.userCancelled), forAPI: .appStoreSync)
        isFound = try await access.restore()
        XCTAssertNil(isFound, "the sign-in was closed")
        try await session.setSimulatedError(.generic(offline), forAPI: .appStoreSync)
        do {
            isFound = try await access.restore()
            XCTFail("reported as \(String(describing: isFound))")
        } catch {}
        XCTAssertFalse(access.isPurchasing, "the buttons work again")
        try await session.setSimulatedError(nil, forAPI: .appStoreSync)
        try await session.buyProduct(identifier: forever)
        XCTAssertFalse(access.isUnlocked)
        isFound = try await access.restore()
        XCTAssertEqual(isFound, true)
        XCTAssertEqual(access.owned, [.forever])
    }

    func testAPaidMonthLeavesTheFreeDaysForLater() async throws {
        let access = try await launch(usedDays: ["2026-12-20"])
        XCTAssertEqual(access.freeDays, .ready(left: 2))
        _ = try await access.purchase(.month)
        try await settle()
        access.practiceBegan()
        clock.advance(by: 24 * 3_600)
        access.practiceBegan()
        try session.expireSubscription(productIdentifier: month)
        try await wait("it is over") { await access.refresh(); return !access.isUnlocked }
        XCTAssertEqual(access.freeDays, .ready(left: 2), "paid days are no free days")
        access.practiceBegan()
        XCTAssertEqual(access.freeDays, .today(left: 1))
    }

    // MARK: Tips

    private func openSupport() async throws -> (StoreKitSupportService, SupportViewModel) {
        let service = StoreKitSupportService(), model = SupportViewModel(purchasing: service)
        await model.load()
        try await settle()
        XCTAssertTrue(model.canPurchase)
        return (service, model)
    }

    func testTheSameTipTwiceIsThankedTwiceAndOpensNoCram() async throws {
        let access = try await launch()
        let (service, model) = try await openSupport()
        var hasPaid = await service.hasPaid()
        XCTAssertFalse(hasPaid)
        for count in 1...2 {
            model.select(amount: 3)
            await model.purchase()
            XCTAssertEqual(model.message, .success("Thank you for supporting Flipabulary."))
            XCTAssertEqual(session.allTransactions().map(\.productIdentifier), Array(repeating: coffee, count: count))
            // Before that the store gives the same tip again, see the next test.
            try await assertEverythingIsFinished()
        }
        let canStart = await access.canStart()
        XCTAssertFalse(canStart, "a tip is no purchase of Cram")
        // A new installation knows nothing but what the App Store tells.
        UserDefaults.standard.removeObject(forKey: tipsKey)
        hasPaid = await StoreKitSupportService().hasPaid()
        XCTAssertTrue(hasPaid)
    }

    /// The app was closed, or the finishing got lost, right after the tip was recorded.
    func testATipThatIsNotFinishedIsNotPaidTwice() async throws {
        let (_, model) = try await openSupport()
        let product = try await Product.products(for: [coffee]).first
        guard case .success(let paid) = try await XCTUnwrap(product).purchase() else { return XCTFail("not bought") }
        UserDefaults.standard.set([String(paid.unsafePayloadValue.id)], forKey: tipsKey)
        model.select(amount: 3)
        await model.purchase()
        XCTAssertEqual(session.allTransactions().count, 1, "no second payment")
        XCTAssertEqual(model.message, .info("This purchase was already recorded."))
        try await assertEverythingIsFinished()
        await model.purchase()
        XCTAssertEqual(session.allTransactions().count, 2)
        XCTAssertEqual(model.message, .success("Thank you for supporting Flipabulary."))
    }

    func testATipThatWasNotPaidIsNotThanked() async throws {
        let (service, model) = try await openSupport()
        try await session.setSimulatedError(.generic(.userCancelled), forAPI: .purchase)
        await model.purchase()
        XCTAssertEqual(model.message, .info("Purchase cancelled. Nothing was charged."))
        try await session.setSimulatedError(.generic(offline), forAPI: .purchase)
        await model.purchase()
        guard case .failure(let text) = model.message else { return XCTFail("\(String(describing: model.message))") }
        XCTAssertFalse(text.isEmpty)
        XCTAssertTrue(model.canPurchase, "another try is possible")
        let hasPaid = await service.hasPaid()
        XCTAssertFalse(hasPaid)
    }

    func testATipWithAWrongSignatureIsNotThanked() async throws {
        let (service, model) = try await openSupport()
        try await session.setSimulatedError(.verification(.invalidSignature), forAPI: .verification)
        await model.purchase()
        XCTAssertEqual(model.message, .failure("The purchase could not be verified."))
        let hasPaid = await service.hasPaid()
        XCTAssertFalse(hasPaid)
    }

    func testATipWaitsForAParent() async throws {
        let (service, model) = try await openSupport()
        session.askToBuyEnabled = true
        await model.purchase()
        XCTAssertEqual(model.message, .info("The purchase is pending approval."))
        let hasPaid = await service.hasPaid()
        XCTAssertFalse(hasPaid)
        let waiting = try transaction(of: lunch)
        try session.approveAskToBuyTransaction(identifier: waiting.identifier)
        try await wait("the approval is heard of") { await service.hasPaid() }
        try await assertEverythingIsFinished()
    }

    func testWithoutTheStoreNoTipCanBeGiven() async throws {
        try await session.setSimulatedError(.generic(offline), forAPI: .loadProducts)
        let model = SupportViewModel(purchasing: StoreKitSupportService())
        await model.load()
        guard case .unavailable = model.catalogState else { return XCTFail("\(model.catalogState)") }
        XCTAssertFalse(model.canPurchase)
        await model.purchase()
        XCTAssertNil(model.message)
        try await session.setSimulatedError(nil, forAPI: .loadProducts)
        await model.load()
        XCTAssertTrue(model.canPurchase, "try again")
    }

    func testWhoBoughtCramHasPaid() async throws {
        let access = try await launch()
        _ = try await access.purchase(.month)
        let hasPaid = await StoreKitSupportService().hasPaid()
        XCTAssertTrue(hasPaid, "nobody who paid is asked for a tip")
    }
}

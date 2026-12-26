import XCTest
import StoreKit
import StoreKitTest
@testable import flipabulary

@MainActor
final class StoreKitConfigurationTests: XCTestCase {
    func testLocalStoreKitConfigurationLoadsAllSupportProducts() async throws {
        let session = try SKTestSession(configurationFileNamed: "Flipabulary")
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true

        let service = StoreKitSupportService()
        let products = try await service.loadProducts()
        XCTAssertEqual(products.count, 6)
        let ids = Set(products.map(\.id))
        XCTAssertTrue(ids.contains("com.mrmaier.flipabulary.support.coffee"))
        XCTAssertTrue(ids.contains("com.mrmaier.flipabulary.support.lunch"))
        XCTAssertTrue(ids.contains("com.mrmaier.flipabulary.support.bigfan"))
        XCTAssertTrue(ids.contains("com.mrmaier.flipabulary.support.patron"))
        XCTAssertTrue(ids.contains("com.mrmaier.flipabulary.support.champion"))
        XCTAssertTrue(ids.contains("com.mrmaier.flipabulary.support.legend"))
        XCTAssertEqual(products.map(\.displayPrice), ["$2.99", "$4.99", "$7.99", "$19.99", "$49.99", "$99.99"])
    }

    func testLocalConfigurationCanCreateAndVerifyATransaction() async throws {
        let session = try SKTestSession(configurationFileNamed: "Flipabulary")
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true

        let service = StoreKitSupportService()
        // The service's Transaction.updates listener finishes the purchase. Buying the same consumable again is
        // covered by FlipabularyUITests.testSameDonationCanBeMadeTwiceInARow: from the test process,
        // SKTestSession refuses a second buyProduct once the app has finished the first one.
        let transaction = try await session.buyProduct(identifier: "com.mrmaier.flipabulary.support.coffee")
        XCTAssertEqual(transaction.productID, "com.mrmaier.flipabulary.support.coffee")
        XCTAssertEqual(transaction.productType, .consumable)
        try await waitUntilEverythingIsFinished()
        withExtendedLifetime(service) {}

        var active: Set<String> = []
        for await result in Transaction.currentEntitlements {
            if case .verified(let item) = result {
                active.insert(item.productID)
            }
        }
        XCTAssertFalse(active.contains("com.mrmaier.flipabulary.support.coffee"), "Consumables are not restorable entitlements")
    }

    /// Ask to Buy approvals, interrupted purchases and purchases finished outside the app arrive later
    /// through `Transaction.updates`. They must be finished, or StoreKit redelivers them on every launch.
    func testTransactionsArrivingOutsideThePurchaseCallAreFinished() async throws {
        let session = try SKTestSession(configurationFileNamed: "Flipabulary")
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true

        let service = StoreKitSupportService()
        _ = try await session.buyProduct(identifier: "com.mrmaier.flipabulary.support.coffee")

        try await waitUntilEverythingIsFinished()
        withExtendedLifetime(service) {}
    }

    private func waitUntilEverythingIsFinished(file: StaticString = #filePath, line: UInt = #line) async throws {
        var unfinished = -1
        for attempt in 1...50 {
            unfinished = await unfinishedCount()
            if unfinished == 0 { return }
            // The list on the device can stay behind a finished purchase; asking the store brings it up to date.
            if attempt.isMultiple(of: 20) { try await AppStore.sync() }
            try await Task.sleep(for: .milliseconds(100))
        }
        var states: [String] = []
        for await result in Transaction.unfinished {
            switch result {
            case .verified(let transaction): states.append("verified \(transaction.productID)")
            case .unverified(let transaction, let error): states.append("unverified \(transaction.productID): \(error)")
            }
        }
        XCTFail("\(unfinished) transaction(s) were never finished: \(states)", file: file, line: line)
    }

    private func unfinishedCount() async -> Int {
        var count = 0
        for await _ in Transaction.unfinished { count += 1 }
        return count
    }
}

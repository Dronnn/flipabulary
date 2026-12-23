import Foundation
import Observation
import StoreKit

struct SupportSlot: Identifiable, Hashable, Sendable {
    let amount: Int
    let title: String
    let productID: String

    var id: Int { amount }

    private init(_ amount: Int, _ title: String, _ product: String) {
        self.amount = amount
        self.title = title
        productID = "com.mrmaier.flipabulary.support." + product
    }

    static let all = [
        SupportSlot(3, "Coffee", "coffee"),
        SupportSlot(5, "Lunch", "lunch"),
        SupportSlot(8, "Big fan", "bigfan"),
        SupportSlot(20, "Patron", "patron"),
        SupportSlot(50, "Champion", "champion"),
        SupportSlot(100, "Legend", "legend")
    ]
}

struct SupportProduct: Identifiable, Hashable, Sendable {
    var id: String
    var displayName: String
    var displayPrice: String
    var amount: Int
}

enum SupportPurchaseOutcome: Sendable {
    case verified
    case unverified
    case duplicate
    case pending
    case cancelled
}

enum SupportPurchaseError: Error, LocalizedError {
    case productUnavailable
    case failed(String)
    case unverified

    var errorDescription: String? {
        switch self {
        case .productUnavailable:
            return "This support option isn't available right now."
        case .failed(let message):
            return message
        case .unverified:
            return "The purchase could not be verified."
        }
    }
}

@MainActor
protocol SupportPurchasing: AnyObject {
    func loadProducts() async throws -> [SupportProduct]
    func purchase(productID: String) async throws -> SupportPurchaseOutcome
    /// Anything ever bought in the app: a tip or Practice.
    func hasPaid() async -> Bool
}

@MainActor
final class StoreKitSupportService: SupportPurchasing {
    private var loadedProducts: [String: Product] = [:]
    private let processedKey = "flipabulary.support.processedTransactions.v1"

    private var processedTransactionIDs: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: processedKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: processedKey) }
    }
    nonisolated(unsafe) private var listeners: [Task<Void, Never>] = []

    /// Starts listening right away: Ask to Buy approvals, interrupted purchases and purchases made
    /// outside the app arrive only through `Transaction.updates` and must be finished there. Anything that
    /// arrived before the listener was running (an earlier launch, or the moment of startup) is picked up
    /// from `Transaction.unfinished`.
    init() {
        // StoreKit test sessions number transactions from 0 again after clearTransactions().
        if DebugLaunch.has("-UITestResetPreferences") {
            UserDefaults.standard.removeObject(forKey: processedKey)
        }
        listeners = [
            Task { [weak self] in
                for await update in Transaction.updates {
                    await self?.record(update)
                }
            },
            Task { [weak self] in
                for await unfinished in Transaction.unfinished {
                    await self?.record(unfinished)
                }
            }
        ]
    }

    deinit {
        listeners.forEach { $0.cancel() }
    }

    func loadProducts() async throws -> [SupportProduct] {
        let ids = SupportSlot.all.map(\.productID)
        let products = try await Product.products(for: ids)
        loadedProducts = Dictionary(uniqueKeysWithValues: products.map { ($0.id, $0) })

        return SupportSlot.all.compactMap { slot in
            guard let product = loadedProducts[slot.productID] else { return nil }
            return SupportProduct(
                id: slot.productID,
                displayName: slot.title,
                displayPrice: product.displayPrice,
                amount: slot.amount
            )
        }
    }

    func purchase(productID: String) async throws -> SupportPurchaseOutcome {
        guard let product = loadedProducts[productID] else {
            throw SupportPurchaseError.productUnavailable
        }
        let result: Product.PurchaseResult
        do {
            result = try await product.purchase()
        } catch {
            throw SupportPurchaseError.failed(error.localizedDescription)
        }

        switch result {
        case .success(let verification):
            let outcome = await record(verification)
            if outcome == .unverified { throw SupportPurchaseError.unverified }
            return outcome
        case .pending:
            return .pending
        case .userCancelled:
            return .cancelled
        @unknown default:
            throw SupportPurchaseError.failed("The App Store returned an unknown result.")
        }
    }

    func hasPaid() async -> Bool {
        guard processedTransactionIDs.isEmpty else { return true }
        // Holds finished tips too, also from an earlier installation: SKIncludeConsumableInAppPurchaseHistory.
        for await case .verified(let transaction) in Transaction.all where transaction.revocationDate == nil { return true }
        return false
    }

    /// Finishes a verified transaction once and remembers it, so a redelivery is reported as a duplicate.
    @discardableResult
    private func record(_ verification: VerificationResult<Transaction>) async -> SupportPurchaseOutcome {
        guard case .verified(let transaction) = verification else { return .unverified }
        // Purchases of Practice have their own handling.
        guard SupportSlot.all.contains(where: { $0.productID == transaction.productID }) else { return .duplicate }
        var processed = processedTransactionIDs
        let isNew = processed.insert(String(transaction.id)).inserted
        processedTransactionIDs = processed
        await transaction.finish()
        return isNew ? .verified : .duplicate
    }
}

@MainActor
@Observable
final class SupportViewModel {
    enum CatalogState: Equatable {
        case loading
        case available
        case unavailable(String)
    }

    enum Message: Equatable {
        case success(String)
        case info(String)
        case failure(String)
    }

    private let purchasing: SupportPurchasing

    var catalogState: CatalogState = .loading
    var products: [SupportProduct] = []
    var selectedAmount = 5
    var isPurchasing = false
    var message: Message?

    init(purchasing: SupportPurchasing) {
        self.purchasing = purchasing
    }

    let slots = SupportSlot.all

    func product(for slot: SupportSlot) -> SupportProduct? {
        products.first(where: { $0.id == slot.productID })
    }

    var selectedProduct: SupportProduct? {
        slots.first { $0.amount == selectedAmount }.flatMap(product)
    }

    var canPurchase: Bool {
        catalogState == .available && selectedProduct != nil && !isPurchasing
    }

    func load() async {
        catalogState = .loading
        do {
            products = try await purchasing.loadProducts()
            catalogState = products.isEmpty
                ? .unavailable("Support options aren't available right now.")
                : .available
            if let amount = DebugLaunch.value(of: "-DebugSupportAmount").flatMap(Int.init), slots.contains(where: { $0.amount == amount }) {
                selectedAmount = amount
            }
        } catch {
            products = []
            catalogState = .unavailable(L10n.format("The App Store catalog couldn't be loaded. %@", error.localizedDescription))
        }
    }

    func select(amount: Int) {
        guard slots.contains(where: { $0.amount == amount }) else { return }
        selectedAmount = amount
        message = nil
    }

    func purchase() async {
        guard let product = selectedProduct, !isPurchasing else { return }
        isPurchasing = true
        message = nil
        defer { isPurchasing = false }
        do {
            switch try await purchasing.purchase(productID: product.id) {
            case .verified:
                message = .success("Thank you for supporting Flipabulary.")
            case .unverified:
                message = .failure("The purchase couldn't be verified.")
            case .duplicate:
                message = .info("This purchase was already recorded.")
            case .pending:
                message = .info("The purchase is pending approval.")
            case .cancelled:
                message = .info("Purchase cancelled. Nothing was charged.")
            }
        } catch {
            message = .failure(error.localizedDescription)
        }
    }
}

#if DEBUG
/// For previews, screenshots and tests of the window: no App Store.
@MainActor
final class PreviewSupportService: SupportPurchasing {
    var outcome: SupportPurchaseOutcome = .verified

    func loadProducts() async throws -> [SupportProduct] {
        SupportSlot.all.map { slot in
            SupportProduct(
                id: slot.productID,
                displayName: slot.title,
                displayPrice: String(format: "$%.2f", Double(slot.amount) - 0.01),
                amount: slot.amount
            )
        }
    }

    func purchase(productID: String) async throws -> SupportPurchaseOutcome { outcome }
    func hasPaid() async -> Bool { false }
}
#endif

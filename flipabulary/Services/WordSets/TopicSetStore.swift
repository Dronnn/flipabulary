import Foundation
import StoreKit

/// The subscription for the sets. Its own group, so that it runs beside the one of Cram.
@MainActor
protocol TopicSubscribing: AnyObject {
    /// The price of a month in this store. Nil when the App Store cannot be reached.
    func price() async -> String?
    func purchase() async throws -> PracticePurchaseOutcome
    func restore() async throws -> Bool
    /// The purchase signed by Apple, while it is paid for.
    func proof() async -> String?
    func observe(_ onChange: @escaping @MainActor () async -> Void)
    /// Three letters, as "USA".
    func storefront() async -> String?
}

@MainActor
final class StoreKitTopicStore: TopicSubscribing {
    static let productID = "com.mrmaier.flipabulary.sets.month"

    private var product: Product?
    nonisolated(unsafe) private var listeners: [Task<Void, Never>] = []

    deinit { listeners.forEach { $0.cancel() } }

    func price() async -> String? {
        if product == nil { product = try? await Product.products(for: [Self.productID]).first }
        return product?.displayPrice
    }

    func purchase() async throws -> PracticePurchaseOutcome {
        guard await price() != nil, let product else { throw SupportPurchaseError.productUnavailable }
        switch try await product.purchase() {
        case .success(let verification):
            guard case .verified(let transaction) = verification else { throw SupportPurchaseError.unverified }
            await transaction.finish()
            return .bought
        case .pending: return .pending
        case .userCancelled: return .cancelled
        @unknown default: return .cancelled
        }
    }

    func restore() async throws -> Bool {
        do {
            try await AppStore.sync()
            return true
        } catch StoreKitError.userCancelled {
            return false
        }
    }

    func proof() async -> String? {
        for await entitlement in Transaction.currentEntitlements {
            guard case .verified(let transaction) = entitlement, transaction.productID == Self.productID,
                  transaction.revocationDate == nil else { continue }
            return entitlement.jwsRepresentation
        }
        return nil
    }

    func observe(_ onChange: @escaping @MainActor () async -> Void) {
        let handle: @MainActor (VerificationResult<Transaction>) async -> Void = { update in
            guard case .verified(let transaction) = update, transaction.productID == Self.productID else { return }
            await transaction.finish()
            await onChange()
        }
        listeners = [
            Task { for await update in Transaction.updates { await handle(update) } },
            Task { for await unfinished in Transaction.unfinished { await handle(unfinished) } }
        ]
    }

    func storefront() async -> String? { await Storefront.current?.countryCode }
}

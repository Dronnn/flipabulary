import Foundation
import StoreKit

/// The ways to buy Practice. All of them open the same.
enum PracticeTariff: String, CaseIterable, Identifiable, Sendable {
    case year, month, forever, quarter, halfYear

    var id: String { productID }

    var productID: String {
        "com.mrmaier.flipabulary.practice." + rawValue.lowercased()
    }

    init?(productID: String) {
        guard let tariff = Self.allCases.first(where: { $0.productID == productID }) else { return nil }
        self = tariff
    }

    /// Nil for a purchase that never ends.
    var months: Int? {
        switch self {
        case .month: 1
        case .quarter: 3
        case .halfYear: 6
        case .year: 12
        case .forever: nil
        }
    }
}

struct PracticeOffer: Identifiable, Equatable, Sendable {
    let tariff: PracticeTariff
    let price: String
    /// For periods longer than a month.
    var pricePerMonth: String?
    /// Compared with paying every month, from the prices of this store.
    var saving: Double?

    var id: PracticeTariff { tariff }

    static func saving(price: Decimal, months: Int, monthPrice: Decimal) -> Double? {
        guard months > 1, monthPrice > 0 else { return nil }
        let share = 1 - NSDecimalNumber(decimal: price / (monthPrice * Decimal(months))).doubleValue
        // Rounded down: never more than it is.
        let percent = (share * 100 + 0.000_001).rounded(.down)
        return percent >= 1 ? percent / 100 : nil
    }
}

enum PracticePurchaseOutcome: Equatable, Sendable {
    case bought, pending, cancelled
}

@MainActor
protocol PracticePurchasing: AnyObject {
    func offers() async throws -> [PracticeOffer]
    func purchase(_ tariff: PracticeTariff) async throws -> PracticePurchaseOutcome
    /// Asks the App Store again. False when the learner closed the sign-in.
    func restore() async throws -> Bool
    /// What is paid for now. Works without internet.
    func owned() async -> Set<PracticeTariff>
    /// Called after purchases from elsewhere: another device, a parent's approval, a renewal, a refund.
    func observe(_ onChange: @escaping @MainActor () async -> Void)
}

@MainActor
final class StoreKitPracticeStore: PracticePurchasing {
    private var products: [PracticeTariff: Product] = [:]
    nonisolated(unsafe) private var listeners: [Task<Void, Never>] = []

    deinit { listeners.forEach { $0.cancel() } }

    func offers() async throws -> [PracticeOffer] {
        let loaded = try await Product.products(for: PracticeTariff.allCases.map(\.productID))
        products = Dictionary(
            loaded.compactMap { product in PracticeTariff(productID: product.id).map { ($0, product) } },
            uniquingKeysWith: { first, _ in first }
        )
        let monthPrice = products[.month]?.price
        return PracticeTariff.allCases.compactMap { tariff in
            guard let product = products[tariff] else { return nil }
            var offer = PracticeOffer(tariff: tariff, price: product.displayPrice)
            if let months = tariff.months, months > 1 {
                offer.pricePerMonth = (product.price / Decimal(months)).formatted(product.priceFormatStyle)
                offer.saving = monthPrice.flatMap { PracticeOffer.saving(price: product.price, months: months, monthPrice: $0) }
            }
            return offer
        }
    }

    func purchase(_ tariff: PracticeTariff) async throws -> PracticePurchaseOutcome {
        guard let product = products[tariff] else { throw SupportPurchaseError.productUnavailable }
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

    func owned() async -> Set<PracticeTariff> {
        var result: Set<PracticeTariff> = []
        for await entitlement in Transaction.currentEntitlements {
            guard case .verified(let transaction) = entitlement, transaction.revocationDate == nil,
                  let tariff = PracticeTariff(productID: transaction.productID) else { continue }
            result.insert(tariff)
        }
        return result
    }

    func observe(_ onChange: @escaping @MainActor () async -> Void) {
        func handle(_ result: VerificationResult<Transaction>) async {
            guard case .verified(let transaction) = result, PracticeTariff(productID: transaction.productID) != nil else { return }
            await transaction.finish()
            await onChange()
        }
        listeners = [
            Task { for await update in Transaction.updates { await handle(update) } },
            Task { for await unfinished in Transaction.unfinished { await handle(unfinished) } }
        ]
    }
}

#if DEBUG
/// For previews, screenshots and tests of the window: no App Store.
@MainActor
final class PreviewPracticeStore: PracticePurchasing {
    var tariffs: Set<PracticeTariff> = []
    var outcome: PracticePurchaseOutcome = .bought
    var isReachable = true
    var restorable: Set<PracticeTariff> = []

    func offers() async throws -> [PracticeOffer] {
        guard isReachable else { throw SupportPurchaseError.productUnavailable }
        return [
            PracticeOffer(tariff: .year, price: "$13.99", pricePerMonth: "$1.17", saving: 0.41),
            PracticeOffer(tariff: .month, price: "$1.99"),
            PracticeOffer(tariff: .forever, price: "$29.99"),
            PracticeOffer(tariff: .quarter, price: "$4.99", pricePerMonth: "$1.66", saving: 0.16),
            PracticeOffer(tariff: .halfYear, price: "$7.99", pricePerMonth: "$1.33", saving: 0.33)
        ]
    }

    func purchase(_ tariff: PracticeTariff) async throws -> PracticePurchaseOutcome {
        if outcome == .bought { tariffs.insert(tariff) }
        return outcome
    }

    func restore() async throws -> Bool {
        tariffs.formUnion(restorable)
        return true
    }

    func owned() async -> Set<PracticeTariff> { tariffs }
    func observe(_ onChange: @escaping @MainActor () async -> Void) {}
}
#endif

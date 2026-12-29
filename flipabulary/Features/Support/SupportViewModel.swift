import Foundation
import Observation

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

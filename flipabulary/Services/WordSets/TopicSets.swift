import Foundation
import Observation

/// Who may ask for sets, how many are left, and the set that waits to be saved. One for all windows.
@MainActor
@Observable
final class TopicSets {
    enum Age: String, Sendable { case child, teen, adult }

    /// What stands between the learner and the first request.
    enum Gate: Equatable { case age, tooYoung, parent, consent, open }

    static let freeSets = 3
    static let setsAMonth = 100
    /// The model is not offered there, or its use needs a permission of the state.
    static let closedStorefronts: Set<String> = ["RUS", "BLR", "CHN"]
    /// Asked again when the texts go to somebody else.
    static let receiver = "openai"

    let store: TopicSubscribing
    @ObservationIgnored private let service: TopicSetMaking
    @ObservationIgnored private let defaults: UserDefaults

    /// False until the App Store has told the country.
    private(set) var isOffered: Bool
    private(set) var isSubscribed = false
    /// Nil until the service has told it.
    private(set) var left: Int?
    private(set) var isPurchasing = false
    private(set) var isPending = false
    private(set) var age: Age? { didSet { defaults.set(age?.rawValue, forKey: Key.age) } }
    private(set) var consent: String? { didSet { defaults.set(consent, forKey: Key.consent) } }
    private(set) var asksParent: Bool { didSet { defaults.set(asksParent, forKey: Key.asksParent) } }

    /// Made and not saved yet.
    var unsaved: TopicSet? { didSet { write(unsaved, Key.unsaved) } }
    /// What was typed last: it stays when the internet fails or a parent has to be asked.
    var request: TopicSetRequest {
        didSet {
            var before = oldValue
            before.id = request.id
            // Another question under the old number would bring the old set.
            if before != request, oldValue.id == request.id { request.id = UUID() }
            write(request, Key.request)
        }
    }

    private enum Key {
        static let offered = "flipabulary.sets.offered.v1"
        static let left = "flipabulary.sets.left.v1"
        static let age = "flipabulary.sets.age.v1"
        static let consent = "flipabulary.sets.consent.v1"
        static let asksParent = "flipabulary.sets.asksParent.v1"
        static let unsaved = "flipabulary.sets.unsaved.v1"
        static let request = "flipabulary.sets.request.v1"
        static let all = [offered, left, age, consent, asksParent, unsaved, request]
    }

    init(store: TopicSubscribing, service: TopicSetMaking, defaults: UserDefaults = .standard, reset: Bool = false) {
        self.store = store
        self.service = service
        self.defaults = defaults
        if reset { Key.all.forEach(defaults.removeObject) }
        isOffered = defaults.bool(forKey: Key.offered)
        left = defaults.object(forKey: Key.left) as? Int
        age = defaults.string(forKey: Key.age).flatMap(Age.init)
        consent = defaults.string(forKey: Key.consent)
        asksParent = defaults.bool(forKey: Key.asksParent)
        unsaved = Self.read(Key.unsaved, defaults)
        request = Self.read(Key.request, defaults) ?? TopicSetRequest()
        store.observe { [weak self] in await self?.refresh() }
        Task { await refresh() }
    }

    private static func read<Value: Decodable>(_ key: String, _ defaults: UserDefaults) -> Value? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
    }

    private func write(_ value: (some Encodable)?, _ key: String) {
        defaults.set(value.flatMap { try? JSONEncoder().encode($0) }, forKey: key)
    }

    // MARK: Country and purchase

    func refresh() async {
        if let country = await store.storefront() {
            isOffered = !Self.closedStorefronts.contains(country)
            defaults.set(isOffered, forKey: Key.offered)
        }
        let wasSubscribed = isSubscribed
        isSubscribed = await store.proof() != nil
        if isSubscribed { isPending = false }
        // The number belongs to the other way of paying.
        if wasSubscribed != isSubscribed { setLeft(nil) }
    }

    /// Nil while another window is buying.
    func purchase() async throws -> PracticePurchaseOutcome? {
        guard !isPurchasing else { return nil }
        isPurchasing = true
        defer { isPurchasing = false }
        await refresh()
        guard !isSubscribed else { return .bought }
        let outcome = try await store.purchase()
        isPending = outcome == .pending
        if outcome == .bought {
            await refresh()
            isSubscribed = true
        }
        return outcome
    }

    /// False when nothing was found, nil when the learner closed the sign-in.
    func restore() async throws -> Bool? {
        guard !isPurchasing else { return nil }
        isPurchasing = true
        defer { isPurchasing = false }
        guard try await store.restore() else { return nil }
        await refresh()
        return isSubscribed
    }

    // MARK: Age and consent

    var gate: Gate {
        switch age {
        case nil: .age
        case .child: .tooYoung
        case .teen: consent == Self.receiver ? .open : .parent
        case .adult: consent == Self.receiver ? .open : .consent
        }
    }

    func answer(_ age: Age) { self.age = age }

    /// By the learner, or for a teen by the parent.
    func agree() {
        consent = Self.receiver
        asksParent = false
    }

    /// The question is on its way to the parent.
    func parentWasAsked() { asksParent = true }

    func parentDeclined() {
        consent = nil
        asksParent = false
    }

    /// Taken back in the settings. A wrong age can be corrected this way too.
    func withdrawConsent() {
        consent = nil
        asksParent = false
        age = nil
    }

    // MARK: Sets

    /// No set can come any more without paying or waiting.
    var isUsedUp: Bool { left == 0 }

    func readLeft() async {
        guard gate == .open, let left = try? await service.left(subscription: await store.proof()) else { return }
        setLeft(left)
    }

    /// The request keeps its number until its set has arrived, so a repeat after a lost connection costs nothing.
    func make(library: () -> [CardDraft.Pair]) async throws {
        guard gate == .open, request.problem == nil else { throw TopicSetError.unavailable }
        let asked = request
        do {
            let answer = try await service.make(asked, subscription: await store.proof())
            try Task.checkCancellation()
            var set = TopicSet(request: asked, title: answer.title, lines: answer.words)
            guard !set.items.isEmpty else { throw TopicSetError.notUnderstood }
            set.compare(with: library())
            setLeft(answer.left)
            unsaved = set
            renewRequest()
        } catch let error as TopicSetError {
            if error == .freeSetsOver || error == .monthOver { setLeft(0) }
            if error == .notUnderstood { renewRequest() }
            if error == .notOffered { isOffered = false }
            throw error
        }
    }

    /// Languages and level stay for the next set.
    private func renewRequest() { request.id = UUID() }

    private func setLeft(_ value: Int?) {
        left = value
        defaults.set(value, forKey: Key.left)
    }
}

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
    static let freeCards = 20
    static let cardsAMonth = 500
    /// Countries of the App Store where OpenAI offers no service.
    static let closedStorefronts: Set<String> = [
        "RUS", "BLR", "CHN", "HKG", "MAC", "VEN", "XKS", "AIA", "MSR", "TCA", "VGB"
    ]
    /// Asked again when the texts go to somebody else.
    static let receiver = "openai"

    let store: TopicSubscribing
    let parent: ParentAsking
    @ObservationIgnored private let service: TopicSetMaking
    @ObservationIgnored private let defaults: UserDefaults

    /// False until the App Store has told the country.
    private(set) var isOffered: Bool
    private(set) var isSubscribed = false
    /// Nil until the service has told it.
    private(set) var left: Int?
    private(set) var cardsLeft: Int? { didSet { defaults.set(cardsLeft, forKey: Key.cardsLeft) } }
    /// One at a time, also with two windows.
    private(set) var isMaking = false
    private(set) var isPurchasing = false
    private(set) var isPending = false
    private(set) var age: Age? { didSet { defaults.set(age?.rawValue, forKey: Key.age) } }
    /// Told by the system in regions where an app must ask for it. It counts more than the answer on our screen.
    private(set) var systemAge: Age? { didSet { defaults.set(systemAge?.rawValue, forKey: Key.systemAge) } }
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

    /// The request for an AI of the learner's own.
    var ownAI: OwnAIRequest { didSet { write(ownAI, Key.ownAI) } }
    /// Mainland China allows no talk about AI services that are not registered there.
    private(set) var showsOwnAI: Bool

    /// The stack the question was asked from.
    private(set) var place = TopicSetPlace.open(nil) { didSet { write(place, Key.place) } }
    /// Stacks made by topic.
    private var topics: [UUID: StackTopic] { didSet { write(topics, Key.topics) } }
    /// Sent, and the answer never came: the service may have the set ready.
    private var sent: UUID? { didSet { defaults.set(sent?.uuidString, forKey: Key.sent) } }

    /// The last ones on top of the list of languages.
    private(set) var recentLanguages: [TopicLanguage] { didSet { write(recentLanguages, Key.recent) } }

    private enum Key {
        static let sent = "flipabulary.sets.sent.v1"
        static let place = "flipabulary.sets.place.v1"
        static let topics = "flipabulary.sets.topics.v1"
        static let ownAI = "flipabulary.sets.ownAI.v1"
        static let country = "flipabulary.sets.country.v1"
        static let recent = "flipabulary.sets.languages.v1"
        static let offered = "flipabulary.sets.offered.v1"
        static let left = "flipabulary.sets.left.v1"
        static let cardsLeft = "flipabulary.sets.cardsLeft.v1"
        static let age = "flipabulary.sets.age.v1"
        static let systemAge = "flipabulary.sets.systemAge.v1"
        static let consent = "flipabulary.sets.consent.v1"
        static let asksParent = "flipabulary.sets.asksParent.v1"
        static let unsaved = "flipabulary.sets.unsaved.v1"
        static let request = "flipabulary.sets.request.v1"
        static let all = [offered, left, cardsLeft, age, systemAge, consent, asksParent, unsaved, request, recent, sent, place, topics, ownAI, country]
    }

    init(store: TopicSubscribing, service: TopicSetMaking, parent: ParentAsking, defaults: UserDefaults = .standard, reset: Bool = false) {
        self.store = store
        self.service = service
        self.parent = parent
        self.defaults = defaults
        if reset { Key.all.forEach(defaults.removeObject) }
        isOffered = defaults.bool(forKey: Key.offered)
        left = defaults.object(forKey: Key.left) as? Int
        cardsLeft = defaults.object(forKey: Key.cardsLeft) as? Int
        age = defaults.string(forKey: Key.age).flatMap(Age.init)
        systemAge = defaults.string(forKey: Key.systemAge).flatMap(Age.init)
        consent = defaults.string(forKey: Key.consent)
        asksParent = defaults.bool(forKey: Key.asksParent)
        unsaved = Self.read(Key.unsaved, defaults)
        request = Self.read(Key.request, defaults) ?? TopicSetRequest()
        recentLanguages = Self.read(Key.recent, defaults) ?? []
        sent = defaults.string(forKey: Key.sent).flatMap(UUID.init)
        topics = Self.read(Key.topics, defaults) ?? [:]
        ownAI = Self.read(Key.ownAI, defaults) ?? OwnAIRequest()
        showsOwnAI = defaults.string(forKey: Key.country).map { $0 != "CHN" } ?? (Locale.current.region != .chinaMainland)
        place = Self.read(Key.place, defaults) ?? .open(nil)
        service.maySend = { [weak self] in self?.gate == .open }
        parent.observe { [weak self] allowed in
            // A "yes" to a question taken back meanwhile opens nothing. A "no" always counts.
            guard let self, self.asksParent || !allowed else { return }
            self.parentAnswered(allowed)
        }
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
            showsOwnAI = country != "CHN"
            defaults.set(country, forKey: Key.country)
        }
        let wasSubscribed = isSubscribed
        isSubscribed = await store.proof() != nil
        if isSubscribed { isPending = false }
        // The numbers belong to the other way of paying.
        if wasSubscribed != isSubscribed {
            setLeft(nil)
            cardsLeft = nil
        }
    }

    /// Nil while another window is buying.
    func purchase() async throws -> PracticePurchaseOutcome? {
        guard !isPurchasing else { return nil }
        isPurchasing = true
        defer { isPurchasing = false }
        await refresh()
        guard !isSubscribed else { return .bought }
        // Nobody pays for what cannot be used: without consent, where the service refuses, or while it does not answer.
        guard isOffered else { throw TopicSetError.notOffered }
        guard gate == .open else { throw TopicSetError.unavailable }
        guard try await askLeft().isBusy != true else { throw TopicSetError.unavailable }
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
        switch systemAge ?? age {
        case nil: .age
        case .child: .tooYoung
        case .teen: consent == Self.parentConsent ? .open : .parent
        case .adult: consent == Self.receiver ? .open : .consent
        }
    }

    /// The learner's own consent does not count for a teen.
    private static let parentConsent = receiver + ".parent"

    func answer(_ age: Age) { self.age = age }

    /// Bounds as the system tells them; nil when it does not know them.
    func systemTold(from lower: Int?, to upper: Int?) {
        if let upper, upper < 13 {
            systemAge = .child
        } else if let upper, upper < 18 {
            systemAge = .teen
        } else if let lower, lower >= 18 {
            systemAge = .adult
        }
    }

    func agree() { consent = Self.receiver }

    func askParent(inPerson: Bool) async -> ParentAnswer {
        let answer = await parent.ask(
            L10n.text("Word sets by AI: your child writes a topic or a card. This text, the languages, the level and the words of the open stack go to OpenAI in the USA, and words, translations and examples come back. Name and voice recordings are not sent."),
            inPerson: inPerson
        )
        switch answer {
        case .approved: parentAnswered(true)
        case .declined: parentAnswered(false)
        case .sent: asksParent = true
        case .cancelled, .impossible: break
        }
        return answer
    }

    /// The answer may come days later, also a "no" after a "yes".
    private func parentAnswered(_ allowed: Bool) {
        consent = allowed ? Self.parentConsent : nil
        asksParent = false
    }

    /// Taken back in the settings. A wrong age can be corrected this way too.
    func withdrawConsent() {
        consent = nil
        asksParent = false
        age = nil
    }

    // MARK: Request

    /// Languages of the stack, if it has them. The app never guesses what somebody learns.
    /// A stack of its own becomes the place for the words; from the first stack a new one is made.
    func prepareRequest(wordLanguage: String?, translationLanguage: String?, interface: String, place: TopicSetPlace = .open(nil)) {
        // The set of the last question may be ready and waiting: it comes only for the same question.
        guard sent != request.id else {
            if place.isFixed { self.place = place }
            return
        }
        self.place = place
        var request = self.request
        if let wordLanguage { request.learned = TopicLanguage(code: wordLanguage) }
        if let translationLanguage { request.translation = TopicLanguage(code: translationLanguage) }
        let native = TopicLanguage(code: interface)
        if request.translation == nil, request.learned != native { request.translation = native }
        if request != self.request { self.request = request }
    }

    func topic(of stackID: UUID) -> StackTopic? { topics[stackID] }

    func remember(_ request: TopicSetRequest, for stackID: UUID) { topics[stackID] = StackTopic(request) }

    /// The same question once more, for words the stack does not have yet.
    func prepareMore(for stackID: UUID) {
        // As above: a set that is ready and waiting is fetched first.
        guard let topic = topics[stackID], sent != request.id else { return }
        var request = self.request
        request.kind = topic.kind
        request.topic = topic.topic
        request.level = topic.level
        request.learned = topic.learned
        request.translation = topic.translation
        if request != self.request { self.request = request }
        place = .sameStack(stackID)
    }

    func chose(_ language: TopicLanguage) {
        recentLanguages = Array(([language] + recentLanguages.filter { $0 != language }).prefix(4))
    }

    // MARK: Sets

    /// The free ones are over. One that got lost on the way can still come.
    /// A subscriber is never stopped here: the month may have changed, only the service knows.
    var isUsedUp: Bool { left == 0 && !isSubscribed && sent != request.id }

    func readLeft() async {
        guard gate == .open else { return }
        _ = try? await askLeft()
    }

    private func askLeft() async throws -> TopicBalance {
        do {
            let balance = try await service.left(subscription: await store.proof())
            setLeft(balance.left)
            cardsLeft = balance.cardsLeft
            return balance
        } catch TopicSetError.notOffered {
            isOffered = false
            throw TopicSetError.notOffered
        }
    }

    /// The request keeps its number until its set has arrived, so a repeat after a lost connection costs nothing.
    /// `known`: words that must not come again.
    func make(known: [String] = [], library: () -> [CardDraft.Pair]) async throws {
        guard isOffered else { throw TopicSetError.notOffered }
        guard gate == .open, request.problem == nil, !isMaking else { throw TopicSetError.unavailable }
        isMaking = true
        defer { isMaking = false }
        try await ask(known: known, library: library)
    }

    private func ask(known: [String], library: () -> [CardDraft.Pair]) async throws {
        // Another window may change them while the set is on its way.
        let asked = request, goal = place
        let proof = await store.proof()
        // The consent may have been taken back meanwhile.
        guard gate == .open else { throw TopicSetError.unavailable }
        sent = asked.id
        do {
            let answer = try await service.make(asked, known: known, subscription: proof)
            try Task.checkCancellation()
            var set = TopicSet(request: asked, title: answer.title, lines: answer.words)
            guard !set.items.isEmpty else { throw TopicSetError.notUnderstood }
            set.stackID = goal.stackID
            set.isPlaceFixed = goal.isFixed
            set.compare(with: library())
            setLeft(answer.left)
            unsaved = set
            renewRequest()
        } catch let error as TopicSetError {
            // It was counted, and another one counts again: the learner decides.
            if error == .gone { renewRequest() }
            if error == .freeSetsOver || error == .monthOver {
                sent = nil
                setLeft(0)
            }
            if error == .notUnderstood { renewRequest() }
            if error == .notOffered { isOffered = false }
            throw error
        } catch {
            if Task.isCancelled { Task { await service.drop(asked.id, subscription: proof) } }
            throw error
        }
    }

    // MARK: Cards

    var areCardsUsedUp: Bool { cardsLeft == 0 && !isSubscribed }

    /// Fills in what is empty. The texts come back and are written by the one who asked.
    func fill(_ request: CardFillRequest) async throws -> [FilledCard] {
        guard isOffered else { throw TopicSetError.notOffered }
        guard gate == .open else { throw TopicSetError.unavailable }
        let proof = await store.proof()
        guard gate == .open else { throw TopicSetError.unavailable }
        do {
            let answer = try await service.fill(request, subscription: proof)
            // It is counted, also when nobody waits for it any longer.
            cardsLeft = answer.cardsLeft
            try Task.checkCancellation()
            return answer.cards
        } catch let error as TopicSetError {
            if error == .freeSetsOver || error == .monthOver { cardsLeft = 0 }
            if error == .notOffered { isOffered = false }
            throw error
        } catch {
            if Task.isCancelled { Task { await service.drop(request.id, subscription: proof) } }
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

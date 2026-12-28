#if DEBUG
import Foundation

@MainActor
final class PreviewTopicStore: TopicSubscribing {
    var isOwned = false
    var outcome = PracticePurchaseOutcome.bought
    var country: String? = "USA"
    var monthPrice: String? = "$0.99"
    var isRestorable = false

    func price() async -> String? { monthPrice }

    func purchase() async throws -> PracticePurchaseOutcome {
        guard monthPrice != nil else { throw SupportPurchaseError.productUnavailable }
        if outcome == .bought { isOwned = true }
        return outcome
    }

    func restore() async throws -> Bool {
        if isRestorable { isOwned = true }
        return true
    }

    func proof() async -> String? { isOwned ? "subscription" : nil }
    func observe(_ onChange: @escaping @MainActor () async -> Void) {}
    func storefront() async -> String? { country }
}

@MainActor
final class PreviewParent: ParentAsking {
    var canAskInPerson = true
    var result = ParentAnswer.sent
    private var onAnswer: (@MainActor (Bool) -> Void)?

    func ask(_ description: String, inPerson: Bool) async -> ParentAnswer { result }
    func observe(_ onAnswer: @escaping @MainActor (Bool) -> Void) { self.onAnswer = onAnswer }
    func answer(_ allowed: Bool) { onAnswer?(allowed) }
}

@MainActor
final class PreviewTopicSetService: TopicSetMaking {
    var error: TopicSetError?
    /// Free sets and those of the month are counted apart.
    var used = 0
    var paid = 0
    /// Every number is counted once, as by the real service.
    private(set) var answered: [UUID: TopicSetAnswer] = [:]
    private(set) var asked: [TopicSetRequest] = []
    /// Numbers whose words are not kept any longer.
    var forgotten: Set<UUID> = []
    private(set) var leftCalls = 0
    private(set) var dropped: [UUID] = []
    /// The set is made and counted, only the answer gets lost.
    var losesAnswer = false
    var lines: [TopicSetLine]?
    var delay = Duration.zero
    /// No answer until it is let go.
    var holds = false

    func make(_ request: TopicSetRequest, subscription: String?) async throws -> TopicSetAnswer {
        asked.append(request)
        if delay > .zero { try await Task.sleep(for: delay) }
        while holds { try await Task.sleep(for: .milliseconds(5)) }
        if let error { throw error }
        if forgotten.contains(request.id) { throw TopicSetError.gone }
        if let answer = answered[request.id] { return answer }
        let limit = subscription == nil ? TopicSets.freeSets : TopicSets.setsAMonth
        guard count(subscription) < limit else { throw subscription == nil ? TopicSetError.freeSetsOver : .monthOver }
        if subscription == nil { used += 1 } else { paid += 1 }
        let answer = TopicSetAnswer(
            title: request.kind == .words ? "On holiday" : "About money", words: lines ?? Self.sample(request.kind), left: limit - count(subscription)
        )
        answered[request.id] = answer
        if losesAnswer { throw TopicSetError.offline }
        return answer
    }

    func left(subscription: String?) async throws -> Int {
        leftCalls += 1
        if let error { throw error }
        return (subscription == nil ? TopicSets.freeSets : TopicSets.setsAMonth) - count(subscription)
    }

    private func count(_ subscription: String?) -> Int { subscription == nil ? used : paid }

    func drop(_ request: TopicSetRequest, subscription: String?) async { dropped.append(request.id) }

    static func sample(_ kind: TopicSetKind) -> [TopicSetLine] {
        guard kind == .words else {
            return [
                TopicSetLine(word: "to cost an arm and a leg", translation: "стоить целое состояние", example: "This bag costs an arm and a leg.", exampleTranslation: "Эта сумка стоит целое состояние.", partOfSpeech: "phrase"),
                TopicSetLine(word: "Don't put all your eggs in one basket.", translation: "Не клади все яйца в одну корзину.", partOfSpeech: "phrase"),
                TopicSetLine(word: "to make ends meet", translation: "сводить концы с концами", example: "They can hardly make ends meet.", exampleTranslation: "Они едва сводят концы с концами.", partOfSpeech: "phrase")
            ]
        }
        let words = [
            ("luggage", "багаж", "My luggage is still on the plane."), ("boarding pass", "посадочный талон", "Show your boarding pass, please."),
            ("to check in", "заселиться", "We checked in at three o'clock."), ("receipt", "чек", "Can I have a receipt, please?"),
            ("round trip", "поездка туда и обратно", "A round trip costs forty dollars."), ("tip", "чаевые", "We left a tip for the waiter."),
            ("delay", "задержка", "There is a delay of one hour."), ("suitcase", "чемодан", "My suitcase is too heavy."),
            ("bill", "счёт", "Could we have the bill, please?"), ("to book", "бронировать", "We booked a room with a view."),
            ("ticket office", "билетная касса", "The ticket office opens at nine."), ("platform", "платформа", "The train leaves from platform two."),
            ("reservation", "бронь", "I have a reservation for two."), ("menu", "меню", "Can we see the menu?"),
            ("map", "карта", "The map shows every street."), ("customs", "таможня", "We waited at customs."),
            ("gate", "выход на посадку", "Our gate has changed."), ("key card", "ключ-карта", "My key card doesn't work."),
            ("beach", "пляж", "The beach is five minutes away."), ("souvenir", "сувенир", "I bought a small souvenir.")
        ]
        return words.map { TopicSetLine(word: $0.0, translation: $0.1, example: $0.2, partOfSpeech: "noun") }
    }
}
#endif

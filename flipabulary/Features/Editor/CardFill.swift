import Foundation
import Observation

/// Filling in the open card by AI: one for every editor.
@MainActor
@Observable
final class CardFill {
    enum State: Equatable {
        case idle, working
        case filled(CardFilling)
        case misspelt(String)
        case unknown
        case trouble(TopicSetError)
    }

    private(set) var state = State.idle
    /// A language the stack cannot keep, written by hand.
    var languages: (learned: TopicLanguage, translation: TopicLanguage)?

    @ObservationIgnored private var work: Task<Void, Never>?
    /// Sent, and the answer never came: asked again under the same number it costs nothing.
    @ObservationIgnored private var sent: CardFillRequest?
    /// Filled in here already: the service does not count it again today.
    @ObservationIgnored private var filledWords: Set<String> = []

    /// The answer belongs to the word that was asked: under another word there is none, and with the old word it is back.
    func state(for draft: CardDraft) -> State {
        if case .filled(let filling) = state, filling.asked.trimmedWord != draft.trimmedWord { .idle } else { state }
    }

    func filling(of draft: CardDraft) -> CardFilling? {
        if case .filled(let filling) = state(for: draft) { filling } else { nil }
    }

    /// Costs nothing more, also when no card is left.
    func isPaidFor(_ draft: CardDraft) -> Bool { sent != nil || filledWords.contains(draft.trimmedWord) }

    /// The service counts a card once a day for the same `cardID` and word.
    func start(
        _ draft: CardDraft, cardID: UUID, languages: (learned: TopicLanguage, translation: TopicLanguage), sets: TopicSets,
        onFilled: @escaping @MainActor (CardFilling) -> Void, onUsedUp: @escaping @MainActor () -> Void
    ) {
        guard state != .working else { return }
        let request = {
            var new = CardFillRequest(
                learned: languages.learned, translation: languages.translation, cards: [.init(id: cardID, line: TopicSetLine(draft))],
                wanted: CardText.allCases.filter(draft.isBlank)
            )
            if let sent { new.id = sent.id }
            // Another question under the old number would bring the old answer.
            return new == sent ? new : CardFillRequest(learned: new.learned, translation: new.translation, cards: new.cards, wanted: new.wanted)
        }()
        sent = request
        state = .working
        work = Task { [weak self] in
            do {
                let answer = try await sets.fill(request).first
                guard let self, !Task.isCancelled else { return }
                sent = nil
                switch answer?.state {
                case .filled where answer?.meanings.isEmpty == false:
                    filledWords.insert(draft.trimmedWord)
                    onFilled(CardFilling(asked: draft, meanings: answer?.meanings ?? []))
                case .misspelt:
                    state = answer?.suggestion.map(State.misspelt) ?? .unknown
                case .over:
                    state = .idle
                    onUsedUp()
                default:
                    state = .unknown
                }
            } catch let error as TopicSetError {
                guard let self, !Task.isCancelled else { return }
                if error == .freeSetsOver {
                    sent = nil
                    state = .idle
                    onUsedUp()
                } else {
                    state = error == .notUnderstood ? .unknown : .trouble(error)
                }
            } catch {
                guard let self, !Task.isCancelled else { return }
                state = .idle
            }
        }
    }

    func show(_ filling: CardFilling) { state = .filled(filling) }

    /// Given up, saved, or another word: an answer on the way is dropped and not counted.
    func reset() {
        if state == .working {
            work?.cancel()
            sent = nil
        }
        work = nil
        state = .idle
    }

    /// The texts belong to the word and the languages that were asked.
    func questionChanged() {
        switch state {
        case .working, .misspelt, .unknown, .trouble: reset()
        case .idle, .filled: break
        }
    }
}

import Foundation
import Observation

/// What the translation of the phone offers for the empty fields of a card. It never writes by itself.
@MainActor
@Observable
final class CardTranslation {
    enum Offer: Equatable {
        /// A tap asks for the languages, or loads them.
        case start
        /// The languages have to be loaded first.
        case load(TranslationPair)
        case text(String)
        /// Neither the translation nor the languages came. A tap tries again.
        case failed
    }

    struct Question: Equatable {
        let target: CardText
        let text: String
        let pair: TranslationPair?
    }

    private(set) var offers: [CardText: Offer] = [:]
    /// The system window is open or on its way.
    private(set) var isLoading = false
    let translator = PhoneTranslator()

    /// Pairs the learner did not want to load: only a button is left of the offer.
    private static let declinedKey = "flipabulary.translation.declined.v1"
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    /// The empty half of the word and of the example, each from the other half.
    static func questions(for draft: CardDraft, learned: TopicLanguage?, translation: TopicLanguage?) -> [Question] {
        let there = TranslationPair(learned, translation), back = TranslationPair(translation, learned)
        return [(CardText.word, CardText.translation), (.example, .exampleTranslation)].compactMap { original, translated in
            switch (draft.isBlank(original), draft.isBlank(translated)) {
            case (false, true): Question(target: translated, text: Self.trimmed(draft[keyPath: original.inDraft]), pair: there)
            case (true, false): Question(target: original, text: Self.trimmed(draft[keyPath: translated.inDraft]), pair: back)
            default: nil
            }
        }
    }

    private static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Runs in a task of the view: cancelled as soon as the question changes, and a late answer is dropped.
    func answer(_ questions: [Question], languagesAreKnown: Bool) async {
        // An old answer does not stand under a new word.
        offers = offers.filter { target, offer in
            switch offer {
            case .text: false
            case .load(let pair): questions.contains { $0.target == target && $0.pair == pair }
            case .start: questions.contains { $0.target == target }
            case .failed: false
            }
        }
        guard !questions.isEmpty else { return }
        do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
        guard languagesAreKnown else {
            guard await PhoneTranslator.isThere, !Task.isCancelled else { return }
            offers = questions.first.map { [$0.target: .start] } ?? [:]
            return
        }
        var new: [CardText: Offer] = [:]
        for (pair, asked) in Dictionary(grouping: questions, by: \.pair) {
            guard let pair else { continue }
            switch await PhoneTranslator.readiness(of: pair) {
            case .ready:
                guard let answers = await translator.translate(asked.map(\.text), pair) else {
                    if let first = asked.first { new[first.target] = .failed }
                    continue
                }
                for (question, answer) in zip(asked, answers) {
                    let text = TranslationCase.fitted(Self.trimmed(answer), to: question.text, language: pair.target)
                    // The same word back is no translation.
                    if !text.isEmpty, text.caseInsensitiveCompare(question.text) != .orderedSame { new[question.target] = .text(text) }
                }
            case .needsDownload:
                guard let first = asked.first, !new.values.contains(where: { if case .text = $0 { false } else { true } }) else { continue }
                new[first.target] = isDeclined(pair) ? .start : .load(pair)
            case .impossible: continue
            }
        }
        guard !Task.isCancelled else { return }
        offers = new
    }

    func load(_ pair: TranslationPair) async -> Bool {
        guard !isLoading else { return false }
        isLoading = true
        defer { isLoading = false }
        let isLoaded = await translator.load(pair)
        if isLoaded { decline(pair, false) }
        return isLoaded
    }

    func notNow(_ pair: TranslationPair) {
        decline(pair, true)
        offers = offers.mapValues { $0 == .load(pair) ? .start : $0 }
    }

    /// Asked for by a tap after "Not now".
    func offerAgain(_ pair: TranslationPair, for target: CardText) {
        decline(pair, false)
        offers[target] = .load(pair)
    }

    func clear() { offers = [:] }

    private func key(_ pair: TranslationPair) -> String { [pair.source, pair.target].sorted().joined(separator: "|") }
    private func isDeclined(_ pair: TranslationPair) -> Bool { defaults.stringArray(forKey: Self.declinedKey)?.contains(key(pair)) ?? false }

    private func decline(_ pair: TranslationPair, _ isDeclined: Bool) {
        var pairs = (defaults.stringArray(forKey: Self.declinedKey) ?? []).filter { $0 != key(pair) }
        if isDeclined { pairs.append(key(pair)) }
        defaults.set(pairs, forKey: Self.declinedKey)
    }
}

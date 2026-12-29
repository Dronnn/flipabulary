import Foundation
import Observation
import SwiftUI

/// The words of an import that came without a translation, and the phone that translates them.
@MainActor
@Observable
final class ImportTranslation {
    typealias Languages = (learned: TopicLanguage, translation: TopicLanguage)

    var selection: ImportSelection
    /// The device can translate these languages, or they are not known yet.
    private(set) var isOffered = false
    private(set) var isRunning = false
    private(set) var problem: String?
    /// The languages of the translations that are there or on their way.
    private(set) var pair: TranslationPair?
    var asksForLanguages = false
    let translator = PhoneTranslator()

    @ObservationIgnored private var stackLanguages: (word: String?, translation: String?)
    @ObservationIgnored private var answered: Languages?
    @ObservationIgnored private var goesOn = false
    /// By hand: nothing begins by itself any more.
    @ObservationIgnored private var isChosen = false
    @ObservationIgnored private var task: Task<Void, Never>?

    init(plan: ImportPlan) { selection = ImportSelection(plan: plan) }

    private var plan: ImportPlan { selection.plan }

    private var languages: Languages? {
        if let answered { return answered }
        guard let learned = stackLanguages.word ?? plan.wordLanguageCode,
              let translation = stackLanguages.translation ?? plan.translationLanguageCode else { return nil }
        return (TopicLanguage(code: learned), TopicLanguage(code: translation))
    }

    private var wanted: TranslationPair? { languages.flatMap { TranslationPair($0.learned, $0.translation) } }

    /// Nothing to ask and nothing to load: the translations are there at once.
    func begin() async {
        guard plan.untranslatedCount > 0 else { return }
        await checkOffer()
        guard isOffered, !isChosen, let pair = wanted, await PhoneTranslator.readiness(of: pair) == .ready,
              !Task.isCancelled, !isChosen, pair == wanted, self.pair == nil else { return }
        selection.way = .phone
        translate(mayLoad: false)
    }

    func choose(_ way: ImportSelection.Way) {
        isChosen = true
        selection.way = way
        guard way == .phone, selection.translated.count == selection.corrected.count(where: \.isAlone) || problem != nil else { return }
        translate(mayLoad: true)
    }

    /// Another stack may have other languages: what was translated does not fit there.
    func changeStack(word: String?, translation: String?) {
        stackLanguages = (word, translation)
        if word != nil, translation != nil { answered = nil }
        Task { await checkOffer() }
        guard let pair, pair != wanted else { return }
        stop()
        selection.forgetTranslations()
        self.pair = nil
        if selection.way == .phone { translate(mayLoad: true) }
    }

    /// The stack keeps them when the words are imported.
    func answer(_ learned: TopicLanguage, _ translation: TopicLanguage) {
        answered = (learned, translation)
        goesOn = true
    }

    func languagesClosed() {
        if goesOn { translate(mayLoad: true) } else if languages == nil { selection.way = .skip }
        goesOn = false
    }

    func stop() {
        task?.cancel()
        task = nil
        isRunning = false
    }

    /// Languages this device cannot translate: then it is not offered.
    private func checkOffer() async {
        guard plan.untranslatedCount > 0 else { return }
        guard await PhoneTranslator.isThere else { return isOffered = false }
        var pair: TranslationPair?, isPossible = true
        repeat {
            pair = wanted
            if let pair { isPossible = await PhoneTranslator.readiness(of: pair) != .impossible } else { isPossible = languages == nil }
            // Other languages were chosen meanwhile: they count.
        } while pair != wanted
        isOffered = isPossible
    }

    private func translate(mayLoad: Bool) {
        guard !isRunning else { return }
        guard languages != nil else { return asksForLanguages = true }
        problem = nil
        guard let pair = wanted else { return fail("This device does not translate these languages.") }
        isRunning = true
        self.pair = pair
        task = Task {
            let problem = await translateAll(pair, mayLoad: mayLoad)
            guard !Task.isCancelled else { return }
            isRunning = false
            if let problem { fail(problem) }
        }
    }

    /// What went wrong; nil when all is translated.
    private func translateAll(_ pair: TranslationPair, mayLoad: Bool) async -> String? {
        switch await PhoneTranslator.readiness(of: pair) {
        case .ready: break
        case .impossible: return "This device does not translate these languages."
        case .needsDownload:
            guard mayLoad, !Task.isCancelled, await translator.load(pair) else { return "The languages were not loaded." }
        }
        for deck in plan.decks.indices {
            // In parts: the first words are seen soon.
            let missing = selection.missing(in: deck).map { (row: $0, card: plan.decks[deck].untranslated[$0.card]) }
            for start in stride(from: 0, to: missing.count, by: 40) {
                guard !Task.isCancelled else { return nil }
                let part = missing[start..<min(start + 40, missing.count)]
                let answers = await translator.translate(part.map(\.card.word), pair)
                guard !Task.isCancelled else { return nil }
                guard let answers else { return "The translation did not work." }
                var translated: [ImportSelection.Row: ImportedCard] = [:]
                for (word, answer) in zip(part, answers) {
                    let text = TranslationCase.fitted(answer.trimmingCharacters(in: .whitespacesAndNewlines), to: word.card.word, language: pair.target)
                    guard !text.isEmpty, text.caseInsensitiveCompare(word.card.word) != .orderedSame else { continue }
                    var card = word.card
                    card.translation = text
                    if card.fitsCardLimits { translated[word.row] = card }
                }
                selection.add(translated)
            }
        }
        return nil
    }

    private func fail(_ problem: String) {
        self.problem = problem
        if selection.translated.isEmpty { selection.way = .skip }
        AccessibilityNotification.Announcement(L10n.text(problem)).post()
    }
}

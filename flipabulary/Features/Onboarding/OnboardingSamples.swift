import Foundation
import SwiftData

/// The words of the onboarding. English is learned, in the English interface Spanish; the translation follows the
/// language of the interface.
struct OnboardingSample: Equatable {
    /// Also the key of its translation.
    let english: String
    let spanish: String
    let phonetics: (english: String, spanish: String)
    /// Also the key of its translation.
    let englishExample: String
    let spanishExample: String

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.english == rhs.english }

    var word: String { Self.learnsSpanish ? spanish : english }
    var translation: String { L10n.text(english) }
    var example: String { Self.learnsSpanish ? spanishExample : englishExample }
    var translatedExample: String { L10n.text(englishExample) }
    var phonetic: String { Self.learnsSpanish ? phonetics.spanish : phonetics.english }

    /// The language the texts of the app are shown in.
    static var interfaceLanguage: AppLanguage {
        if let language = L10n.language, !language.isSystem { return language }
        return Bundle.main.preferredLocalizations.first.flatMap(AppLanguage.matching) ?? .english
    }

    static var learnsSpanish: Bool { interfaceLanguage == .english }

    /// For the cards and widgets.
    static let cards = [
        OnboardingSample(
            english: "ephemeral", spanish: "efímero", phonetics: ("ɪˈfem(ə)rəl", "eˈfimeɾo"),
            englishExample: "Success can be ephemeral.", spanishExample: "El éxito puede ser efímero."
        ),
        OnboardingSample(
            english: "ubiquitous", spanish: "ubicuo", phonetics: ("juːˈbɪkwɪtəs", "uˈβikwo"),
            englishExample: "Phones are ubiquitous today.", spanishExample: "Hoy el móvil es ubicuo."
        ),
        OnboardingSample(
            english: "mitigate", spanish: "mitigar", phonetics: ("ˈmɪtɪɡeɪt", "mitiˈɣaɾ"),
            englishExample: "Trees can mitigate the heat.", spanishExample: "Los árboles pueden mitigar el calor."
        ),
        OnboardingSample(
            english: "resilient", spanish: "resiliente", phonetics: ("rɪˈzɪliənt", "resiˈljente"),
            englishExample: "Cats are resilient.", spanishExample: "El gato es resiliente."
        ),
        OnboardingSample(
            english: "ambiguous", spanish: "ambiguo", phonetics: ("æmˈbɪɡjuəs", "amˈbiɣwo"),
            englishExample: "His message was ambiguous.", spanishExample: "Su mensaje fue ambiguo."
        )
    ]

    /// Short ones, for the exercises.
    static let practice = [
        OnboardingSample(
            english: "lemon", spanish: "limón", phonetics: ("ˈlemən", "liˈmon"),
            englishExample: "I drink tea with lemon.", spanishExample: "Bebo té con limón."
        ),
        OnboardingSample(
            english: "milk", spanish: "leche", phonetics: ("mɪlk", "ˈletʃe"),
            englishExample: "The cat stole my milk.", spanishExample: "El gato robó mi leche."
        ),
        OnboardingSample(
            english: "friend", spanish: "amigo", phonetics: ("frend", "aˈmiɣo"),
            englishExample: "My friend sings in the shower.", spanishExample: "Mi amigo canta en la ducha."
        ),
        OnboardingSample(
            english: "cheese", spanish: "queso", phonetics: ("tʃiːz", "ˈkeso"),
            englishExample: "The mouse dreams of cheese.", spanishExample: "El ratón sueña con queso."
        ),
        OnboardingSample(
            english: "monkey", spanish: "mono", phonetics: ("ˈmʌŋki", "ˈmono"),
            englishExample: "The monkey took my hat.", spanishExample: "El mono me quitó el sombrero."
        )
    ]
}

extension OnboardingSample {
    /// The recording of the learner, or the voice of the phone.
    func heard(_ id: UUID, recording: Data?) -> HeardWord {
        HeardWord(id: id, word: word, languageCode: Self.learnsSpanish ? "es" : "en", recording: recording)
    }
}

/// The real exercises over a library in memory: nothing is added to the words of the learner, no free day is used.
@MainActor
@Observable
final class OnboardingPractice {
    private(set) var mode = PracticeMode.quiz
    private(set) var tried: Set<PracticeMode> = []
    private(set) var run: PracticeRun?
    /// The pairs of the small game were found.
    var hasPlayed = false

    @ObservationIgnored let language: AppLanguage
    @ObservationIgnored private let service: PracticeService?
    @ObservationIgnored private let container: ModelContainer?
    @ObservationIgnored private var ids: [UUID] = []
    @ObservationIgnored private var turn = 0

    init(tried: Set<PracticeMode> = []) {
        self.tried = tried
        language = OnboardingSample.interfaceLanguage
        let schema = FlipabularySchema.schema
        container = try? ModelContainer(
            for: schema,
            configurations: [ModelConfiguration("onboarding", schema: schema, isStoredInMemoryOnly: true)]
        )
        service = container.map { PracticeService(modelContext: ModelContext($0)) }
        guard let context = service?.modelContext else { return }
        let stack = VocabularyStack(name: "onboarding")
        stack.wordLanguageCode = OnboardingSample.learnsSpanish ? "es" : "en"
        context.insert(stack)
        for sample in OnboardingSample.practice {
            let card = VocabularyCard(word: sample.word, translation: sample.translation, stack: stack)
            card.phonetic = sample.phonetic
            card.sourceExample = sample.example
            card.translatedExample = sample.translatedExample
            context.insert(card)
            ids.append(card.id)
        }
        try? context.save()
        select(.quiz)
    }

    func select(_ mode: PracticeMode) {
        self.mode = mode
        // Another word every time, but only one that can be asked this way.
        let order = ids[(turn % max(1, ids.count))...] + ids[..<(turn % max(1, ids.count))]
        turn += 1
        run = mode == .pairs
            ? service?.start(wordIDs: ids, modes: [mode], count: 4)
            : order.lazy.compactMap { self.service?.start(wordIDs: [$0], modes: [mode], count: 1) }.first
    }

    /// Goes on with the next mode that was not tried yet.
    func finished() {
        guard let run, run.summary.words > 0 else { return }
        tried.insert(mode)
        let modes = PracticeMode.available
        let index = modes.firstIndex(of: mode) ?? 0
        select((modes[(index + 1)...] + modes[...index]).first { !tried.contains($0) } ?? mode)
    }
}

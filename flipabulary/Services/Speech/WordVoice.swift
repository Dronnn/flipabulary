import AVFoundation
import NaturalLanguage
import Observation
import UIKit

/// A word that can be heard, saved or still being written.
struct HeardWord: Equatable {
    /// The card; the button of the same word shows that it plays.
    var id: UUID
    var word: String
    var stackID: UUID?
    var languageCode: String?
    var recording: Data?
    var choice: WordVoiceChoice?
}

/// What stands in the way of a word being heard.
enum SpeechProblem: Identifiable, Equatable {
    /// Nobody has said which language the stack teaches.
    case language(HeardWord)
    case noVoice(TopicLanguage)

    var id: String {
        switch self {
        case .language(let word): "language" + word.id.uuidString
        case .noVoice(let language): "voice" + (language.code ?? "")
        }
    }
}

/// Decides what is heard for a word: the learner's recording, the voice of the system or nothing.
@MainActor
@Observable
final class WordVoice {
    enum Source: Equatable {
        case recording(Data)
        case speech(String)
        case needsLanguage
        case noVoice(String)
        case silent
        /// Without a voice in the settings, or nothing that can be read.
        case nothing
    }

    private let preferences: PreferencesStore
    private let sound: WordSoundService
    @ObservationIgnored private let load: @Sendable () -> [SpeechVoice]
    /// Nil until they are read: the system takes a moment for that.
    private(set) var voices: [SpeechVoice]? { didSet { found = [:] } }
    /// Asked for with every card that is drawn.
    @ObservationIgnored private var found: [String: [SpeechVoice]] = [:]
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored nonisolated(unsafe) private var observers: [NSObjectProtocol] = []
    /// Counts what is asked for: only the newest is heard, and nothing after the app was left.
    @ObservationIgnored private var asked = 0
    @ObservationIgnored private var reading = 0

    init(preferences: PreferencesStore, sound: WordSoundService, load: @escaping @Sendable () -> [SpeechVoice] = SpeechVoice.onThisDevice) {
        self.preferences = preferences
        self.sound = sound
        self.load = load
        // A voice was downloaded or deleted, or a phone was in the settings of iOS meanwhile.
        for name in [AVSpeechSynthesizer.availableVoicesDidChangeNotification, UIApplication.willEnterForegroundNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if self?.voices != nil { self?.reload() } }
            })
        }
        observers.append(NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.asked += 1 }
        })
        reload()
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    private func reload() {
        reading += 1
        let reading = reading
        loading = Task { [weak self, load] in
            let read = await Task.detached(priority: .utility) { load() }.value
            // An older answer may come later.
            if reading == self?.reading { self?.voices = read }
        }
    }

    // MARK: What is heard

    var settings: SpeechSettings { preferences.preferences.speech }

    func source(of word: HeardWord) -> Source {
        if word.choice == .silent { return .silent }
        // A chosen recording that is gone means: as usual.
        if let recording = word.recording, word.choice != .apple { return .recording(recording) }
        guard settings.engine == .apple || word.choice == .apple, Speech.text(of: word.word) != nil else { return .nothing }
        guard let code = word.languageCode else { return .needsLanguage }
        return canSpeak(code) ? .speech(code) : .noVoice(code)
    }

    /// True as long as the voices are not read yet.
    func canSpeak(_ code: String) -> Bool { voices == nil || !voices(for: code).isEmpty }

    func voices(for code: String) -> [SpeechVoice] {
        guard let voices else { return [] }
        if let known = found[code] { return known }
        let mine = voices.filter { $0.speaks(code) }
        found[code] = mine
        return mine
    }

    /// The chosen voice, or the best one while that is not there.
    func voice(for code: String) -> SpeechVoice? {
        let mine = voices(for: code)
        return mine.first { $0.id == settings.voices[Self.key(code)] } ?? SpeechVoice.best(of: mine, for: code, regions: Self.regions)
    }

    func choose(_ voice: SpeechVoice?, for code: String) { preferences.preferences.speech.voices[Self.key(code)] = voice?.id }
    func chosenVoice(for code: String) -> String? { settings.voices[Self.key(code)] }

    private static func key(_ code: String) -> String { TopicLanguage(code: code).code ?? code }
    private static var regions: [String] { Locale.preferredLanguages.compactMap { Locale(identifier: $0).region?.identifier } + [Locale.current.region?.identifier].compactMap { $0 } }

    // MARK: Playing

    func isHeard(_ id: UUID) -> Bool { sound.isPlaying(id) }

    /// The words are out of sight: what is heard ends, what was asked for does not begin.
    func silence(_ ids: [UUID]) {
        asked += 1
        if ids.contains(where: sound.isPlaying) { sound.stop() }
    }

    /// A tap on the speaker: begins, or stops what is heard. What stands in the way is handed back.
    /// - Parameter delay: until a window is out of the way.
    func toggle(_ word: HeardWord, slowly: Bool = false, after delay: Duration? = nil) async -> SpeechProblem? {
        asked += 1
        let asked = asked
        if sound.isPlaying(word.id) {
            sound.stop()
            guard slowly else { return nil }
        }
        if let delay { try? await Task.sleep(for: delay) }
        await loading?.value
        // Something else was asked for meanwhile, or the learner has begun to speak.
        guard asked == self.asked else { return nil }
        if case .recording = sound.activity { return nil }
        switch source(of: word) {
        case .recording(let data): return await sound.play(data, owner: word.id) ? nil : fail("The recording can't be played.")
        case .speech(let code):
            guard let speech = speech(for: word.word, in: code, slowly: slowly) else { return nil }
            return await sound.say(speech, owner: word.id) ? nil : fail("The word can't be read right now. Please try again.")
        case .needsLanguage: return .language(word)
        case .noVoice(let code): return .noVoice(TopicLanguage(code: code))
        case .silent, .nothing: return nil
        }
    }

    /// A word was said that could not be played.
    @ObservationIgnored var onFailure: ((String) -> Void)?

    private func fail(_ text: String) -> SpeechProblem? {
        onFailure?(text)
        return nil
    }

    /// The word has just been seen. Nobody asked, so nothing is asked back.
    /// - Parameter recordings: whether the learner's own voice may be heard here by itself.
    func playUnasked(_ word: HeardWord, recordings: Bool) async {
        // VoiceOver reads the word itself.
        guard !UIAccessibility.isVoiceOverRunning else { return }
        asked += 1
        switch source(of: word) {
        case .recording(let data):
            if recordings { await sound.playUnasked(data, owner: word.id) }
        case .speech(let code):
            guard settings.playsUnasked, voices != nil, let speech = speech(for: word.word, in: code) else { return }
            await sound.sayUnasked(speech, owner: word.id)
        case .needsLanguage, .noVoice, .silent, .nothing: return
        }
    }

    private func speech(for word: String, in code: String, slowly: Bool = false) -> Speech? {
        Speech.text(of: word).map { Speech(text: $0, languageCode: code, voiceID: voice(for: code)?.id, pace: slowly ? .slow : settings.pace) }
    }

    /// Lets hear a voice before it is chosen.
    func sample(_ voice: SpeechVoice, id: UUID) async {
        if sound.isPlaying(id) { return sound.stop() }
        let text = Self.greeting(in: voice.languageCode)
        if await !sound.say(Speech(text: text, languageCode: voice.languageCode, voiceID: voice.id, pace: settings.pace), owner: id) {
            onFailure?("The word can't be read right now. Please try again.")
        }
    }

    /// The name of the language in the language itself: a short word every voice can say.
    private static func greeting(in code: String) -> String {
        let locale = Locale(identifier: code), base = locale.language.languageCode?.identifier ?? code
        return locale.localizedString(forLanguageCode: base) ?? base
    }

    // MARK: Language

    /// What the words of a stack look like. Only a proposal: single words can be of many languages.
    nonisolated static func likelyLanguage(of words: [String]) -> TopicLanguage? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(words.prefix(200).joined(separator: ". "))
        guard let (language, share) = recognizer.languageHypotheses(withMaximum: 1).first, share > 0.5 else { return nil }
        return TopicLanguage(code: language.rawValue)
    }
}

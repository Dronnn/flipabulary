import Foundation
import Observation
import SwiftUI

enum OnboardingStep: Int, CaseIterable, Codable, Sendable {
    case welcome
    case words
    case cards
    case widgets
    case practice
    case progress
    case ready
}

/// Where the last step leads.
enum OnboardingExit {
    case look, addWord, importList
}

/// A word typed in the onboarding. The sample is never kept.
struct OnboardingWord: Codable, Equatable, Identifiable {
    var word = ""
    var translation = ""
    var example = ""
    var recording: Data?
    var isSample = false

    var id: String { SearchNormalizer.normalize(word) }

    static var sample: OnboardingWord {
        let sample = OnboardingSample.cards[0]
        return OnboardingWord(word: sample.word, translation: sample.translation, example: sample.example)
    }

    var isEmpty: Bool { word.isEmpty && translation.isEmpty && example.isEmpty && recording == nil }

    /// The sample stays one when the learner has recorded it.
    var hasTextOfSample: Bool {
        let sample = Self.sample
        return word == sample.word && translation == sample.translation && example == sample.example
    }

    var draft: CardDraft {
        var draft = CardDraft()
        draft.word = word
        draft.translation = translation
        draft.sourceExample = example
        draft.recording = recording
        return draft
    }
}

@MainActor
@Observable
final class OnboardingStore {
    static let completedKey = "flipabulary.onboarding.completed.v1"
    /// The steps of version 1 had other numbers.
    static let stepKey = "flipabulary.onboarding.step.v2"
    static let wordsKey = "flipabulary.onboarding.words.v1"
    static let declinedKey = "flipabulary.onboarding.declinesWords.v1"

    private let defaults: UserDefaults

    private(set) var hasCompleted: Bool
    private(set) var step: OnboardingStep
    /// Typed in the step "Your words", the sample included.
    private(set) var words: [OnboardingWord]
    /// Nil until something is typed.
    private var typed: OnboardingWord?
    /// In the fields of that step: first the sample in the language of the moment, ready to be added with one tap.
    var entry: OnboardingWord {
        get { typed ?? (words.isEmpty ? .sample : OnboardingWord()) }
        set { typed = newValue }
    }
    /// The switch of the last step.
    var keepsWords: Bool {
        didSet { defaults.set(!keepsWords, forKey: Self.declinedKey) }
    }
    /// Set at the end, carried out when the onboarding has closed.
    private(set) var exit = OnboardingExit.look

    var isPresented: Bool

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        var suppressForUITests = false
        #if DEBUG
        if defaults === UserDefaults.standard {
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("-UITestOnboarding") {
                defaults.removeObject(forKey: Self.completedKey)
                defaults.removeObject(forKey: Self.stepKey)
                defaults.removeObject(forKey: Self.wordsKey)
                defaults.removeObject(forKey: Self.declinedKey)
            } else if !arguments.contains("-UITestOnboardingKeepState"),
                      arguments.contains("-UITestInMemory") {
                suppressForUITests = true
            }
        }
        #endif

        let completed = suppressForUITests || defaults.bool(forKey: Self.completedKey)
        hasCompleted = completed

        if !completed,
           let rawValue = defaults.object(forKey: Self.stepKey) as? Int,
           let savedStep = OnboardingStep(rawValue: rawValue) {
            step = savedStep
        } else {
            step = .welcome
        }

        words = defaults.data(forKey: Self.wordsKey).flatMap { try? JSONDecoder().decode([OnboardingWord].self, from: $0) } ?? []
        keepsWords = !defaults.bool(forKey: Self.declinedKey)
        isPresented = !completed
    }

    /// Offered on the last step.
    var ownWords: [OnboardingWord] { words.filter { !$0.isSample } }

    /// The voice of the learner for the card of the next step, which shows the sample.
    var recordingOfSample: Data? {
        // Another language of the interface has another sample.
        words.first { $0.isSample && $0.word == OnboardingWord.sample.word }?.recording ?? (entry.hasTextOfSample ? entry.recording : nil)
    }

    func known(_ word: String) -> OnboardingWord? {
        let id = SearchNormalizer.normalize(word)
        return id.isEmpty ? nil : words.first { $0.id == id }
    }

    /// False when it is there already or cannot be saved as a word.
    func canAdd(_ word: OnboardingWord) -> Bool {
        known(word.word) == nil && word.draft.validateBasic(stackExists: true).isValid
    }

    func clearEntry() { typed = nil }

    /// Takes the word out of the fields. Nil when it cannot be added.
    @discardableResult
    func addEntry() -> OnboardingWord? {
        guard canAdd(entry) else { return nil }
        let sample = OnboardingWord.sample
        var word = entry
        word.word = entry.draft.trimmedWord
        word.translation = entry.draft.trimmedTranslation
        word.example = entry.draft.trimmedSourceExample
        // The sentence of the sample says nothing about another word.
        if word.word != sample.word, word.example == sample.example { word.example = "" }
        word.isSample = word.hasTextOfSample
        setWords(words + [word])
        typed = nil
        return word
    }

    /// An own word typed but not added is not lost by going on.
    private func addTypedEntry() {
        if step == .words, typed != nil { addEntry() }
    }

    func forgetWords() {
        setWords([])
        typed = nil
        keepsWords = true
    }

    private func setWords(_ words: [OnboardingWord]) {
        self.words = words
        defaults.set(words.isEmpty ? nil : try? JSONEncoder().encode(words), forKey: Self.wordsKey)
    }

    var isLastStep: Bool { step == .ready }

    var stepNumber: Int { step.rawValue + 1 }

    var stepCount: Int { OnboardingStep.allCases.count }

    func select(_ newStep: OnboardingStep) {
        setStep(newStep)
    }

    func advance() {
        addTypedEntry()
        guard let next = Self.nextStep(after: step) else {
            complete()
            return
        }
        setStep(next)
    }

    func goBack() {
        guard let previous = Self.previousStep(before: step) else { return }
        setStep(previous)
    }

    /// A word typed by hand is not lost: the last step offers to keep it.
    func skip() {
        addTypedEntry()
        if step != .ready, !ownWords.isEmpty { setStep(.ready) } else { complete() }
    }

    func complete(_ exit: OnboardingExit = .look) {
        self.exit = exit
        forgetWords()
        hasCompleted = true
        defaults.set(true, forKey: Self.completedKey)
        defaults.removeObject(forKey: Self.stepKey)
        step = .welcome
        isPresented = false
    }

    func presentAgain() {
        // Seen once is seen: closing the app in the middle of a replay must not bring it back at the next start.
        defaults.removeObject(forKey: Self.stepKey)
        forgetWords()
        step = .welcome
        isPresented = true
    }

    static func nextStep(after step: OnboardingStep) -> OnboardingStep? {
        OnboardingStep(rawValue: step.rawValue + 1)
    }

    static func previousStep(before step: OnboardingStep) -> OnboardingStep? {
        OnboardingStep(rawValue: step.rawValue - 1)
    }

    private func setStep(_ newStep: OnboardingStep) {
        step = newStep
        defaults.set(newStep.rawValue, forKey: Self.stepKey)
    }
}

// MARK: - Word set order demo

struct OnboardingSetOrderDemo: Equatable, Sendable {
    static let defaultWords = ["ubiquitous", "resilient", "mitigate"]

    private(set) var words: [String]

    init(words: [String] = OnboardingSetOrderDemo.defaultWords) {
        self.words = words
    }

    @discardableResult
    mutating func move(fromOffsets offsets: IndexSet, toOffset destination: Int) -> Bool {
        let before = words
        words.move(fromOffsets: offsets, toOffset: destination)
        return words != before
    }
}

// MARK: - Learning demo

enum OnboardingLearningDemoPhase: Equatable, Sendable {
    case prompt
    case revealed
    case learned
}

struct OnboardingLearningDemo: Equatable, Sendable {
    private(set) var snapshot: LearningSnapshot
    private(set) var simulatedDate: Date
    private(set) var phase: OnboardingLearningDemoPhase = .prompt
    private(set) var lastGrade: ReviewGrade?

    /// In the middle of learning, so that the ladder can move both ways.
    init(repeats: Int = 3) {
        snapshot = .fresh
        simulatedDate = Date(timeIntervalSince1970: 0)
        for _ in 0..<repeats {
            simulatedDate = snapshot.nextDueAt ?? simulatedDate
            snapshot = LearningEngine.grade(snapshot, grade: .good, rules: .default, at: simulatedDate).after
        }
    }

    var threshold: Int { LearningRules.default.correctThreshold }
    var repeatCount: Int { snapshot.repeatCount }
    var isRevealed: Bool { phase != .prompt }
    var canRate: Bool { phase == .revealed }
    var isLearned: Bool { snapshot.isFullyMastered }

    mutating func reveal() {
        guard phase == .prompt else { return }
        phase = .revealed
    }

    mutating func rate(_ grade: ReviewGrade) {
        guard canRate else { return }
        lastGrade = grade
        simulatedDate = snapshot.nextDueAt ?? simulatedDate
        snapshot = LearningEngine.grade(snapshot, grade: grade, rules: .default, at: simulatedDate).after
        if isLearned { phase = .learned }
    }

    mutating func tryAgain() {
        self = OnboardingLearningDemo()
    }
}

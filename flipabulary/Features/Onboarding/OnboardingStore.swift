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
    var isSample = false

    var id: String { SearchNormalizer.normalize(word) }

    var draft: CardDraft {
        var draft = CardDraft()
        draft.word = word
        draft.translation = translation
        draft.sourceExample = example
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

    private let defaults: UserDefaults

    private(set) var hasCompleted: Bool
    private(set) var step: OnboardingStep
    /// Typed in the step "Your words", the sample included.
    private(set) var words: [OnboardingWord]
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
        isPresented = !completed
    }

    /// Offered on the last step.
    var ownWords: [OnboardingWord] { words.filter { !$0.isSample } }

    func known(_ word: String) -> OnboardingWord? {
        let id = SearchNormalizer.normalize(word)
        return id.isEmpty ? nil : words.first { $0.id == id }
    }

    /// False when it is there already or cannot be saved as a word.
    func add(_ word: OnboardingWord) -> Bool {
        guard known(word.word) == nil, word.draft.validateBasic(stackExists: true).isValid else { return false }
        setWords(words + [word])
        return true
    }

    func forgetWords() { setWords([]) }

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
    private(set) var snapshot = LearningSnapshot.fresh
    private(set) var simulatedDate = Date(timeIntervalSince1970: 0)
    private(set) var phase: OnboardingLearningDemoPhase = .prompt
    private(set) var lastGrade: ReviewGrade?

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

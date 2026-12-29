import Foundation
import Observation
import SwiftUI
import Translation

/// From one language into another, as the system knows them.
struct TranslationPair: Hashable, Sendable {
    let source: String
    let target: String

    /// Nil when a language was typed by hand or both are the same.
    init?(_ source: TopicLanguage?, _ target: TopicLanguage?) {
        guard let source = source?.code, let target = target?.code, source != target else { return nil }
        self.source = source
        self.target = target
    }
}

/// Apple's translation on the device: free, and no text leaves it. A session exists only inside a view, so a screen
/// carries `.phoneTranslation(_:)` and hands its session to the work that waits here.
@MainActor
@Observable
final class PhoneTranslator {
    enum Readiness { case ready, needsDownload, impossible }

    fileprivate struct Job: Sendable {
        let id = UUID()
        let pair: TranslationPair
        /// Empty: only load the languages.
        let texts: [String]
        let done: CheckedContinuation<[String]?, Never>
    }

    fileprivate private(set) var configuration: TranslationSession.Configuration?
    @ObservationIgnored private var pair: TranslationPair?
    @ObservationIgnored private var jobs: [Job] = []
    @ObservationIgnored private var isServing = false
    /// A session of an earlier turn takes no more work.
    @ObservationIgnored private var turn = 0
    /// No view, no session: a question would wait for ever.
    @ObservationIgnored private var isGone = false

    // MARK: Asking

    /// The device can translate at all.
    static var isThere: Bool {
        get async {
            #if DEBUG
            if PreviewTranslation.current != nil { return true }
            if DebugLaunch.has("-UITestInMemory") { return false }
            #endif
            return await !LanguageAvailability().supportedLanguages.isEmpty
        }
    }

    static func readiness(of pair: TranslationPair) async -> Readiness {
        #if DEBUG
        if let fake = PreviewTranslation.current { return fake.readiness }
        if DebugLaunch.has("-UITestInMemory") { return .impossible }
        #endif
        let availability: LanguageAvailability
        // The newer engine was worse with single words, see docs/ai-sets/without-ai.md.
        if #available(iOS 26.4, *) { availability = LanguageAvailability(preferredStrategy: .lowLatency) } else { availability = LanguageAvailability() }
        return switch await availability.status(from: Locale.Language(identifier: pair.source), to: Locale.Language(identifier: pair.target)) {
        case .installed: .ready
        case .supported: .needsDownload
        default: .impossible
        }
    }

    /// Nil when it did not work. Ask only for languages that are ready: otherwise the system opens its window by itself.
    func translate(_ texts: [String], _ pair: TranslationPair) async -> [String]? {
        guard !texts.isEmpty else { return [] }
        #if DEBUG
        if let fake = PreviewTranslation.current { return fake.translate(texts) }
        #endif
        let answers = await run(texts, pair)
        return answers?.count == texts.count ? answers : nil
    }

    /// Opens the window of the system.
    func load(_ pair: TranslationPair) async -> Bool {
        #if DEBUG
        if let fake = PreviewTranslation.current { return fake.load() }
        #endif
        _ = await run([], pair)
        return await Self.readiness(of: pair) == .ready
    }

    private func run(_ texts: [String], _ pair: TranslationPair) async -> [String]? {
        guard !isGone, !Task.isCancelled else { return nil }
        return await withCheckedContinuation { done in
            jobs.append(Job(pair: pair, texts: texts, done: done))
            if !isServing { serve(pair) }
        }
    }

    private func serve(_ pair: TranslationPair) {
        isServing = true
        turn += 1
        if self.pair == pair, configuration != nil {
            configuration?.invalidate()
        } else {
            self.pair = pair
            var new = TranslationSession.Configuration(source: Locale.Language(identifier: pair.source), target: Locale.Language(identifier: pair.target))
            if #available(iOS 26.4, *) { new.preferredStrategy = .lowLatency }
            configuration = new
        }
    }

    // MARK: Used by the view

    fileprivate func begin() -> Int { turn }

    /// The next one of the session's languages.
    fileprivate func next(_ turn: Int) -> (id: UUID, texts: [String])? {
        guard turn == self.turn else { return nil }
        if let job = jobs.first(where: { $0.pair == pair }) { return (job.id, job.texts) }
        isServing = false
        if let other = jobs.first { serve(other.pair) }
        return nil
    }

    fileprivate func finish(_ id: UUID, _ answers: [String]?) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        jobs.remove(at: index).done.resume(returning: answers)
    }

    fileprivate func start() { isGone = false }

    /// The view is gone, and its session with it.
    fileprivate func stop() {
        isGone = true
        turn += 1
        let waiting = jobs
        jobs = []
        isServing = false
        configuration = nil
        pair = nil
        waiting.forEach { $0.done.resume(returning: nil) }
    }
}

extension View {
    /// On the root of a screen, once.
    func phoneTranslation(_ translator: PhoneTranslator) -> some View {
        translationTask(translator.configuration) { session in
            let turn = await translator.begin()
            while let job = await translator.next(turn) {
                do {
                    if job.texts.isEmpty {
                        try await session.prepareTranslation()
                        await translator.finish(job.id, [])
                    } else {
                        let answers = try await session.translations(from: job.texts.map { .init(sourceText: $0) })
                        await translator.finish(job.id, answers.map(\.targetText))
                    }
                } catch {
                    await translator.finish(job.id, nil)
                }
            }
        }
        .onAppear { translator.start() }
        .onDisappear { translator.stop() }
    }
}

#if DEBUG
/// `-DebugTranslation ok|load`: the simulator cannot translate.
@MainActor
final class PreviewTranslation {
    static let current = DebugLaunch.value(of: "-DebugTranslation").map { PreviewTranslation(needsDownload: $0 == "load") }

    private static let words = [
        "ladder": "лестница", "стремянка": "stepladder", "hammer": "молоток", "nail": "гвоздь", "wrench": "гаечный ключ",
        "Put the ladder against the wall.": "Поставь лестницу к стене.", "Поставь лестницу к стене.": "Put the ladder against the wall."
    ]
    private var needsDownload: Bool

    private init(needsDownload: Bool) { self.needsDownload = needsDownload }

    var readiness: PhoneTranslator.Readiness { needsDownload ? .needsDownload : .ready }

    func translate(_ texts: [String]) -> [String] { texts.map { Self.words[$0] ?? "[\($0)]" } }

    func load() -> Bool {
        needsDownload = false
        return true
    }
}
#endif

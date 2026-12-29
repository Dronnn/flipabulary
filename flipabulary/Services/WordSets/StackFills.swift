import Foundation
import Observation

/// Completing whole stacks: goes on when the screen is closed, and later where it stopped. One for all windows.
@MainActor
@Observable
final class StackFills {
    private struct Stored: Codable {
        var runs: [UUID: StackFillRun] = [:]
        var words: [UUID: [WaitingWord]] = [:]
    }

    /// By stack.
    private var stored: Stored { didSet { save() } }
    private(set) var troubles: [UUID: TopicSetError] = [:]
    private var works: [UUID: Task<Void, Never>] = [:]
    /// Everything has come back; the screen that is open shows it by itself.
    @ObservationIgnored var onReady: (UUID) -> Void = { _ in }
    /// The card is still in the stack, with the word and the translation it had.
    @ObservationIgnored var hasCard: (StackFillRun.Item, _ stackID: UUID) -> Bool = { _, _ in true }

    @ObservationIgnored private let sets: TopicSets
    @ObservationIgnored private let file: URL?
    @ObservationIgnored private var leftAppAt: Date?

    /// Without a file nothing is kept (tests, previews).
    init(sets: TopicSets, file: URL?) {
        self.sets = sets
        self.file = file
        stored = Stored()
        if let file { (stored, isBlocked) = Self.read(file) }
    }

    /// A file that cannot be read is put aside: the next save must not write over the words in it.
    private static func read(_ file: URL) -> (Stored, isBlocked: Bool) {
        guard FileManager.default.fileExists(atPath: file.path) else { return (Stored(), false) }
        do {
            return try (JSONDecoder().decode(Stored.self, from: Data(contentsOf: file)), false)
        } catch {
            return (Stored(), !putAside(file))
        }
    }

    private static func putAside(_ file: URL) -> Bool {
        let aside = file.deletingPathExtension().appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970)).json")
        return (try? FileManager.default.moveItem(at: file, to: aside)) != nil
    }

    /// The unreadable file still lies there.
    @ObservationIgnored private var isBlocked = false

    static var defaultFile: URL { URL.applicationSupportDirectory.appending(path: "stack-fills.json") }

    /// What is asked and what has come would be gone with the app.
    private(set) var isUnsaved = false

    /// Tapped by the learner, for example after making room on the phone.
    func saveAgain() {
        if isBlocked, let file { isBlocked = !Self.putAside(file) }
        save()
    }

    private func save() {
        guard let file else { return }
        guard !isBlocked else { return isUnsaved = true }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(stored).write(to: file, options: .atomic)
            if isUnsaved { isUnsaved = false }
        } catch {
            isUnsaved = true
        }
    }

    // MARK: Words without a translation

    func words(of stackID: UUID) -> [WaitingWord] { stored.words[stackID] ?? [] }

    /// Hands back those that were new.
    @discardableResult
    func keep(_ words: [WaitingWord], for stackID: UUID) -> [WaitingWord] {
        guard !words.isEmpty else { return [] }
        // "si" and "sí" are two words.
        var known = Set(self.words(of: stackID).map { $0.line.word.lowercased() })
        let new = words.filter { known.insert($0.line.word.lowercased()).inserted }
        if !new.isEmpty { stored.words[stackID, default: []] += new }
        return new
    }

    /// Out of another stack, or back from cards: the same spelling can be two meanings here.
    func bring(_ words: [WaitingWord], to stackID: UUID) {
        let known = self.words(of: stackID), new = Self.new(among: words, beside: known)
        if !new.isEmpty { stored.words[stackID] = known + new }
    }

    private static func new(among words: [WaitingWord], beside known: [WaitingWord]) -> [WaitingWord] {
        words.filter { word in !known.contains { $0.id == word.id || $0.line == word.line && $0.tags == word.tags } }
    }

    /// Those that became cards, or all.
    func forgetWords(_ ids: Set<UUID>? = nil, of stackID: UUID) {
        let rest = ids.map { ids in words(of: stackID).filter { !ids.contains($0.id) } } ?? []
        stored.words[stackID] = rest.isEmpty ? nil : rest
    }

    /// A stack is gone or its cards moved to another one.
    func stackIsGone(_ stackID: UUID, movedTo other: UUID?) {
        stop(stackID)
        // Out of one stack and into the other in one write: the app may end between two.
        var next = stored
        let words = next.words.removeValue(forKey: stackID) ?? [], run = next.runs.removeValue(forKey: stackID)
        if let other {
            let known = next.words[other] ?? [], new = Self.new(among: words, beside: known)
            if !new.isEmpty { next.words[other] = known + new }
        }
        stored = next
        troubles[stackID] = nil
        guard let other else { return }
        // The answers were paid for.
        if let run { move(run, to: other) }
    }

    /// At the start: the app ended after a stack was deleted and before its words were moved.
    func bringBackWords(from stackIDs: Set<UUID>, to stackID: UUID) {
        for lost in Set(stored.words.keys).union(stored.runs.keys).subtracting(stackIDs) { stackIsGone(lost, movedTo: stackID) }
    }

    private func move(_ run: StackFillRun, to stackID: UUID) {
        guard var there = stored.runs[stackID] else { return stored.runs[stackID] = run }
        guard there.learned == run.learned, there.translation == run.translation else { return }
        stop(stackID)
        let known = Set(there.items.map(\.id))
        there.items += run.items.filter { !known.contains($0.id) }
        there.parts = StackFillPart.allCases.filter { there.parts.contains($0) || run.parts.contains($0) }
        there.requestID = UUID()
        stored.runs[stackID] = there
    }

    // MARK: The run

    func run(of stackID: UUID) -> StackFillRun? { stored.runs[stackID] }

    func isWorking(_ stackID: UUID) -> Bool { works[stackID] != nil }

    func change(_ stackID: UUID, _ change: (inout StackFillRun) -> Void) {
        guard var run = stored.runs[stackID] else { return }
        change(&run)
        stored.runs[stackID] = run
    }

    func begin(_ run: StackFillRun, for stackID: UUID) {
        // Another window may have been faster.
        guard stored.runs[stackID] == nil, !run.items.isEmpty else { return }
        stored.runs[stackID] = run
        goOn(stackID)
    }

    /// Asks for the next part until everything is there.
    func goOn(_ stackID: UUID) {
        guard works[stackID] == nil, stored.runs[stackID]?.waiting.isEmpty == false else { return }
        // Told that it may count once more, and wanted.
        if troubles[stackID] == .gone { change(stackID) { $0.requestID = UUID() } }
        troubles[stackID] = nil
        works[stackID] = Task.withBackgroundTime { [weak self] in await self?.work(stackID) }
    }

    private func work(_ stackID: UUID) async {
        while !Task.isCancelled, let request = nextRequest(for: stackID) {
            let started = Date()
            do {
                let cards = try await sets.fill(request)
                // Stopped meanwhile, or the stack is gone.
                guard !Task.isCancelled, stored.runs[stackID]?.requestID == request.id else { return }
                var isEnough = true
                change(stackID) { isEnough = $0.take(cards) }
                if !isEnough { return end(stackID, sets.isSubscribed ? .monthOver : .freeSetsOver) }
            } catch {
                guard !Task.isCancelled else { return }
                // iOS cut the line while the app was away: the same number again costs nothing.
                if let leftAppAt, leftAppAt >= started {
                    self.leftAppAt = nil
                    continue
                }
                return end(stackID, error as? TopicSetError ?? .unavailable)
            }
        }
        guard !Task.isCancelled else { return }
        guard stored.runs[stackID] != nil else { return works[stackID] = nil }
        end(stackID, nil)
    }

    /// Deleted or changed since the run began: not sent and not counted.
    private func nextRequest(for stackID: UUID) -> CardFillRequest? {
        while let run = stored.runs[stackID] {
            let waiting = Set(words(of: stackID).map(\.id))
            let gone = Set(run.nextPart.filter { $0.isNew ? !waiting.contains($0.id) : !hasCard($0, stackID) }.map(\.id))
            guard !gone.isEmpty else { return run.nextRequest }
            // Another question. A card that was answered already today is not counted again.
            change(stackID) { run in
                run.items.removeAll { gone.contains($0.id) }
                run.requestID = UUID()
            }
            if stored.runs[stackID]?.items.isEmpty == true { stored.runs[stackID] = nil }
        }
        return nil
    }

    private func end(_ stackID: UUID, _ error: TopicSetError?) {
        works[stackID] = nil
        troubles[stackID] = error
        if error == nil { onReady(stackID) }
    }

    func appWasLeft() { if !works.isEmpty { leftAppAt = Date() } }

    /// What is on its way is dropped and not counted; what has come stays. The question keeps its number: when it was
    /// answered a moment before, going on brings the answer.
    func stop(_ stackID: UUID) { works.removeValue(forKey: stackID)?.cancel() }

    /// Consent was taken back.
    func stopAll() { works.keys.forEach(stop) }

    /// Only what has come is looked through; the rest is asked another time.
    func leaveOutWaiting(_ stackID: UUID) {
        stop(stackID)
        troubles[stackID] = nil
        change(stackID) { run in run.items.removeAll { $0.state == .waiting } }
        if stored.runs[stackID]?.items.isEmpty == true { stored.runs[stackID] = nil }
    }

    func finish(_ stackID: UUID) {
        stop(stackID)
        stored.runs[stackID] = nil
        troubles[stackID] = nil
    }
}

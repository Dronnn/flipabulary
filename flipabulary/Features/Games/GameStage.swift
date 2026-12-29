import SwiftUI

struct GameLaunch: Identifiable {
    let id = UUID()
    let kind: GameKind
    let hall: GameHall
}

struct GameEnd {
    enum Mark { case right, wrong, helped }

    struct Line: Identifiable {
        let word: PracticeWord
        let mark: Mark
        var id: UUID { word.id }
    }

    let result: GameResult
    /// Before this game.
    let record: GameResult?
    let isRecord: Bool
    /// Three stars for the first time in this size.
    let isFirstTriumph: Bool
    let isVeryFirst: Bool
    let detail: String
    let note: String?
    let lines: [Line]
    let hasOnlyMistakes: Bool

    @MainActor static func mistakes(_ count: Int) -> String { count == 0 ? L10n.inLine("No mistakes") : L10n.format("%lld mistakes", count) }
}

/// Everything the eight games have in common: rounds, time, pause, tones, the end.
@MainActor
@Observable
final class GameStage {
    enum Phase { case start, playing, result }
    enum Cover { case pause, end }

    let kind: GameKind
    let hall: GameHall
    let app: AppEnvironment
    private(set) var phase = Phase.start
    private(set) var round: GameRound?
    private(set) var roundID = UUID()
    /// 3, 2, 1 before a game with a clock.
    private(set) var count: Int?
    private(set) var cover: Cover?
    private(set) var isPaused = false
    /// VoiceOver plays without a clock.
    private(set) var isCalm = false
    private(set) var end: GameEnd?
    var size: Int
    var showsPurchase = false
    private(set) var isPreparing = false

    @ObservationIgnored private var clock = GameClock()
    @ObservationIgnored private var hasActed = false
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    @ObservationIgnored private let sounds = GameSounds()
    @ObservationIgnored private var lastWords: Set<UUID> = []

    init(launch: GameLaunch, app: AppEnvironment) {
        kind = launch.kind
        hall = launch.hall
        self.app = app
        size = launch.hall.size(of: launch.kind)
    }

    var palette: GamePalette { kind.palette }
    var hasSound: Bool { app.preferences.preferences.gamesHaveSound }
    var isRunning: Bool { phase == .playing && !isPaused }

    // MARK: Beginning

    /// - Parameter sameWords: the words of the last round once more.
    func start(sameWords: Bool = false) async {
        guard !isPreparing else { return }
        isPreparing = true
        defer { isPreparing = false }
        if kind != .memory, await !app.services.practiceAccess.canStart() {
            showsPurchase = true
            return
        }
        await hall.ready()
        size = hall.size(of: kind)
        let only = sameWords && kind.canRepeatWords ? lastWords : nil
        var made = await hall.round(of: kind, size: size, only: only)
        // A word was changed or deleted meanwhile.
        if made == nil, only != nil { made = await hall.round(of: kind, size: size) }
        guard let made else { return }
        sounds.prepare()
        stopTasks()
        lastWords = made.wordIDs
        app.services.games.seen[kind] = made.wordIDs
        (round, roundID, end, cover) = (made, UUID(), nil, nil)
        (hasActed, isCalm) = (false, UIAccessibility.isVoiceOverRunning)
        clock = GameClock()
        isPaused = kind.hasClock && !isCalm
        withAnimation(.easeInOut(duration: 0.25)) { phase = .playing }
        if isPaused { countDown() } else { clock.start(at: .now) }
    }

    private func countDown() {
        let id = roundID
        count = 3
        tasks.append(Task {
            while let now = count, !Task.isCancelled, id == roundID {
                play(now == 1 ? .go : .tick)
                AccessibilityNotification.Announcement(String(now)).post()
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled, id == roundID, count == now else { return }
                withAnimation(.gameMove) { count = now > 1 ? now - 1 : nil }
            }
            if count == nil, id == roundID, cover == nil { goOn() }
        })
    }

    func skipCount() {
        guard count != nil else { return }
        withAnimation(.gameFade) { count = nil }
        goOn()
    }

    private func goOn() {
        guard phase == .playing, count == nil else { return }
        clock.start(at: .now)
        isPaused = false
    }

    // MARK: Time

    /// Seconds of this round without the pauses.
    var elapsed: TimeInterval { clock.elapsed(at: .now) }
    func elapsed(at date: Date) -> TimeInterval { clock.elapsed(at: date) }

    func wait(_ seconds: TimeInterval) async {
        let target = elapsed + seconds
        while !Task.isCancelled, elapsed < target {
            try? await Task.sleep(for: .seconds(isPaused ? 0.05 : max(0.001, min(0.25, target - elapsed))))
        }
    }

    /// Later in this round; a pause makes it wait, a new round forgets it.
    func after(_ seconds: TimeInterval, _ action: @escaping @MainActor () -> Void) {
        let id = roundID
        tasks.append(Task {
            await wait(seconds)
            guard !Task.isCancelled, id == roundID, phase == .playing else { return }
            action()
        })
    }

    private func stopTasks() {
        tasks.forEach { $0.cancel() }
        tasks = []
        count = nil
    }

    // MARK: Pause and close

    func pause() {
        guard phase == .playing, cover == nil else { return }
        stand(under: .pause)
    }

    private func stand(under cover: Cover) {
        clock.stop(at: .now)
        isPaused = true
        count = nil
        withAnimation(.gameFade) { self.cover = cover }
    }

    func resume() {
        withAnimation(.gameFade) { cover = nil }
        if kind.hasClock, !isCalm { countDown() } else { goOn() }
    }

    /// True when the game can be left at once.
    func close() -> Bool {
        guard phase == .playing, hasActed, cover != .end else {
            leave()
            return true
        }
        if cover == nil { stand(under: .end) } else { withAnimation(.gameFade) { cover = .end } }
        return false
    }

    func leave() {
        stopTasks()
        clock.stop(at: .now)
        isPaused = true
    }

    /// Back to the page before the game, for other words.
    func showStart() {
        leave()
        (round, end, cover) = (nil, nil, nil)
        withAnimation(.easeInOut(duration: 0.25)) { phase = .start }
    }

    // MARK: Feeling

    /// The first thing that is done in a game uses the free day.
    func act() {
        guard !hasActed else { return }
        hasActed = true
        if kind != .memory { app.services.practiceAccess.practiceBegan() }
    }

    func play(_ tone: GameSounds.Tone) {
        if hasSound { sounds.play(tone) }
    }

    func right(_ inARow: Int = 1) {
        play(.right(inARow))
        app.haptics.impact(.light, intensity: 0.8)
    }

    func wrong() {
        play(.wrong)
        app.haptics.impact(.rigid, intensity: 0.45)
        Task {
            try? await Task.sleep(for: .milliseconds(90))
            app.haptics.impact(.rigid, intensity: 0.35)
        }
    }

    func stamp() {
        play(.stamp)
        app.haptics.impact(.medium)
    }

    func touch() { app.haptics.selection() }

    /// The learner's own recording, where there is one.
    func say(_ id: UUID) {
        guard hasSound, let recording = app.library.card(id: id)?.recording else { return }
        Task { await app.services.sound.playUnasked(recording, owner: id) }
    }

    func hasRecording(_ id: UUID) -> Bool { app.library.card(id: id)?.recording != nil }

    func announce(_ text: String) { AccessibilityNotification.Announcement(text).post() }

    // MARK: End

    /// - Parameter lines: words in the order they are shown; those with mistakes come first by themselves.
    func finish(
        size: Int, value: Double, extra: Double = 0, stars: Int, isAided: Bool = false, detail: String, note: String? = nil,
        answers: [GameAnswer], lines: [(id: UUID, mark: GameEnd.Mark)], onlyMistakes: Bool = false
    ) {
        guard phase == .playing else { return }
        let store = app.services.games
        let result = GameResult(kind: kind, size: size, date: .now, value: value, extra: extra, stars: stars, isAided: isAided || isCalm)
        let record = store.record(of: kind, size: size)
        var seen = Set<UUID>()
        let known = lines.filter { seen.insert($0.id).inserted }.compactMap { line in hall.words?.word(line.id).map { GameEnd.Line(word: $0, mark: line.mark) } }
        let mistakes = known.filter { $0.mark != .right }
        end = GameEnd(
            result: result, record: record,
            isRecord: !result.isAided && record.map { result.isBetter(than: $0) } == true,
            isFirstTriumph: stars == 3 && !store.results(of: kind).contains { $0.stars == 3 && $0.size == size },
            isVeryFirst: store.results(of: kind).isEmpty,
            detail: detail, note: note,
            lines: onlyMistakes && !mistakes.isEmpty ? mistakes : mistakes + known.filter { $0.mark == .right },
            hasOnlyMistakes: onlyMistakes && !mistakes.isEmpty
        )
        store.add(result, answers: answers)
        leave()
        withAnimation(.spring(response: 0.45, dampingFraction: 0.86)) { phase = .result }
    }
}

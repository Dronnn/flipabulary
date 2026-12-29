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
    /// As they were at the beginning: a word deleted or changed in another window does not change a running game.
    private(set) var words: GameWords?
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
    @ObservationIgnored private var preparation: Task<Void, Never>?
    /// Closed, or not begun: nothing of this round counts any more.
    @ObservationIgnored private var isLeft = true
    @ObservationIgnored private var tasks: [UUID: Task<Void, Never>] = [:]
    /// Only the newest 3, 2, 1 goes on.
    @ObservationIgnored private var counting = 0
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
    func start(sameWords: Bool = false) {
        guard !isPreparing else { return }
        isPreparing = true
        preparation = Task {
            await prepare(sameWords: sameWords)
            isPreparing = false
        }
    }

    /// Waits for the words of the round that begins.
    func ready() async { await preparation?.value }

    /// The game can be closed at any moment meanwhile; then it does not begin.
    private func prepare(sameWords: Bool) async {
        if kind != .memory, await !app.services.practiceAccess.canStart() {
            guard !Task.isCancelled else { return }
            showsPurchase = true
            return
        }
        await hall.ready()
        guard !Task.isCancelled else { return }
        size = hall.size(of: kind)
        let only = sameWords && kind.canRepeatWords ? lastWords : nil
        var words = hall.words
        var made = await hall.round(of: kind, size: size, only: only)
        // A word was changed or deleted meanwhile.
        if made == nil, only != nil {
            words = hall.words
            made = await hall.round(of: kind, size: size)
        }
        guard !Task.isCancelled else { return }
        guard let made else {
            hall.reload()
            return app.router.showToast("The words have changed. Please try again.")
        }
        if hasSound, app.sound.activity == .idle { sounds.prepare() }
        stopTasks()
        lastWords = made.wordIDs
        self.words = words
        app.services.games.seen[kind] = made.wordIDs
        (round, roundID, end, cover) = (made, UUID(), nil, nil)
        (hasActed, isLeft, isCalm) = (false, false, UIAccessibility.isVoiceOverRunning)
        clock = GameClock()
        isPaused = kind.hasClock && !isCalm
        withAnimation(.easeInOut(duration: 0.25)) { phase = .playing }
        if isPaused { countDown() } else { clock.start(at: .now) }
        // The app was left while the words were being prepared.
        if UIApplication.shared.applicationState == .background { pause() }
    }

    private func countDown() {
        counting += 1
        let mine = counting
        count = 3
        keep { [self] in
            while let now = count, !Task.isCancelled, mine == counting {
                play(now == 1 ? .go : .tick)
                AccessibilityNotification.Announcement(String(now)).post()
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled, mine == counting, count == now else { return }
                withAnimation(.gameMove) { count = now > 1 ? now - 1 : nil }
            }
            if count == nil, mine == counting, cover == nil { goOn() }
        }
    }

    /// Ends with the round.
    private func keep(_ work: @escaping @MainActor () async -> Void) {
        let id = UUID()
        tasks[id] = Task {
            await work()
            tasks[id] = nil
        }
    }

    func skipCount() {
        guard count != nil else { return }
        counting += 1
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
        keep { [self] in
            await wait(seconds)
            // The pause can begin at the very end of the waiting.
            while isPaused, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(50)) }
            guard !Task.isCancelled, id == roundID, phase == .playing else { return }
            action()
        }
    }

    private func stopTasks() {
        tasks.values.forEach { $0.cancel() }
        tasks = [:]
        counting += 1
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
        counting += 1
        count = nil
        app.sound.stopPlaying()
        withAnimation(.gameFade) { self.cover = cover }
    }

    func resume() {
        withAnimation(.gameFade) { cover = nil }
        if kind.hasClock, !isCalm { countDown() } else { goOn() }
    }

    /// True when the game can be left at once.
    func close() -> Bool {
        guard phase == .playing, hasActed, cover != .end else {
            app.sound.stopPlaying()
            leave()
            return true
        }
        if cover == nil { stand(under: .end) } else { withAnimation(.gameFade) { cover = .end } }
        return false
    }

    func leave() {
        isLeft = true
        preparation?.cancel()
        stopTasks()
        clock.stop(at: .now)
        isPaused = true
    }

    // MARK: Feeling

    /// The first thing that is done in a game uses the free day.
    func act() {
        guard !hasActed else { return }
        hasActed = true
        if kind != .memory { app.services.practiceAccess.practiceBegan() }
    }

    func play(_ tone: GameSounds.Tone) {
        guard hasSound else { return }
        if case .recording = app.sound.activity { return }
        sounds.prepare()
        sounds.play(tone)
    }

    func right(_ inARow: Int = 1) {
        play(.right(inARow))
        app.haptics.impact(.light, intensity: 0.8)
    }

    func wrong() {
        play(.wrong)
        app.haptics.impact(.rigid, intensity: 0.45)
        keep { [self] in
            try? await Task.sleep(for: .milliseconds(90))
            if !Task.isCancelled { app.haptics.impact(.rigid, intensity: 0.35) }
        }
    }

    func stamp() {
        play(.stamp)
        app.haptics.impact(.medium)
    }

    func touch() { app.haptics.selection() }

    /// The learner's own recording; the voice of the phone only when it may speak by itself.
    func say(_ id: UUID) {
        guard hasSound, let word = spoken(id) else { return }
        Task { await app.voice.playUnasked(word, recordings: true) }
    }

    /// What a tap on the speaker can play at once; in a game nothing is asked.
    func heard(_ id: UUID) -> HeardWord? {
        guard let word = spoken(id) else { return nil }
        switch app.voice.source(of: word) {
        case .recording, .speech: return word
        case .needsLanguage, .noVoice, .silent, .nothing: return nil
        }
    }

    /// What stands on the board is heard, also when the card was changed in another window meanwhile.
    private func spoken(_ id: UUID) -> HeardWord? {
        guard let card = app.library.card(id: id) else { return nil }
        var heard = app.heard(card)
        if let shown = words?.word(id)?.word, shown != PracticeWord(card)?.word { (heard.word, heard.recording) = (shown, nil) }
        return heard
    }

    func announce(_ text: String) { AccessibilityNotification.Announcement(text).post() }

    // MARK: End

    /// - Parameter lines: words in the order they are shown; those with mistakes come first by themselves.
    func finish(
        size: Int, value: Double, extra: Double = 0, stars: Int, isAided: Bool = false, detail: String, note: String? = nil,
        answers: [GameAnswer], lines: [(id: UUID, mark: GameEnd.Mark)], onlyMistakes: Bool = false
    ) {
        guard phase == .playing, !isLeft else { return }
        let store = app.services.games
        let result = GameResult(kind: kind, size: size, date: .now, value: value, extra: extra, stars: stars, isAided: isAided || isCalm && kind.hasClock)
        let record = store.record(of: kind, size: size)
        var seen = Set<UUID>()
        let known = lines.filter { seen.insert($0.id).inserted }.compactMap { line in words?.word(line.id).map { GameEnd.Line(word: $0, mark: line.mark) } }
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
        // Games whose words come one by one tell only now which they were.
        if lastWords.isEmpty { store.seen[kind] = Set(answers.map(\.wordID)) }
        leave()
        withAnimation(.spring(response: 0.45, dampingFraction: 0.86)) { phase = .result }
    }
}

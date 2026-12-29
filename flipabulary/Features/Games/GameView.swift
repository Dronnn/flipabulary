import SwiftUI

/// One game from its start page to the result, in one cover.
struct GameView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var stage: GameStage
    @State private var rules: Rules?
    @State private var startsAfterRules = false

    private struct Rules: Identifiable {
        let isFirst: Bool
        var id: Bool { isFirst }
    }

    init(launch: GameLaunch, app: AppEnvironment) { _stage = State(initialValue: GameStage(launch: launch, app: app)) }

    var body: some View {
        ZStack {
            stage.palette.ground.ignoresSafeArea()
            switch stage.phase {
            case .start:
                GameStartView(stage: stage, onRules: { rules = Rules(isFirst: false) }, onStart: start, onClose: close)
                    .transition(.opacity)
            case .playing:
                if stage.count == nil || stage.cover != nil || !isFirstCount { board.id(stage.roundID) }
            case .result:
                if let end = stage.end {
                    GameResultView(stage: stage, end: end, onClose: close)
                        .id(stage.roundID)
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            if stage.phase == .playing {
                if let count = stage.count { GameCount(count: count, palette: stage.palette, onSkip: stage.skipCount).transition(.opacity) }
                if let cover = stage.cover {
                    GameCover(kind: stage.kind, cover: cover, onGoOn: stage.resume, onRules: { rules = Rules(isFirst: false) }, onEnd: close)
                        .transition(.opacity)
                }
            }
        }
        .statusBarHidden(false)
        .onChange(of: scenePhase) { _, phase in if phase != .active { stage.pause() } }
        .onChange(of: stage.count == nil && stage.phase == .playing) { _, isOn in if isOn { hasBegun = stage.roundID } }
        .onDisappear { stage.leave() }
        .task { if DebugLaunch.has("-DebugGameStart"), stage.phase == .start { begin() } }
        .sheet(item: $rules, onDismiss: {
            guard startsAfterRules else { return }
            startsAfterRules = false
            begin()
        }) { shown in
            GameRulesView(kind: stage.kind, button: shown.isFirst ? "Play" : "Got it", size: stage.kind == .odd ? stage.hall.questions : stage.hall.size(of: stage.kind)) {
                startsAfterRules = shown.isFirst
                rules = nil
            }
        }
        .fullScreenCover(isPresented: $stage.showsPurchase) {
            PracticePurchaseView(startsPractice: true) { begin() }
        }
    }

    @State private var hasBegun: UUID?
    /// The board is laid out after the first 3, 2, 1, so that it is seen; after a pause it is there already.
    private var isFirstCount: Bool { hasBegun != stage.roundID }

    /// The rules come by themselves before the first game of a kind.
    private func start() {
        guard !app.preferences.preferences.gameRulesSeen.contains(stage.kind) else { return begin() }
        app.preferences.preferences.gameRulesSeen.append(stage.kind)
        rules = Rules(isFirst: true)
    }

    private func begin() { stage.start() }

    private func close() {
        if stage.close() { app.router.game = nil }
    }

    @ViewBuilder
    private var board: some View {
        VStack(spacing: 0) {
            switch stage.round {
            case .memory(let game): MemoryBoard(stage: stage, game: game, onClose: close)
            case .search(let game): SearchBoard(stage: stage, game: game, onClose: close)
            case .sprint(let game): SprintBoard(stage: stage, game: game, onClose: close)
            case .pairs(let game): PairsBoard(stage: stage, game: game, onClose: close)
            case .guess(let game): GuessBoard(stage: stage, game: game, onClose: close)
            case .bingo(let game): BingoBoard(stage: stage, game: game, onClose: close)
            case .fall(let game): FallBoard(stage: stage, game: game, onClose: close)
            case .odd(let game): OddBoard(stage: stage, game: game, onClose: close)
            case nil: EmptyView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .accessibilityHidden(stage.cover != nil)
    }
}

// MARK: Parts of every board

struct GameIconButton: View {
    let icon: String
    let label: LocalizedStringKey
    let palette: GamePalette
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(palette.ink)
                .frame(width: 44, height: 44)
                .background(GamePalette.piece, in: Circle())
        }
        .buttonStyle(GamePressStyle())
        .accessibilityLabel(label)
    }
}

/// Close, the one number that matters, sound; below it how far the game is.
struct GameHead<Number: View, Caption: View>: View {
    let stage: GameStage
    var progress: Double?
    var isUrgent = false
    let onClose: () -> Void
    @ViewBuilder let number: Number
    @ViewBuilder let caption: Caption

    var body: some View {
        VStack(spacing: 8) {
            HStack(alignment: .top) {
                GameIconButton(icon: "xmark", label: "Close", palette: stage.palette, action: onClose)
                    .accessibilityIdentifier("game.close")
                VStack(spacing: 0) {
                    number
                        .font(AppFont.font(28, .bold, upTo: 34))
                        .foregroundStyle(AppColor.textPrimary)
                        .monospacedDigit()
                    caption
                        .font(AppFont.font(12, .medium, upTo: 17))
                        .foregroundStyle(stage.palette.text)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("game.number")
                let hasSound = stage.hasSound
                GameIconButton(icon: hasSound ? "speaker.wave.2" : "speaker.slash", label: hasSound ? "Sound is on" : "Sound is off", palette: stage.palette) {
                    stage.app.preferences.preferences.gamesHaveSound.toggle()
                }
                .accessibilityIdentifier("game.sound")
            }
            if let progress {
                GeometryReader { box in
                    Capsule().fill(GamePalette.piece)
                        .overlay(alignment: .leading) {
                            Capsule().fill(isUrgent ? AppColor.danger : stage.palette.ink).frame(width: max(0, box.size.width * min(1, progress)))
                        }
                }
                .frame(height: 6)
                .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 6)
        .frame(maxWidth: 600)
    }
}

/// One line under a board: what to do, or what has just happened.
struct GameHint: View {
    let text: String
    let palette: GamePalette

    var body: some View {
        Text(verbatim: text)
            .font(AppFont.font(14, .medium, upTo: 20))
            .foregroundStyle(palette.text)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.8)
            .contentTransition(.opacity)
            .animation(.gameFade, value: text)
            .frame(maxWidth: .infinity, minHeight: 40)
            .padding(.horizontal, 20)
            .accessibilityIdentifier("game.hint")
    }
}

struct GameButton: View {
    let title: LocalizedStringKey
    let palette: GamePalette
    var isFilled = true
    var isDangerous = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(AppFont.font(16, .bold))
                .foregroundStyle(isFilled ? GamePalette.onInk : isDangerous ? AppColor.danger : palette.ink)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(isFilled ? palette.ink : GamePalette.piece, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .pieceShadow(isFilled)
        }
        .buttonStyle(GamePressStyle())
    }
}

private struct GameCount: View {
    let count: Int
    let palette: GamePalette
    let onSkip: () -> Void

    var body: some View {
        ZStack {
            palette.tile.ignoresSafeArea()
            VStack(spacing: 40) {
                Text(verbatim: String(count))
                    .font(AppFont.font(96, .bold, upTo: 96))
                    .foregroundStyle(palette.ink)
                    .contentTransition(.numericText(countsDown: true))
                    .frame(width: 200, height: 200)
                    .background(GamePalette.piece, in: Circle())
                    .hop(count, to: 1.08)
                Text("Get ready")
                    .font(AppFont.font(17, .semibold))
                    .foregroundStyle(palette.text)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onSkip)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("game.count")
    }
}

/// The board is hidden while the game stands: nobody can think on without the clock.
private struct GameCover: View {
    let kind: GameKind
    let cover: GameStage.Cover
    let onGoOn: () -> Void
    let onRules: () -> Void
    let onEnd: () -> Void

    var body: some View {
        let isPause = cover == .pause
        ZStack {
            kind.palette.tile.ignoresSafeArea()
            VStack(spacing: 12) {
                Spacer()
                GamePicture(kind: kind)
                Text(isPause ? "Pause" : "End the game?")
                    .font(AppFont.font(28, .bold, relativeTo: .title))
                    .foregroundStyle(AppColor.textPrimary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 34)
                    .accessibilityAddTraits(.isHeader)
                Text(isPause ? "Everything waits for you." : "This game will not be kept. Your records and stars stay.")
                    .font(AppFont.font(15, .regular))
                    .foregroundStyle(AppColor.textPrimary)
                    .multilineTextAlignment(.center)
                    .padding(.bottom, 24)
                GameButton(title: isPause ? "Go on" : "Play on", palette: kind.palette, action: onGoOn).accessibilityIdentifier("game.goOn")
                if isPause {
                    GameButton(title: "How to play", palette: kind.palette, isFilled: false, action: onRules)
                }
                GameButton(title: "End the game", palette: kind.palette, isFilled: false, isDangerous: true, action: onEnd).accessibilityIdentifier("game.end")
                Spacer()
                Spacer()
            }
            .padding(.horizontal, 40)
            .frame(maxWidth: 480)
        }
    }
}

// MARK: Start

private struct GameStartView: View {
    let stage: GameStage
    let onRules: () -> Void
    let onStart: () -> Void
    let onClose: () -> Void
    @State private var choosesWords = false

    private var kind: GameKind { stage.kind }
    private var palette: GamePalette { stage.palette }

    var body: some View {
        GeometryReader { box in
            let isShort = box.size.height < 700
            ScrollView {
                VStack(spacing: 14) {
                    ZStack {
                        UnevenRoundedRectangle(bottomLeadingRadius: 44, bottomTrailingRadius: 44, style: .continuous)
                            .fill(palette.tile)
                            .ignoresSafeArea(edges: .top)
                            .padding(.top, -400)
                        GamePicture(kind: kind, height: isShort ? 88 : 130, moves: true)
                            .padding(.top, 58)
                            .padding(.bottom, 34)
                    }
                    .frame(height: isShort ? 180 : 270)
                    VStack(spacing: 6) {
                        Text(LocalizedStringKey(kind.title))
                            .font(AppFont.font(30, .bold, relativeTo: .title))
                            .foregroundStyle(AppColor.textPrimary)
                            .accessibilityAddTraits(.isHeader)
                        Group {
                            Text(LocalizedStringKey(kind.rule))
                            if kind.hasClock, UIAccessibility.isVoiceOverRunning {
                                Text("With VoiceOver there is no clock: answer in peace. Such a game sets no record.")
                            }
                        }
                        .font(AppFont.font(15, .regular))
                        .foregroundStyle(AppColor.textPrimary.opacity(0.85))
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    .padding(.top, 6)
                    if !kind.sizes.isEmpty { sizes.padding(.horizontal, 20) }
                    facts.padding(.horizontal, 20)
                    if kind == .search, stage.hall.unfitForSearch > 0 {
                        Text(verbatim: L10n.format("%lld words are left out: phrases, long words and joined writing do not go into the grid.", stage.hall.unfitForSearch))
                            .font(AppFont.font(12.5, .regular))
                            .foregroundStyle(palette.text)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                    }
                }
                .frame(maxWidth: 600)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
            .overlay(alignment: .top) {
                HStack {
                    GameIconButton(icon: "xmark", label: "Close", palette: palette, action: onClose).accessibilityIdentifier("game.close")
                    Spacer()
                    GameIconButton(icon: "questionmark", label: "How to play", palette: palette, action: onRules).accessibilityIdentifier("game.rules")
                }
                .padding(.horizontal, 20)
                .padding(.top, 6)
            }
            .safeAreaInset(edge: .bottom) { button }
            .onAppear { measure(box.size) }
            .onChange(of: box.size) { _, size in measure(size) }
        }
        .sheet(isPresented: $choosesWords) { NavigationStack { GameWordsView(hall: stage.hall) } }
    }

    @Environment(\.dynamicTypeSize) private var typeSize

    /// The board has the page without the head and the line under it.
    private func measure(_ size: CGSize) {
        stage.hall.room = GameRoom.of(size, isLarge: typeSize.isAccessibilitySize)
    }

    private var canPlay: Bool { stage.hall.canPlay(kind) }

    private var button: some View {
        VStack(spacing: 8) {
            if stage.hall.sizes != nil, !canPlay {
                Text(verbatim: L10n.format("This game needs %lld different words.", kind.leastWords))
                    .font(AppFont.font(14, .medium))
                    .foregroundStyle(palette.text)
                    .multilineTextAlignment(.center)
                GameButton(title: "Choose other words", palette: palette) { choosesWords = true }
            } else {
                GameButton(title: "Play", palette: palette, action: onStart)
                    .opacity(canPlay ? 1 : 0.5)
                    .disabled(!canPlay || stage.isPreparing)
                    .accessibilityIdentifier("game.start")
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: 600)
        .frame(maxWidth: .infinity)
        .background(palette.ground)
    }

    private var sizes: some View {
        let chosen = stage.hall.size(of: kind)
        return HStack(spacing: 0) {
            ForEach(kind.sizes, id: \.self) { size in
                let isPossible = stage.hall.sizes?[kind]?.contains(size) ?? true
                Button {
                    stage.touch()
                    withAnimation(.gameMove) { stage.hall.setSize(size, of: kind) }
                } label: {
                    Text(verbatim: kind == .pairs ? kind.sizeText(size) : size.formatted())
                        .font(AppFont.font(15.5, .bold, upTo: 24))
                        .foregroundStyle(size == chosen ? GamePalette.onInk : AppColor.textPrimary.opacity(isPossible ? 1 : 0.45))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background { if size == chosen { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(palette.ink) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!isPossible)
                .accessibilityLabel(Text(verbatim: kind.sizeText(size)))
                .accessibilityAddTraits(size == chosen ? .isSelected : [])
            }
        }
        .padding(4)
        .background(GamePalette.piece, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var facts: some View {
        let size = stage.hall.size(of: kind)
        // Of games whose size comes by itself, the last one is shown.
        let shownSize = kind.sizes.isEmpty ? stage.app.services.games.results(of: kind).last?.size ?? 0 : size
        let record = stage.app.services.games.record(of: kind, size: shownSize)
        return VStack(spacing: 0) {
            Button { choosesWords = true } label: {
                HStack(spacing: 10) {
                    Image(systemName: "square.3.layers.3d").foregroundStyle(palette.ink).accessibilityHidden(true)
                    Text("Which words").font(AppFont.font(15.5, .medium)).foregroundStyle(AppColor.textPrimary)
                    Spacer(minLength: 6)
                    Text(verbatim: stage.hall.choiceText).font(AppFont.font(13, .medium)).foregroundStyle(AppColor.textSecondary)
                        .multilineTextAlignment(.trailing)
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(AppColor.textMuted)
                }
                .frame(minHeight: 50)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("game.words")
            Divider().overlay(AppColor.divider)
            VStack(alignment: .leading, spacing: 9) {
                ForEach(Array(kind.starRules(size: kind.sizes.isEmpty ? kind == .odd ? stage.hall.questions : shownSize : size, isCalm: UIAccessibility.isVoiceOverRunning).enumerated()), id: \.offset) { index, rule in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        GameStars(count: 3 - index, palette: palette)
                        Text(verbatim: rule).font(AppFont.font(13.5, .regular)).foregroundStyle(AppColor.textPrimary)
                        Spacer(minLength: 0)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.vertical, 12)
            if let record {
                Divider().overlay(AppColor.divider)
                HStack {
                    Text("Record").font(AppFont.font(15.5, .medium)).foregroundStyle(AppColor.textPrimary)
                    Spacer()
                    Text(verbatim: kind.text(of: record.value, size: record.size)).font(AppFont.font(14.5, .bold)).foregroundStyle(palette.ink)
                }
                .frame(minHeight: 48)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, 16)
        .background(GamePalette.piece, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

extension GameRoom {
    static func of(_ page: CGSize, isLarge: Bool) -> GameRoom {
        GameRoom(
            width: min(560, page.width) - 40, height: max(300, page.height - 150), isLarge: isLarge,
            scale: UIFontMetrics(forTextStyle: .body).scaledValue(for: 100) / 100
        )
    }
}

// MARK: Result

private struct CountingNumber: View, Animatable {
    let kind: GameKind
    var value: Double
    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View { Text(verbatim: kind.number(value)) }
}

private struct GameResultView: View {
    let stage: GameStage
    let end: GameEnd
    let onClose: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var stamped = 0
    @State private var value = 0.0
    @State private var showsRecord = false
    @State private var showsPapers = false
    @State private var opened: EditorTarget?

    private var kind: GameKind { stage.kind }
    private var palette: GamePalette { stage.palette }
    private var celebrates: Bool { end.isRecord || end.isFirstTriumph }

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                HStack(alignment: .bottom, spacing: 16) {
                    star(2, size: 58)
                    star(1, size: 74).padding(.bottom, 8)
                    star(3, size: 58)
                }
                .padding(.top, 26)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: L10n.format("%lld of %lld stars", end.result.stars, 3)))
                .accessibilityIdentifier("game.stars")
                CountingNumber(kind: kind, value: value)
                    .font(AppFont.font(60, .bold, upTo: 72))
                    .foregroundStyle(AppColor.textPrimary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(.bottom, -8)
                Text(verbatim: end.detail)
                    .font(AppFont.font(15, .medium))
                    .foregroundStyle(palette.text)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("game.detail")
                Text(verbatim: comparison)
                    .font(AppFont.font(13.5, .bold))
                    .foregroundStyle(palette.text)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
                    .background(palette.tile, in: Capsule())
                    .scaleEffect(showsRecord || reduceMotion ? 1 : 1.35)
                    .opacity(showsRecord ? 1 : 0)
                if end.result.stars < 3 {
                    Text(verbatim: L10n.format("For three stars: %@", kind.starRules(size: end.result.size, isCalm: stage.isCalm)[0]))
                        .font(AppFont.font(13, .regular))
                        .foregroundStyle(palette.text)
                        .multilineTextAlignment(.center)
                }
                words
                if let note = end.note {
                    Text(verbatim: note).font(AppFont.font(13, .medium)).foregroundStyle(palette.text).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background { if showsPapers { GameConfetti().ignoresSafeArea() } }
        .safeAreaInset(edge: .bottom) { buttons }
        .task { await celebrate() }
        .fullScreenCover(item: $opened) { target in
            CardEditorView(target: target, offersReview: false).showsToasts(at: .top).environment(stage.app)
        }
    }

    private func star(_ number: Int, size: CGFloat) -> some View {
        let isEarned = number <= end.result.stars, isThere = number <= stamped
        return ZStack {
            Circle().fill(GamePalette.piece.opacity(0.7))
                .overlay { Image(systemName: "star").font(.system(size: size * 0.42, weight: .medium)).foregroundStyle(palette.ink.opacity(0.3)) }
            if isEarned {
                Circle().fill(palette.ink).pieceShadow()
                    .overlay { Image(systemName: "star.fill").font(.system(size: size * 0.44, weight: .bold)).foregroundStyle(GamePalette.onInk) }
                    .scaleEffect(isThere || reduceMotion ? 1 : 1.9)
                    .opacity(isThere ? 1 : 0)
            }
        }
        .frame(width: size, height: size)
    }

    private var comparison: String {
        let text = { (result: GameResult) in kind.text(of: result.value, size: result.size) }
        if end.result.isAided {
            return stage.isCalm && stage.kind.hasClock ? L10n.text("Without the clock, no record") : L10n.text("With help, no record")
        }
        guard let record = end.record else { return end.isVeryFirst ? L10n.text("Your first result") : L10n.format("First result: %@", kind.sizeText(end.result.size)) }
        if end.isRecord { return record.looks(like: end.result) ? L10n.text("New record!") : L10n.format("New record! Before: %@", text(record)) }
        return record.looks(like: end.result) ? L10n.text("The same as your record") : L10n.format("Your record: %@", text(record))
    }

    @ViewBuilder
    private var words: some View {
        if !end.lines.isEmpty {
            Text(end.hasOnlyMistakes ? "Mistakes" : "Words of this game")
                .font(AppFont.font(13, .semibold))
                .foregroundStyle(AppColor.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)
            VStack(spacing: 0) {
                ForEach(Array(end.lines.enumerated()), id: \.element.id) { index, line in
                    if index > 0 { Divider().overlay(AppColor.divider).padding(.leading, 44) }
                    Button { opened = .edit(line.id) } label: { row(line) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("game.word")
                }
            }
            .background(GamePalette.piece, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private func row(_ line: GameEnd.Line) -> some View {
        let sign: (name: String, color: Color, label: LocalizedStringKey) = switch line.mark {
        case .right: ("checkmark", palette.ink, "Right")
        case .wrong: ("xmark", AppColor.danger, "Mistake")
        case .helped: ("questionmark", palette.ink, "With help")
        }
        return HStack(spacing: 12) {
            SignBadge(sign: sign.name, color: sign.color, size: 20)
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 10))
            layout {
                Text(verbatim: line.word.word).font(AppFont.font(15.5, .bold)).foregroundStyle(AppColor.textPrimary)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                Text(verbatim: line.word.translation).font(AppFont.font(14, .regular)).foregroundStyle(AppColor.textSecondary)
                    .multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .trailing)
            }
            if typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(AppColor.textMuted)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 48)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(Text(sign.label))
    }

    private var buttons: some View {
        VStack(spacing: 8) {
            if kind.canRepeatWords {
                GameButton(title: "Other words", palette: palette, isFilled: false) { again(sameWords: false) }.accessibilityIdentifier("game.others")
            }
            GameButton(title: "Once more", palette: palette) { again(sameWords: true) }.accessibilityIdentifier("game.again")
            Button(action: onClose) {
                Text("Done").font(AppFont.font(15, .semibold)).foregroundStyle(palette.text)
                    .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("game.done")
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .frame(maxWidth: 600)
        .frame(maxWidth: .infinity)
        .background(palette.ground)
    }

    private func again(sameWords: Bool) { stage.start(sameWords: sameWords) }

    private func celebrate() async {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.6)) { value = end.result.value }
        try? await Task.sleep(for: .milliseconds(reduceMotion ? 0 : 260))
        for number in 1...max(1, end.result.stars) {
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.18, dampingFraction: 0.7)) { stamped = number }
            if number < end.result.stars || !celebrates { stage.app.haptics.impact(.light) }
            stage.play(.stamp)
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 60 : 210))
        }
        guard !Task.isCancelled else { return }
        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.22, dampingFraction: 0.65)) { showsRecord = true }
        if celebrates {
            stage.app.haptics.impact(.medium)
            stage.play(.win)
            showsPapers = !reduceMotion
        }
    }
}

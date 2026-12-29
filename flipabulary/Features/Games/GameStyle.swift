import SwiftUI

/// The colours of one game.
struct GamePalette {
    /// The tile in the list and the head of the start page.
    let tile: Color
    /// Filled buttons, signs and larger text.
    let ink: Color
    /// Small text on the tile.
    let text: Color
    /// Behind the board.
    let ground: Color

    static let piece = Color(light: "#FFFFFF", dark: "#38322B")
    static let onInk = Color(light: "#FFFFFF", dark: "#1E1B17")
    /// A piece that is done.
    static let donePiece = Color(light: "#FFFFFF", dark: "#38322B").opacity(0.5)
    static let petal = Color(light: "#E7B94E", dark: "#E0B24C")
    static let petalEdge = Color(light: "#C08A1E", dark: "#8A6412")
    /// Paper for a record.
    static let papers: [Color] = GameKind.allCases.map(\.palette.tile) + [Color(light: "#B2583A", dark: "#F6C9B3"), Color(light: "#E7B94E", dark: "#E0B24C")]

    fileprivate init(_ tile: (String, String), ink: (String, String), text: String, ground: (String, String)) {
        self.tile = Color(light: tile.0, dark: tile.1)
        self.ink = Color(light: ink.0, dark: ink.1)
        self.text = Color(light: text, dark: ink.1)
        self.ground = Color(light: ground.0, dark: ground.1)
    }
}

extension GameKind {
    var palette: GamePalette {
        switch self {
        case .memory: GamePalette(("#DCCBF2", "#4B3B68"), ink: ("#6B52A3", "#DCCBF2"), text: "#624B90", ground: ("#F1E9FB", "#2A242D"))
        case .search: GamePalette(("#CDE9D6", "#30523C"), ink: ("#3D7A57", "#CDE9D6"), text: "#3A6C4E", ground: ("#EAF6EE", "#232A21"))
        case .sprint: GamePalette(("#F6C9B3", "#743E2B"), ink: ("#B2583A", "#F6C9B3"), text: "#86462F", ground: ("#FCEBE2", "#36251D"))
        case .pairs: GamePalette(("#A9D5F0", "#264A61"), ink: ("#2C6C96", "#A9D5F0"), text: "#2C5A78", ground: ("#E1F0FA", "#20282B"))
        case .guess: GamePalette(("#F3DC9F", "#5D4514"), ink: ("#8A6412", "#F3DC9F"), text: "#7B5913", ground: ("#FBF2DA", "#2F2716"))
        case .bingo: GamePalette(("#F4C7D0", "#6E3341"), ink: ("#A8455F", "#F4C7D0"), text: "#8E3D50", ground: ("#FCEAEE", "#342223"))
        case .fall: GamePalette(("#C9D3F5", "#38406B"), ink: ("#4A5BA8", "#C9D3F5"), text: "#465497", ground: ("#EAEEFC", "#25252E"))
        case .odd: GamePalette(("#D6E0B9", "#434E26"), ink: ("#5E7330", "#D6E0B9"), text: "#54632B", ground: ("#F0F4E2", "#28291B"))
        }
    }

    var title: String {
        switch self {
        case .memory: "Memory"
        case .search: "Word search"
        case .sprint: "Sprint"
        case .pairs: "Pairs in time"
        case .guess: "Guess the word"
        case .bingo: "Bingo"
        case .fall: "Falling words"
        case .odd: "Odd one out"
        }
    }

    /// On its tile until there is a record.
    var teaser: String {
        switch self {
        case .memory: "Find the pairs"
        case .search: "Words among letters"
        case .sprint: "Right or wrong?"
        case .pairs: "Join them quickly"
        case .guess: "Letter by letter"
        case .bingo: "Four in a row"
        case .fall: "Catch the translation"
        case .odd: "Find the mistake"
        }
    }

    /// On its start page.
    var rule: String {
        switch self {
        case .memory: "Open two cards: a word and its translation."
        case .search: "Find the words by their translations and draw over the letters."
        case .sprint: "Is the translation right? You have 60 seconds. After five in a row every answer counts double."
        case .pairs: "Join the words with their translations. Every mistake adds two seconds."
        case .guess: "Guess the word by its translation. A wrong letter costs a petal."
        case .bingo: "A word is called: find its translation. Four in a row is a bingo!"
        case .fall: "Tap the translation before the word lands. You have three hearts."
        case .odd: "One of the four translations is wrong. Find it."
        }
    }

    /// What three, two and one star are given for.
    /// - Parameter isCalm: with VoiceOver, without the clock.
    func starRules(size: Int, isCalm: Bool = false) -> [String] {
        switch self {
        case .sprint where isCalm:
            return [L10n.format("%@ right", L10n.percent(0.9)), L10n.format("%@ right", L10n.percent(0.75)), L10n.text("All questions answered")]
        case .fall where isCalm:
            return [L10n.format("%@ right at the first try", L10n.percent(0.9)), L10n.format("%@ right at the first try", L10n.percent(0.6)), L10n.text("The game is played to its end")]
        case .pairs where isCalm:
            return [L10n.format("%lld mistakes at most", 1), L10n.format("%lld mistakes at most", 3), L10n.text("All pairs found")]
        case .memory:
            let limits = MemoryGame.limits(cards: size)
            func most(_ count: Int) -> String { count == 0 ? L10n.text("No mistakes") : L10n.format("%lld mistakes at most", count) }
            return [most(limits.three), most(limits.two), L10n.text("All pairs found")]
        case .search: return ["No help", "Help with one word", "All words found"].map(L10n.text)
        case .sprint:
            return [L10n.format("%lld points, %@ right", 25, L10n.percent(0.9)), L10n.format("%lld points, %@ right", 15, L10n.percent(0.75)), L10n.text("The minute is played")]
        case .pairs:
            let limits = PairsGame.limits(pairs: size)
            return [
                L10n.format("In %lld seconds, one mistake at most", Int(limits.three)), L10n.format("In %lld seconds", Int(limits.two)), L10n.text("All pairs found"),
            ]
        case .guess: return ["Three quarters of the petals kept", "Half of the petals kept", "All words played"].map(L10n.text)
        case .bingo: return [L10n.format("%lld words at the first try", 14), L10n.format("%lld words at the first try", 10), L10n.text("All words called")]
        case .fall: return [L10n.format("%lld words caught", 30), L10n.format("%lld words caught", 15), L10n.text("The game is played to its end")]
        case .odd:
            let limits = OddGame.limits(questions: size)
            return [L10n.format("%lld words at the first try", limits.three), L10n.format("%lld words at the first try", limits.two), L10n.text("All questions answered")]
        }
    }

    /// Where nothing was chosen yet.
    var usualSize: Int { self == .memory ? 12 : self == .odd ? 10 : sizes.first ?? 0 }

    /// The main number alone.
    func number(_ value: Double) -> String {
        switch self {
        case .search: Self.time(value)
        case .pairs: Self.tenths(value)
        default: Int(value).formatted(.number.locale(L10n.locale))
        }
    }

    /// The number with what it means, for the tile and the records.
    func text(of value: Double, size: Int) -> String {
        switch self {
        case .memory: L10n.format("%lld moves", Int(value))
        case .search, .pairs: number(value)
        case .sprint: L10n.format("%lld points", Int(value))
        case .guess: L10n.format("%lld of %lld", Int(value), size * GuessGame.petals)
        case .bingo, .odd: L10n.format("%lld of %lld", Int(value), size)
        case .fall: L10n.format("%lld words", Int(value))
        }
    }

    func sizeText(_ size: Int) -> String {
        switch self {
        case .memory: L10n.format("%lld cards", size)
        case .pairs: L10n.format("%lld pairs", size)
        case .search: L10n.format("Grid %lld x %lld", size / 10, size / 10)
        case .guess: L10n.format("%lld words", size)
        case .odd: L10n.format("%lld questions", size)
        default: ""
        }
    }

    static func time(_ seconds: Double) -> String { Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond)) }

    /// "0:19.4", with the comma where it is used.
    static func tenths(_ seconds: Double) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond(padMinuteToLength: 1, fractionalSecondsLength: 1)).locale(L10n.locale))
    }
}

// MARK: Pictures

/// Every game is shown by its own pieces.
struct GamePicture: View {
    let kind: GameKind
    var height: CGFloat = 70
    /// Moves once when it appears.
    var moves = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var done = false

    private var palette: GamePalette { kind.palette }

    var body: some View {
        drawing
            .frame(width: 130, height: 70)
            .scaleEffect(height / 70)
            .frame(width: 130 * height / 70, height: height)
            .environment(\.layoutDirection, .leftToRight)
            .accessibilityHidden(true)
            .onAppear {
                guard moves, !reduceMotion else { return done = true }
                withAnimation(.spring(response: 0.6, dampingFraction: 0.72).delay(0.25)) { done = true }
            }
    }

    @ViewBuilder
    private var drawing: some View {
        switch kind {
        case .memory:
            HStack(spacing: -6) {
                card(ink: true) { CardsSign(color: palette.tile, size: 24) }.rotationEffect(.degrees(-7))
                card(ink: false) { letters(L10n.text("cat"), 14) }.rotationEffect(.degrees(done ? 7 : -7)).offset(y: done ? 2 : -4)
            }
        case .search:
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(GamePalette.piece).pieceShadow()
                VStack(spacing: 5) {
                    Text(verbatim: "T O R M").foregroundStyle(AppColor.textMuted)
                    Text(verbatim: "W O R D").foregroundStyle(palette.ink)
                        .padding(.horizontal, 7)
                        .background(alignment: .leading) { Capsule().fill(palette.tile).scaleEffect(x: done ? 1 : 0.15, anchor: .leading) }
                    Text(verbatim: "A K I T").foregroundStyle(AppColor.textMuted)
                }
                .font(AppFont.font(11.5, .bold, upTo: 11.5))
            }
            .frame(width: 104, height: 68)
        case .sprint:
            HStack(spacing: 4) {
                VStack(alignment: .trailing, spacing: 7) {
                    ForEach([24, 18, 24], id: \.self) { Capsule().fill(palette.ink.opacity(0.45)).frame(width: $0, height: 3) }
                }
                .opacity(done ? 1 : 0)
                RoundedRectangle(cornerRadius: 12).fill(GamePalette.piece).pieceShadow()
                    .overlay { letters("?", 26, palette.ink) }
                    .frame(width: 60, height: 52)
                    .overlay(alignment: .bottomTrailing) { SignBadge(sign: "checkmark", color: palette.ink, size: 24).offset(x: 9, y: 8).scaleEffect(done ? 1 : 0.2) }
                    .rotationEffect(.degrees(7))
            }
            .offset(x: done ? -6 : 20)
        case .pairs:
            ZStack {
                PairLine(from: CGPoint(x: 44, y: 54), to: CGPoint(x: 86, y: 16))
                    .stroke(palette.ink.opacity(0.35), style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [1, 6]))
                PairLine(from: CGPoint(x: 44, y: 16), to: CGPoint(x: 86, y: 54)).trim(from: 0, to: done ? 1 : 0)
                    .stroke(palette.ink, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                ForEach(0..<4, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 8).fill(GamePalette.piece).pieceShadow()
                        .overlay { Capsule().fill([0, 3].contains(index) ? palette.ink : palette.tile).frame(width: 21, height: 5) }
                        .frame(width: 42, height: 24)
                        .position(x: index % 2 == 0 ? 25 : 105, y: index < 2 ? 16 : 54)
                }
            }
        case .guess:
            HStack(spacing: 4) {
                ForEach(Array("WO?DS".enumerated()), id: \.offset) { index, letter in
                    let isOpen = letter != "?"
                    RoundedRectangle(cornerRadius: 6).fill(isOpen ? GamePalette.piece : palette.tile)
                        .overlay { if !isOpen { RoundedRectangle(cornerRadius: 6).stroke(palette.ink, lineWidth: 2) } }
                        .overlay { letters(String(letter), 14, isOpen ? AppColor.textPrimary : palette.ink) }
                        .frame(width: 22, height: 30)
                        .pieceShadow(isOpen)
                        .offset(y: done ? 0 : index % 2 == 0 ? -14 : 14)
                }
            }
        case .bingo:
            RoundedRectangle(cornerRadius: 12).fill(GamePalette.piece).pieceShadow()
                .overlay {
                    VStack(spacing: 4) {
                        ForEach(0..<4, id: \.self) { row in
                            HStack(spacing: 4) {
                                ForEach(0..<4, id: \.self) { column in
                                    RoundedRectangle(cornerRadius: row == column ? 7 : 4)
                                        .fill(row == column && done ? palette.ink : palette.tile.opacity(0.55))
                                        .frame(width: 13, height: 13)
                                }
                            }
                        }
                    }
                }
                .frame(width: 72, height: 72)
        case .fall:
            VStack(spacing: 8) {
                VStack(spacing: 2) {
                    HStack(alignment: .bottom, spacing: 4) {
                        ForEach([12, 17, 12], id: \.self) { Capsule().fill(palette.ink.opacity(0.4)).frame(width: 2.5, height: $0) }
                    }
                    RoundedRectangle(cornerRadius: 8).fill(GamePalette.piece).pieceShadow()
                        .overlay { letters(L10n.text("house"), 13) }
                        .frame(width: 58, height: 28)
                        .rotationEffect(.degrees(-4))
                }
                .offset(y: done ? 0 : -30)
                HStack(spacing: 6) {
                    ForEach(0..<3, id: \.self) { RoundedRectangle(cornerRadius: 5).fill($0 == 1 ? palette.ink : GamePalette.piece).frame(width: 36, height: 14) }
                }
            }
        case .odd:
            ZStack {
                ForEach(0..<4, id: \.self) { index in
                    let isOdd = index == 3
                    RoundedRectangle(cornerRadius: 9).fill(isOdd ? palette.ink : GamePalette.piece).pieceShadow()
                        .overlay { Capsule().fill(isOdd ? palette.tile : palette.tile).frame(width: 22, height: 5) }
                        .frame(width: 44, height: 28)
                        .rotationEffect(.degrees(isOdd && done ? 13 : 0))
                        .position(x: index % 2 == 0 ? 39 : isOdd && done ? 95 : 91, y: index < 2 ? 17 : isOdd && done ? 55 : 53)
                }
            }
        }
    }

    private func card(ink: Bool, @ViewBuilder content: () -> some View) -> some View {
        RoundedRectangle(cornerRadius: 9).fill(ink ? palette.ink : GamePalette.piece).pieceShadow()
            .overlay(content: content)
            .frame(width: 48, height: 63)
    }

    private func letters(_ text: String, _ size: CGFloat, _ color: Color = AppColor.textPrimary) -> some View {
        Text(verbatim: text).font(AppFont.font(size, .bold, upTo: size)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.5).padding(.horizontal, 3)
    }
}

/// The two cards of the app's icon.
struct CardsSign: View {
    let color: Color
    var size: CGFloat = 32

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.2).stroke(color, lineWidth: size * 0.075)
                .frame(width: size * 0.6, height: size * 0.78)
                .offset(x: -size * 0.16, y: -size * 0.1)
                .frame(width: size, height: size)
                .mask {
                    Rectangle().overlay {
                        RoundedRectangle(cornerRadius: size * 0.22).frame(width: size * 0.7, height: size * 0.88)
                            .offset(x: size * 0.14, y: size * 0.12).blendMode(.destinationOut)
                    }
                    .compositingGroup()
                }
            RoundedRectangle(cornerRadius: size * 0.2).stroke(color, lineWidth: size * 0.075)
                .frame(width: size * 0.6, height: size * 0.78)
                .offset(x: size * 0.14, y: size * 0.12)
        }
        .frame(width: size, height: size)
    }
}

struct PairLine: Shape {
    var from: CGPoint
    var to: CGPoint

    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: from)
            let middle = (from.x + to.x) / 2
            path.addCurve(to: to, control1: CGPoint(x: middle, y: from.y), control2: CGPoint(x: middle, y: to.y))
        }
    }
}

/// A check or a cross in a circle, on the corner of a piece.
struct SignBadge: View {
    let sign: String
    let color: Color
    var size: CGFloat = 24

    var body: some View {
        Image(systemName: sign)
            .font(.system(size: size * 0.46, weight: .heavy))
            .foregroundStyle(GamePalette.onInk)
            .frame(width: size, height: size)
            .background(color, in: Circle())
            .accessibilityHidden(true)
    }

    static func right(_ size: CGFloat = 24) -> SignBadge { SignBadge(sign: "checkmark", color: AppColor.success, size: size) }
    static func wrong(_ size: CGFloat = 24) -> SignBadge { SignBadge(sign: "xmark", color: AppColor.danger, size: size) }
}

struct GameStars: View {
    let count: Int
    let palette: GamePalette
    var size: CGFloat = 13

    var body: some View {
        HStack(spacing: size * 0.35) {
            ForEach(1...3, id: \.self) { index in
                Image(systemName: index <= count ? "star.fill" : "star")
                    .font(.system(size: size, weight: .semibold))
                    .foregroundStyle(palette.ink.opacity(index <= count ? 1 : 0.55))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: L10n.format("%lld of %lld stars", count, 3)))
    }
}

// MARK: Movement

extension Animation {
    static let gameMove = Animation.spring(response: 0.35, dampingFraction: 0.8)
    static let gameFade = Animation.easeOut(duration: 0.18)
}

extension View {
    func pieceShadow(_ isRaised: Bool = true, lifted: Bool = false) -> some View {
        shadow(color: AppColor.shadow.opacity(isRaised ? lifted ? 0.26 : 0.16 : 0), radius: lifted ? 12 : 6, y: lifted ? 8 : 4)
    }

    /// A short jump, a little later for the next piece of a row.
    func hop(_ trigger: some Equatable, delay: Double = 0, to scale: CGFloat = 1.1) -> some View { modifier(Hop(trigger: trigger, delay: delay, scale: scale)) }

    /// Three times to and fro.
    func shake(_ count: Int) -> some View { modifier(Shake(count: count)) }

    /// Comes from below when the board is laid out.
    func dealt(_ index: Int, of count: Int) -> some View { modifier(Dealt(delay: Double(index) * min(0.03, 0.4 / Double(max(1, count))))) }
}

private struct Hop<Trigger: Equatable>: ViewModifier {
    let trigger: Trigger
    let delay: Double
    let scale: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: 1.0, trigger: trigger) { view, value in
            view.scaleEffect(value)
        } keyframes: { _ in
            LinearKeyframe(1.0, duration: max(0.001, delay))
            CubicKeyframe(reduceMotion ? 1.0 : scale, duration: 0.11)
            SpringKeyframe(1.0, duration: 0.3, spring: .bouncy)
        }
    }
}

private struct Shake: ViewModifier {
    let count: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.modifier(ShakeEffect(turns: reduceMotion ? 0 : CGFloat(count))).animation(.linear(duration: 0.28), value: count)
    }
}

private struct ShakeEffect: GeometryEffect {
    var turns: CGFloat
    var animatableData: CGFloat {
        get { turns }
        set { turns = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 6 * sin(turns * 3 * 2 * .pi), y: 0))
    }
}

private struct Dealt: ViewModifier {
    let delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isThere = false

    func body(content: Content) -> some View {
        content
            .opacity(isThere ? 1 : 0)
            .offset(y: isThere || reduceMotion ? 0 : 46)
            .scaleEffect(isThere || reduceMotion ? 1 : 0.9)
            .onAppear {
                withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .gameMove.delay(delay)) { isThere = true }
            }
    }
}

/// Every piece answers at once.
struct GamePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? 0.965 : 1)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

/// Small papers that fall once behind the result.
struct GameConfetti: View {
    private struct Paper {
        let x, delay, speed, sway, turn, size: Double
        let color: Int
    }

    @State private var papers: [Paper] = []
    @State private var start = Date()
    private static let length = 1.9

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: papers.isEmpty)) { context in
            let time = context.date.timeIntervalSince(start)
            Canvas { canvas, size in
                for paper in papers {
                    let own = (time - paper.delay) * paper.speed
                    guard own > 0, own < 1.2 else { continue }
                    var piece = canvas
                    piece.opacity = min(1, max(0, (1.1 - own) * 4))
                    piece.translateBy(x: paper.x * size.width + sin(own * 7 + paper.sway) * 16, y: -20 + own * own * size.height * 0.45 + own * size.height * 0.3)
                    piece.rotate(by: .radians(paper.turn + own * 6))
                    piece.scaleBy(x: 1, y: abs(cos(own * 9 + paper.sway)) * 0.7 + 0.3)
                    let box = CGRect(x: -paper.size / 2, y: -paper.size * 0.7, width: paper.size, height: paper.size * 1.4)
                    piece.fill(Path(roundedRect: box, cornerRadius: 2), with: .color(GamePalette.papers[paper.color]))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            start = .now
            papers = (0..<46).map { _ in
                Paper(
                    x: .random(in: 0...1), delay: .random(in: 0...0.4), speed: .random(in: 0.75...1.1), sway: .random(in: 0...6), turn: .random(in: 0...6),
                    size: .random(in: 7...11), color: .random(in: GamePalette.papers.indices)
                )
            }
        }
        .task {
            try? await Task.sleep(for: .seconds(Self.length))
            papers = []
        }
    }
}

extension AnyTransition {
    /// Comes out of a larger or smaller size; with reduced motion it only fades in.
    @MainActor static func pop(_ scale: CGFloat) -> AnyTransition {
        UIAccessibility.isReduceMotionEnabled ? .opacity : .scale(scale: scale).combined(with: .opacity)
    }
}

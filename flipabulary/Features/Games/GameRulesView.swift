import SwiftUI

extension GameKind {
    /// Three steps, each with its small moving picture.
    var steps: [String] {
        switch self {
        case .memory: ["Open two cards, one after the other.", "A word and its translation are a pair. It stays open.", "No pair? The cards close. Remember where they lie."]
        case .search: ["The translations are below the letters. Look for the words.", "Draw over the word: to the right, down or at an angle. Or tap its first and its last letter.", "Tap a translation to see where its word begins. Tap again for the direction."]
        case .sprint: ["Is this translation right? Tap a button or swipe the card: right for yes, left for no.", "Five right in a row, and every next answer gives two points.", "After a mistake the right translation is shown and the row begins anew."]
        case .pairs: ["Tap a word, then its translation. The other way round works too.", "A right pair is joined. Go on at once.", "A mistake adds two seconds to the clock."]
        case .guess: ["You see the translation. Tap the letters of the word.", "A wrong letter costs a petal. Every word has six.", "Too hard? A petal opens a letter. The last petal stays."]
        case .bingo: ["A word is called. Tap its translation before the ring is empty.", "Found in time, the tile gets a star.", "Four stars in a row, a column or a diagonal are a bingo. The game goes on to the last word."]
        case .fall: ["A word falls. Tap its translation.", "After every eight words you catch, it falls faster.", "On the ground it costs a heart. You have three."]
        case .odd: ["Four words with translations. One translation is wrong.", "Tap the card with the mistake.", "You have two tries. Then the right translation is shown."]
        }
    }

    /// What is counted, in a few words.
    var facts: [(String, String)] {
        switch self {
        case .memory: [("Move", "two open cards"), ("Mistake", "you saw the partner of the first card before, but opened another one"), ("Record", "fewest moves")]
        case .search: [("Time", "runs, but does not hurry you"), ("Hint", "one word with help costs a star, more words cost two"), ("Record", "only without help")]
        case .sprint: [("Points", "one, or two after five in a row"), ("Time", "60 seconds"), ("Record", "most points")]
        case .pairs: [("Time", "with 12 pairs, stands still between the two boards"), ("Mistake", "+2 seconds"), ("Record", "shortest time")]
        case .guess: [("Petals", "what is left counts"), ("Keys", "ours or the keyboard of the phone"), ("Record", "only without opened letters")]
        case .bingo: [("Time", "12 seconds, after eight words 8"), ("Mistake", "three wrong tiles lose the word"), ("Record", "most words at the first try")]
        case .fall: [("Hearts", "a missed word comes again: caught at once, it gives a heart back, one in a game"), ("Mistake", "the first lets the word drop lower, the second costs a heart"), ("Record", "most words")]
        case .odd: [("Time", "no clock"), ("Question", "6 to 10, as many as your words allow"), ("Record", "most at the first try")]
        }
    }
}

/// How a game is played. The same page before the first game, in the pause and in the help.
struct GameRulesView: View {
    let kind: GameKind
    var button: LocalizedStringKey = "Got it"
    /// Of the round that is open or chosen.
    var size: Int?
    let action: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let palette = kind.palette
        ScrollView {
            VStack(spacing: 10) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("How to play").font(AppFont.font(23, .bold, relativeTo: .title2)).foregroundStyle(AppColor.textPrimary).accessibilityAddTraits(.isHeader)
                        Text(LocalizedStringKey(kind.title)).font(AppFont.font(14.5, .semibold)).foregroundStyle(palette.text)
                    }
                    Spacer()
                    GameIconButton(icon: "xmark", label: "Close", palette: palette) { dismiss() }.accessibilityIdentifier("rules.close")
                }
                .padding(.bottom, 4)
                ForEach(Array(kind.steps.enumerated()), id: \.offset) { index, step in
                    let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 14))
                    layout {
                        RuleScene(kind: kind, step: index)
                            .frame(width: 132, height: 104)
                            .background(palette.ground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: "\(index + 1)").font(AppFont.font(15, .bold)).foregroundStyle(palette.ink)
                            Text(LocalizedStringKey(step)).font(AppFont.font(14.5, .medium)).foregroundStyle(AppColor.textPrimary).fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(10)
                    .background(GamePalette.piece, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .accessibilityElement(children: .combine)
                }
                if kind.hasClock, UIAccessibility.isVoiceOverRunning {
                    Text("With VoiceOver there is no clock: answer in peace. Such a game sets no record.")
                        .font(AppFont.font(14.5, .medium)).foregroundStyle(AppColor.textPrimary)
                }
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(kind.facts.map { ($0.0, L10n.text($0.1)) } + [("Three stars", kind.starRules(size: size ?? kind.usualSize, isCalm: UIAccessibility.isVoiceOverRunning)[0])], id: \.0) { fact in
                        AdaptiveRow(alignment: .firstTextBaseline, spacing: 10) {
                            Text(LocalizedStringKey(fact.0)).font(AppFont.font(13.5, .bold)).foregroundStyle(palette.ink)
                                .frame(width: typeSize.isAccessibilitySize ? nil : 104, alignment: .leading)
                            Text(verbatim: fact.1).font(AppFont.font(13.5, .medium)).foregroundStyle(AppColor.textPrimary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(GamePalette.piece, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            .padding(.horizontal, 20)
            .padding(.top, 22)
            .padding(.bottom, 12)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            GameButton(title: button, palette: palette, action: action)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
                .background(palette.ground)
                .accessibilityIdentifier("rules.play")
        }
        .background(palette.ground.ignoresSafeArea())
        .presentationDragIndicator(.hidden)
    }
}

/// The rules of all games, in the help.
struct GameHelpView: View {
    @State private var shown: GameKind?

    var body: some View {
        ScrollView {
            GroupedSurface {
                ForEach(Array(GameKind.allCases.enumerated()), id: \.element) { index, kind in
                    if index > 0 { SettingsDivider(inset: 76) }
                    Button { shown = kind } label: {
                        HStack(spacing: 14) {
                            GamePicture(kind: kind, height: 26).frame(width: 50, height: 46)
                                .background(kind.palette.tile, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(LocalizedStringKey(kind.title)).font(AppFont.font(15.5, .bold)).foregroundStyle(AppColor.textPrimary)
                                Text(LocalizedStringKey(kind.teaser)).font(AppFont.font(12.5, .regular)).foregroundStyle(AppColor.textSecondary)
                            }
                            .multilineTextAlignment(.leading)
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(AppColor.textMuted)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                        .accessibilityElement(children: .combine)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("help." + kind.rawValue)
                }
            }
            .padding(20)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .pageBackground()
        .navigationTitle("How to play")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $shown) { kind in GameRulesView(kind: kind) { shown = nil } }
    }
}

/// Goes to and fro between a beginning and an end, made of the pieces of the game.
private struct RuleScene: View {
    let kind: GameKind
    let step: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var on = false

    private var palette: GamePalette { kind.palette }

    var body: some View {
        scene
            .frame(width: 132, height: 104)
            .environment(\.layoutDirection, .leftToRight)
            .task(id: reduceMotion) {
                guard !reduceMotion else { return on = true }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(on ? 2000 : 800 + step * 250))
                    guard !Task.isCancelled else { return }
                    withAnimation(.easeInOut(duration: 0.45)) { on.toggle() }
                }
            }
    }

    @ViewBuilder
    private var scene: some View {
        switch kind {
        case .memory:
            HStack(spacing: 8) {
                let edge = step == 1 ? AppColor.success : AppColor.danger
                flip(L10n.text("cat"), isOpen: step == 0 ? on : step == 1 || on, edge: step > 0 && on ? edge : nil)
                flip(step == 2 ? L10n.text("house") : "🐈", isOpen: step == 1 ? on : step == 2 && on, edge: step > 0 && on ? edge : nil)
            }
        case .search:
            ZStack {
                if step == 1 {
                    Capsule().fill(palette.ink).frame(width: 104, height: 24).scaleEffect(x: on ? 1 : 0.23, anchor: .leading)
                }
                if step == 2 {
                    Circle().stroke(palette.ink, lineWidth: 2.5).frame(width: 25, height: 25).offset(x: -39).scaleEffect(on ? 1 : 1.7).opacity(on ? 1 : 0)
                }
                VStack(spacing: 5) {
                    ForEach(Array(["TRMO", "WORD", "AKIT"].enumerated()), id: \.offset) { row, letters in
                        HStack(spacing: 0) {
                            ForEach(Array(letters.enumerated()), id: \.offset) { _, letter in
                                text(String(letter), 13, row == 1 && step == 1 && on ? GamePalette.onInk : AppColor.textPrimary).frame(width: 26, height: 18)
                            }
                        }
                    }
                }
                if step == 0 {
                    Capsule().fill(palette.tile).frame(width: 48, height: 15).overlay { Capsule().fill(palette.ink).frame(width: 24, height: 4) }.offset(y: on ? 41 : 60)
                }
            }
            .offset(y: step == 0 ? -6 : 0)
        case .sprint:
            VStack(spacing: 7) {
                if step == 1 {
                    HStack(spacing: 4) { ForEach(0..<5, id: \.self) { Capsule().fill($0 < (on ? 5 : 2) ? palette.ink : GamePalette.piece).frame(width: 13, height: 5) } }
                    text(on ? "×2" : "+1", 17, GamePalette.onInk).frame(width: 50, height: 30).background(palette.ink, in: Capsule())
                } else {
                    slip(68, 56, edge: step == 2 && on ? AppColor.danger : nil) {
                        VStack(spacing: 5) {
                            Capsule().fill(palette.ink).frame(width: 34, height: 5)
                            Capsule().fill(step == 2 && on ? AppColor.success : palette.tile).frame(width: 26, height: 5)
                        }
                    }
                    .overlay(alignment: .topTrailing) { if step == 0 { SignBadge.right(22).opacity(on ? 1 : 0).offset(x: 6, y: -6) } }
                    .rotationEffect(.degrees(step == 0 && on ? 9 : 0))
                    .offset(x: step == 0 && on ? 18 : 0)
                }
            }
        case .pairs:
            ZStack {
                if step < 2 {
                    PairLine(from: CGPoint(x: 52, y: 32), to: CGPoint(x: 80, y: 72)).trim(from: 0, to: step == 1 && on ? 1 : 0).stroke(palette.ink, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                }
                ForEach(0..<4, id: \.self) { index in
                    let isOn = (index == 0 && (on || step == 1)) || (index == 3 && on), isWrong = step == 2 && on && index != 1 && index != 2
                    slip(42, 28, fill: isOn && step < 2 ? palette.ink : GamePalette.piece, edge: isWrong ? AppColor.danger : nil) {
                        Capsule().fill(isOn && step < 2 ? palette.tile : palette.ink.opacity(0.6)).frame(width: 20, height: 4)
                    }
                    .position(x: index % 2 == 0 ? 31 : 101, y: index < 2 ? 32 : 72)
                }
                if step == 2 {
                    text("+2", 13, GamePalette.onInk).padding(.horizontal, 9).padding(.vertical, 4).background(AppColor.danger, in: Capsule())
                        .opacity(on ? 1 : 0).position(x: 66, y: on ? 14 : 30)
                }
            }
        case .guess:
            VStack(spacing: 8) {
                if step > 0 { Flower(left: step == 1 ? on ? 5 : 6 : on ? 4 : 5, size: 56) } else { text("🐈", 22) }
                HStack(spacing: 4) {
                    ForEach(Array("CAT".enumerated()), id: \.offset) { index, letter in
                        let isOpen = step == 0 ? index == 0 || on && index == 1 : step == 2 && (index == 0 || on && index == 1)
                        RoundedRectangle(cornerRadius: 6).fill(isOpen ? GamePalette.piece : palette.tile).pieceShadow(isOpen)
                            .overlay { text(String(letter), 13).opacity(isOpen ? 1 : 0) }
                            .frame(width: 22, height: 27)
                    }
                }
            }
        case .bingo:
            VStack(spacing: 7) {
                if step == 0 {
                    HStack(spacing: 8) {
                        Circle().trim(from: 0, to: on ? 0.35 : 1).stroke(palette.ink, style: StrokeStyle(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(-90)).frame(width: 20, height: 20)
                        text(L10n.text("cat"), 13)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 6).background(GamePalette.piece, in: Capsule())
                }
                HStack(spacing: 4) {
                    ForEach(0..<4, id: \.self) { index in
                        let isStamped = step == 0 ? on && index == 2 : step == 1 ? index == 1 || on && index == 2 : true, isLine = step == 2 && on
                        RoundedRectangle(cornerRadius: 7).fill(isLine ? palette.ink : isStamped ? palette.tile : GamePalette.piece).pieceShadow(!isStamped)
                            .overlay { Image(systemName: "star.fill").font(.system(size: 12, weight: .bold)).foregroundStyle(isLine ? GamePalette.onInk : palette.ink).scaleEffect(isStamped ? 1 : 2).opacity(isStamped ? 1 : 0) }
                            .frame(width: 26, height: 26)
                    }
                }
                if step == 2 { text(L10n.text("BINGO!"), 15, palette.ink).scaleEffect(on ? 1 : 1.7).opacity(on ? 1 : 0).rotationEffect(.degrees(-6)) }
            }
        case .fall:
            ZStack {
                VStack(spacing: 0) {
                    Spacer()
                    Rectangle().fill(palette.tile).frame(height: 34).overlay {
                        HStack(spacing: 6) {
                            ForEach(0..<4, id: \.self) { index in RoundedRectangle(cornerRadius: 5).fill(step == 0 && on && index == 2 ? palette.ink : GamePalette.piece).frame(width: 24, height: 18) }
                        }
                    }
                }
                slip(54, 26, edge: step == 2 && on ? AppColor.danger : nil) { text(L10n.text("cat"), 12) }
                    .scaleEffect(step == 0 && on ? 0.4 : 1).opacity(step == 0 && on ? 0 : 1)
                    .position(x: step == 0 && on ? 92 : 58, y: step == 0 ? on ? 86 : 36 : on ? 56 : 14)
                if step == 1 { text(L10n.text("Faster!"), 11.5, GamePalette.onInk).padding(.horizontal, 9).padding(.vertical, 4).background(palette.ink, in: Capsule()).opacity(on ? 1 : 0).position(x: 66, y: 18) }
                if step == 2 {
                    HStack(spacing: 3) { ForEach(0..<3, id: \.self) { Image(systemName: on && $0 == 2 ? "heart" : "heart.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(AppColor.danger) } }
                        .position(x: 104, y: 14)
                }
            }
        case .odd:
            ZStack {
                ForEach(0..<4, id: \.self) { index in
                    let isOdd = index == 2 && on && step > 0
                    slip(50, 38, fill: isOdd && step == 1 ? palette.ink : GamePalette.piece, edge: isOdd && step == 2 ? AppColor.success : nil) {
                        VStack(spacing: 5) {
                            Capsule().fill(isOdd && step == 1 ? palette.tile : palette.ink).frame(width: 26, height: 4)
                            Capsule().fill(index == 2 && (on || step > 0) ? isOdd && step == 2 ? AppColor.success : AppColor.danger : palette.tile).frame(width: 20, height: 4)
                        }
                    }
                    .overlay(alignment: .topTrailing) { if isOdd { SignBadge.right(17).offset(x: 5, y: -5) } }
                    .scaleEffect(isOdd ? 1.06 : 1)
                    .position(x: index % 2 == 0 ? 38 : 94, y: index < 2 ? 30 : 74)
                }
            }
        }
    }

    private func flip(_ text: String, isOpen: Bool, edge: Color?) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9).fill(palette.ink).overlay { CardsSign(color: palette.tile, size: 20) }.opacity(isOpen ? 0 : 1)
            RoundedRectangle(cornerRadius: 9).fill(GamePalette.piece)
                .overlay { self.text(text, 13) }
                .overlay { if let edge { RoundedRectangle(cornerRadius: 9).stroke(edge, lineWidth: 2) } }
                .opacity(isOpen ? 1 : 0)
                .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
        }
        .frame(width: 42, height: 58)
        .pieceShadow()
        .rotation3DEffect(.degrees(isOpen ? 180 : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.4)
    }

    private func slip(_ width: CGFloat, _ height: CGFloat, fill: Color = GamePalette.piece, edge: Color? = nil, @ViewBuilder content: () -> some View) -> some View {
        RoundedRectangle(cornerRadius: 10).fill(fill).pieceShadow()
            .overlay(content: content)
            .overlay { if let edge { RoundedRectangle(cornerRadius: 10).stroke(edge, lineWidth: 2) } }
            .frame(width: width, height: height)
    }

    private func text(_ text: String, _ size: CGFloat, _ color: Color = AppColor.textPrimary) -> some View {
        Text(verbatim: text).font(AppFont.font(size, .bold, upTo: size)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.5)
    }
}

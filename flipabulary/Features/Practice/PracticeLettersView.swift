import SwiftUI

/// The word from letter tiles: a tap puts a letter in the first free place, dragging puts it anywhere.
/// Mixed-up letters: all of them already stand in the places, and two change theirs.
struct PracticeLettersView<Panel: View>: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.isPracticeCompact) private var isCompact
    let word: PracticeWord
    let isMixed: Bool
    let feedback: PracticeFeedback?
    let submit: PracticeSubmit
    @ViewBuilder var panel: Panel

    @State private var board: LetterBoard
    @State private var usedHint = false
    /// The first of two letters that change places.
    @State private var chosen: Int?
    @State private var dragged: (tile: Int, location: CGPoint)?
    /// Falls back by itself when the system takes the touch away.
    @GestureState private var isTouching = false
    @State private var frames: [Int: CGRect] = [:]

    private let space = "practice.letters"

    init(
        word: PracticeWord,
        isMixed: Bool,
        letters: PracticeLetters?,
        feedback: PracticeFeedback?,
        submit: @escaping PracticeSubmit,
        @ViewBuilder panel: () -> Panel
    ) {
        self.word = word
        self.isMixed = isMixed
        self.feedback = feedback
        self.submit = submit
        self.panel = panel()
        _board = State(initialValue: LetterBoard(letters ?? PracticeLetters(answer: [], tiles: []), isFilled: isMixed))
    }

    private var isAnswered: Bool { feedback != nil }
    /// A phrase takes several lines of smaller letters.
    private var isLong: Bool { board.answer.count > 10 }

    var body: some View {
        PracticeLayout {
            VStack(alignment: .leading, spacing: isCompact ? 8 : 10) {
                PracticePrompt(word: word, side: .translation)
                    .padding(.bottom, isCompact ? 4 : 10)
                PracticeCaption(title: "Word", value: isMixed
                    ? L10n.format("%lld letters", board.answer.count)
                    : L10n.format("%lld of %lld letters", board.filledCount, board.answer.count))
                Group {
                    if isLong {
                        FlowLayout(spacing: 4, lineSpacing: 6) {
                            ForEach(board.places.indices, id: \.self) { place($0).frame(width: 32) }
                        }
                    } else {
                        HStack(spacing: 4) {
                            ForEach(board.places.indices, id: \.self, content: place)
                        }
                    }
                }
                .environment(\.layoutDirection, word.direction)
                if !isAnswered, board.hasOpenSigns {
                    Button {
                        chosen = nil
                        change { $0.placeSigns() }
                    } label: {
                        Text("Place signs and spaces")
                            .font(AppFont.font(13, .semibold))
                            .foregroundStyle(AppColor.accentStrong)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("practice.signs")
                }
                if isMixed {
                    if !isAnswered {
                        Text("Tap two letters, or drag one onto another, to swap them")
                            .font(AppFont.caption())
                            .foregroundStyle(AppColor.textSecondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 6)
                    }
                } else if !isAnswered {
                    if dragged != nil {
                        Text("Drop a letter on any place, or swap it with another one")
                            .font(AppFont.font(11, .medium))
                            .foregroundStyle(AppColor.textSecondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                    }
                    PracticeCaption(title: "Letters left", value: L10n.text("Tap or drag"))
                        .padding(.top, isCompact ? 6 : 14)
                    FlowLayout(spacing: isCompact || isLong ? 6 : 8, lineSpacing: isLong ? 6 : 8) {
                        ForEach(board.tiles.indices, id: \.self, content: trayTile)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(12)
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .stroke(AppColor.divider, style: StrokeStyle(lineWidth: 1.5, dash: [7, 6]))
                    )
                    .environment(\.layoutDirection, word.direction)
                }
            }
            .coordinateSpace(.named(space))
            .onChange(of: isTouching) { _, isTouching in
                if !isTouching { dragged = nil }
            }
            .overlay(alignment: .topLeading) { flyingTile }
        } bottom: {
            if isAnswered {
                panel
            } else {
                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        SecondaryActionButton(title: "Don't know") { submit(.wrong, nil, nil) }
                            .accessibilityIdentifier("practice.dontKnow")
                        PracticeSoftButton(title: "Hint") {
                            usedHint = true
                            chosen = nil
                            change { $0.hint() }
                        }
                        .accessibilityIdentifier("practice.hint")
                    }
                    PrimaryActionButton(title: "Check", isEnabled: board.isFull, isQuietWhenDisabled: true, action: check)
                        .accessibilityIdentifier("practice.check")
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(AppColor.page)
            }
        }
    }

    // MARK: Places and tiles

    private func place(_ index: Int) -> some View {
        let tile = board.places[index].flatMap { $0 == dragged?.tile ? nil : $0 }
        let isTarget = dragged.map { target(of: $0.location) == index } ?? false
        // "Don't know" leaves the board as it was; only a checked one is judged.
        let isWrong = isAnswered && feedback?.given != nil && !board.isRight(at: index)
        let isChosen = isMixed && tile != nil && tile == chosen
        let isPlain = isMixed && !isChosen && !isAnswered
        let color = isWrong ? AppColor.danger : AppColor.accent
        return RoundedRectangle(cornerRadius: 11, style: .continuous)
            .fill(isWrong ? AppColor.danger.opacity(0.14) : tile == nil ? .clear : isPlain ? AppColor.surface : AppColor.accentSoft)
            .overlay {
                if tile == nil {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(isTarget ? AppColor.accent : AppColor.divider, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                } else {
                    RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(isPlain && !isTarget ? AppColor.divider : color, lineWidth: isTarget || isChosen ? 2.5 : 1.5)
                }
            }
            .overlay {
                if let tile {
                    Text(verbatim: board.tiles[tile].shownOnTile)
                        .font(AppFont.font(isLong ? 19 : 22, .bold))
                        .minimumScaleFactor(0.5)
                        .foregroundStyle(isChosen ? AppColor.accentInk : AppColor.textPrimary)
                }
            }
            .overlay(alignment: .topTrailing) {
                if isWrong {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(AppColor.surface, AppColor.danger)
                        .offset(x: 5, y: -7)
                }
            }
            .frame(maxWidth: 46)
            .frame(height: isLong ? 42 : isCompact ? 48 : 56)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(space)) } action: { frames[index] = $0 }
            .contentShape(Rectangle())
            .modifier(TileGesture(drag: gesture(tile)) { if let tile { tap(tile) } })
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Place \(index + 1)"))
            .accessibilityValue(placeValue(tile, isWrong: isWrong))
            .accessibilityAddTraits(tile == nil || isAnswered ? [] : isChosen ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { if let tile { tap(tile) } }
            .accessibilityIdentifier("practice.place.\(index)")
    }

    private func placeValue(_ tile: Int?, isWrong: Bool) -> Text {
        guard let tile else { return Text("empty") }
        let letter = board.tiles[tile].spoken
        return Text(verbatim: isWrong ? letter + ", " + L10n.text("Wrong") : letter)
    }

    private func trayTile(_ tile: Int) -> some View {
        let isUsed = board.place(of: tile) != nil || dragged?.tile == tile
        return tileFace(tile)
            .opacity(isUsed ? 0 : 1)
            .background {
                if isUsed {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(AppColor.divider, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                }
            }
            .contentShape(Rectangle())
            .modifier(TileGesture(drag: gesture(isUsed ? nil : tile)) { if !isUsed { tap(tile) } })
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: board.tiles[tile].spoken))
            .accessibilityAddTraits(.isButton)
            .accessibilityHidden(isUsed)
            .accessibilityAction { tap(tile) }
            .accessibilityIdentifier("practice.tile.\(String(board.tiles[tile]))")
    }

    private func tileFace(_ tile: Int) -> some View {
        Text(verbatim: board.tiles[tile].shownOnTile)
            .font(AppFont.font(isLong ? 19 : 22, .bold))
            .minimumScaleFactor(0.5)
            .foregroundStyle(AppColor.textPrimary)
            .frame(width: isLong ? 34 : isCompact ? 36 : 44, height: isLong ? 42 : isCompact ? 46 : 52)
            .raisedSurface(radius: 11)
    }

    @ViewBuilder
    private var flyingTile: some View {
        if let dragged {
            tileFace(dragged.tile)
                .rotationEffect(.degrees(4))
                .scaleEffect(1.08)
                .position(dragged.location)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    // MARK: Moving

    private func gesture(_ tile: Int?) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(space))
            .updating($isTouching) { _, state, _ in state = true }
            .onChanged { value in
                guard !isAnswered, let tile = dragged?.tile ?? tile else { return }
                let distance = hypot(value.translation.width, value.translation.height)
                if dragged == nil {
                    guard distance > 8 else { return }
                    app.haptics.impact(.light)
                }
                dragged = (tile, value.location)
            }
            .onEnded { value in
                guard !isAnswered else { return dragged = nil }
                if let tile = dragged?.tile {
                    dragged = nil
                    let place = target(of: value.location)
                    guard place != nil || !isMixed else { return }
                    chosen = nil
                    change { $0.move(tile, to: place) }
                } else if let tile {
                    tap(tile)
                }
            }
    }

    private func tap(_ tile: Int) {
        guard isMixed else { return change { $0.tap(tile) } }
        guard !isAnswered else { return }
        if let first = chosen {
            chosen = nil
            if first != tile { change { $0.move(first, to: $0.place(of: tile)) } }
        } else {
            chosen = tile
            app.haptics.selection()
        }
    }

    /// The place under the finger, with a little room around it.
    private func target(of location: CGPoint) -> Int? {
        frames.first { board.places.indices.contains($0.key) && $0.value.insetBy(dx: -2, dy: -18).contains(location) }?.key
    }

    private func change(_ action: (inout LetterBoard) -> Void) {
        guard !isAnswered else { return }
        let before = board
        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) { action(&board) }
        guard board != before else { return }
        app.haptics.selection()
    }

    /// Nothing is judged before the learner says that it is ready.
    private func check() {
        guard !isAnswered, board.isFull else { return }
        let isRight = board.isRight
        submit(isRight ? (usedHint ? .helped : .right) : .wrong, isRight ? nil : board.text, nil)
    }
}

extension Character {
    /// A space is a tile like any other and needs a face.
    var shownOnTile: String { isWhitespace ? "␣" : String(self) }
    var spoken: String { isWhitespace ? L10n.text("Space") : String(self) }
}

import SwiftUI

/// The word from letter tiles: a tap puts a letter in the first free place, dragging puts it anywhere.
struct PracticeLettersView<Panel: View>: View {
    @Environment(AppEnvironment.self) private var app
    let word: PracticeWord
    let feedback: PracticeFeedback?
    let submit: PracticeSubmit
    @ViewBuilder var panel: Panel

    @State private var board: LetterBoard
    @State private var usedHint = false
    @State private var dragged: (tile: Int, location: CGPoint)?
    /// Falls back by itself when the system takes the touch away.
    @GestureState private var isTouching = false
    @State private var frames: [Int: CGRect] = [:]

    private let space = "practice.letters"

    init(
        word: PracticeWord,
        letters: PracticeLetters?,
        feedback: PracticeFeedback?,
        submit: @escaping PracticeSubmit,
        @ViewBuilder panel: () -> Panel
    ) {
        self.word = word
        self.feedback = feedback
        self.submit = submit
        self.panel = panel()
        _board = State(initialValue: LetterBoard(letters ?? PracticeLetters(answer: [], tiles: [])))
    }

    private var isAnswered: Bool { feedback != nil }

    /// Letters stand in the direction of the word, whatever the language of the app.
    private var direction: LayoutDirection {
        let language = word.wordLanguage.map(Locale.Language.init(identifier:))
        let isRightToLeft = language?.characterDirection == .rightToLeft
            || word.word.unicodeScalars.contains { (0x590...0x8FF).contains($0.value) }
        return isRightToLeft ? .rightToLeft : .leftToRight
    }

    var body: some View {
        PracticeLayout {
            VStack(alignment: .leading, spacing: 10) {
                PracticePrompt(word: word, side: .translation)
                    .padding(.bottom, 10)
                caption("Word", L10n.format("%lld of %lld", board.filledCount, board.answer.count))
                HStack(spacing: 4) {
                    ForEach(board.places.indices, id: \.self, content: place)
                }
                .environment(\.layoutDirection, direction)
                if !isAnswered {
                    caption("Letters left", L10n.text("Tap or drag"))
                        .padding(.top, 14)
                    FlowLayout(spacing: 8, lineSpacing: 8) {
                        ForEach(board.tiles.indices, id: \.self, content: trayTile)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(12)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(AppColor.divider, style: StrokeStyle(lineWidth: 1.5, dash: [7, 6]))
                    )
                    .environment(\.layoutDirection, direction)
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
                HStack(spacing: 12) {
                    SecondaryActionButton(title: "Don't know") { submit(.wrong, nil, nil) }
                        .accessibilityIdentifier("practice.dontKnow")
                    PracticeSoftButton(title: "Hint") {
                        usedHint = true
                        change { $0.hint() }
                    }
                    .accessibilityIdentifier("practice.hint")
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(AppColor.page)
            }
        }
    }

    private func caption(_ title: String, _ value: String) -> some View {
        HStack {
            Text(LocalizedStringKey(title))
            Spacer()
            Text(verbatim: value).monospacedDigit()
        }
        .font(AppFont.caption())
        .foregroundStyle(AppColor.textSecondary)
    }

    // MARK: Places and tiles

    private func place(_ index: Int) -> some View {
        let tile = board.places[index].flatMap { $0 == dragged?.tile ? nil : $0 }
        let isTarget = dragged.map { target(of: $0.location) == index } ?? false
        // "Don't know" leaves the board as it was; only a full one is judged.
        let isWrong = isAnswered && board.isFull && !board.isRight(at: index)
        let color = isWrong ? AppColor.danger : AppColor.accent
        return RoundedRectangle(cornerRadius: 11, style: .continuous)
            .fill(isWrong ? AppColor.danger.opacity(0.14) : tile == nil ? .clear : AppColor.accentSoft)
            .overlay {
                if tile == nil {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(isTarget ? AppColor.accent : AppColor.divider, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                } else {
                    RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(color, lineWidth: isTarget ? 2.5 : 1.5)
                }
            }
            .overlay {
                if let tile {
                    Text(verbatim: String(board.tiles[tile]))
                        .font(AppFont.font(21, .bold))
                        .minimumScaleFactor(0.5)
                        .foregroundStyle(AppColor.textPrimary)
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
            .frame(height: 56)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(space)) } action: { frames[index] = $0 }
            .contentShape(Rectangle())
            .gesture(gesture(tile))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Place \(index + 1)"))
            .accessibilityValue(placeValue(tile, isWrong: isWrong))
            .accessibilityAddTraits(tile == nil || isAnswered ? [] : .isButton)
            .accessibilityAction { if let tile { change { $0.tap(tile) } } }
            .accessibilityIdentifier("practice.place.\(index)")
    }

    private func placeValue(_ tile: Int?, isWrong: Bool) -> Text {
        guard let tile else { return Text("empty") }
        let letter = String(board.tiles[tile])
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
            .gesture(gesture(board.place(of: tile) == nil ? tile : nil))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: String(board.tiles[tile])))
            .accessibilityAddTraits(.isButton)
            .accessibilityHidden(isUsed)
            .accessibilityAction { change { $0.tap(tile) } }
            .accessibilityIdentifier("practice.tile.\(String(board.tiles[tile]))")
    }

    private func tileFace(_ tile: Int) -> some View {
        Text(verbatim: String(board.tiles[tile]))
            .font(AppFont.font(21, .bold))
            .minimumScaleFactor(0.5)
            .foregroundStyle(AppColor.textPrimary)
            .frame(width: 44, height: 52)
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
                    change { $0.move(tile, to: place) }
                } else if let tile {
                    change { $0.tap(tile) }
                }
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
        guard board.isFull else { return }
        let isRight = board.isRight
        submit(isRight ? (usedHint ? .helped : .right) : .wrong, isRight ? nil : board.text, nil)
    }
}

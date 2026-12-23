import SwiftUI

/// The example from its words: a tap adds one at the end, dragging puts it anywhere.
struct PracticeSentenceView<Panel: View>: View {
    @Environment(AppEnvironment.self) private var app
    let word: PracticeWord
    let feedback: PracticeFeedback?
    let submit: PracticeSubmit
    @ViewBuilder var panel: Panel

    private let translation: String
    private let direction: LayoutDirection
    @State private var board: SentenceBoard
    @State private var usedHint = false
    @State private var dragged: (tile: Int, location: CGPoint)?
    /// Falls back by itself when the system takes the touch away.
    @GestureState private var isTouching = false
    @State private var frames: [Int: CGRect] = [:]
    @State private var lineFrame = CGRect.zero

    private let space = "practice.sentence"

    init(
        word: PracticeWord,
        sentence: PracticeSentence,
        feedback: PracticeFeedback?,
        submit: @escaping PracticeSubmit,
        @ViewBuilder panel: () -> Panel
    ) {
        self.word = word
        self.feedback = feedback
        self.submit = submit
        self.panel = panel()
        translation = sentence.translation
        direction = word.direction
        _board = State(initialValue: SentenceBoard(sentence))
    }

    private var isAnswered: Bool { feedback != nil }

    var body: some View {
        PracticeLayout {
            VStack(alignment: .leading, spacing: 10) {
                VStack(spacing: 6) {
                    Text("Translation").sectionLabelStyle()
                    Text(verbatim: translation)
                        .font(AppFont.font(20, .bold, relativeTo: .title2))
                        .foregroundStyle(AppColor.textPrimary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 18)
                .frame(maxWidth: .infinity)
                .raisedSurface()
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("practice.prompt")
                .padding(.bottom, 10)

                PracticeCaption(title: "Your sentence", value: L10n.format("%lld of %lld", board.placed.count, board.answer.count))
                line
                if !isAnswered {
                    PracticeCaption(title: "Words", value: L10n.text("Tap or drag"))
                        .padding(.top, 14)
                    tray
                }
            }
            .coordinateSpace(.named(space))
            .onChange(of: isTouching) { _, isTouching in
                if !isTouching { dragged = nil }
            }
            .overlay(alignment: .topLeading) {
                if let dragged {
                    face(board.tiles[dragged.tile])
                        .rotationEffect(.degrees(3))
                        .scaleEffect(1.05)
                        .position(dragged.location)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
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

    // MARK: Words

    private var line: some View {
        let isTarget = dragged.map { lineFrame.contains($0.location) } ?? false
        return FlowLayout(spacing: 8, lineSpacing: 8) {
            ForEach(Array(board.placed.enumerated()), id: \.element) { place, tile in
                placedTile(tile, at: place)
            }
            if !isAnswered {
                ForEach(board.placed.count..<max(board.placed.count, board.answer.count), id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(AppColor.divider, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                        .frame(width: 64, height: 48)
                        .accessibilityHidden(true)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .padding(10)
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(isTarget ? AppColor.accent : AppColor.divider, style: StrokeStyle(lineWidth: 1.5, dash: [7, 6]))
        )
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(space)) } action: { lineFrame = $0 }
        .environment(\.layoutDirection, direction)
    }

    private func placedTile(_ tile: Int, at place: Int) -> some View {
        // "Don't know" leaves the sentence as it was; only a checked one is judged.
        let isWrong = feedback?.given != nil && !board.isRight(at: place)
        return face(board.tiles[tile], color: isWrong ? AppColor.danger : AppColor.accent)
            .overlay(alignment: .topTrailing) {
                if isWrong {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(AppColor.surface, AppColor.danger)
                        .offset(x: 5, y: -7)
                }
            }
            .opacity(dragged?.tile == tile ? 0.3 : 1)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(space)) } action: { frames[tile] = $0 }
            .contentShape(Rectangle())
            .modifier(TileGesture(drag: gesture(tile)) { change { $0.tap(tile) } })
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: board.tiles[tile]))
            .accessibilityValue(isWrong ? Text("Wrong") : Text("Place \(place + 1)"))
            .accessibilityAddTraits(isAnswered ? [] : .isButton)
            .accessibilityAction { change { $0.tap(tile) } }
            .accessibilityIdentifier("practice.placed.\(place)")
    }

    private var tray: some View {
        FlowLayout(spacing: 8, lineSpacing: 8) {
            ForEach(board.tiles.indices, id: \.self) { tile in
                let isUsed = board.placed.contains(tile)
                let isGone = isUsed || dragged?.tile == tile
                face(board.tiles[tile])
                    .opacity(isGone ? 0 : 1)
                    .background {
                        if isGone {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(AppColor.divider, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                        }
                    }
                    .contentShape(Rectangle())
                    .modifier(TileGesture(drag: gesture(isUsed ? nil : tile)) { if !isUsed { change { $0.tap(tile) } } })
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: board.tiles[tile]))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHidden(isUsed)
                    .accessibilityAction { change { $0.tap(tile) } }
                    .accessibilityIdentifier("practice.tile.\(board.tiles[tile])")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(12)
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(AppColor.divider, style: StrokeStyle(lineWidth: 1.5, dash: [7, 6]))
        )
        .environment(\.layoutDirection, direction)
    }

    /// With a colour the word stands in the sentence.
    private func face(_ text: String, color: Color? = nil) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return Text(verbatim: text)
            .font(AppFont.font(17, .semibold))
            .foregroundStyle(AppColor.textPrimary)
            .lineLimit(3)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 14)
            .frame(minWidth: 44, minHeight: 48)
            .background {
                shape.fill(AppColor.surface)
                    .overlay { shape.fill(color.map { $0 == AppColor.danger ? $0.opacity(0.14) : AppColor.accentSoft } ?? .clear) }
                    .shadow(color: AppColor.shadow.opacity(color == nil ? 0.08 : 0), radius: 5, y: 3)
            }
            .overlay(shape.stroke(color ?? AppColor.divider, lineWidth: color == nil ? 1 : 1.5))
    }

    // MARK: Moving

    private func gesture(_ tile: Int?) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(space))
            .updating($isTouching) { _, state, _ in state = true }
            .onChanged { value in
                guard !isAnswered, let tile = dragged?.tile ?? tile else { return }
                if dragged == nil {
                    guard hypot(value.translation.width, value.translation.height) > 8 else { return }
                    app.haptics.impact(.light)
                }
                dragged = (tile, value.location)
            }
            .onEnded { value in
                guard !isAnswered else { return dragged = nil }
                if let tile = dragged?.tile {
                    let place = place(for: tile, at: value.location)
                    dragged = nil
                    change { $0.move(tile, to: place) }
                } else if let tile {
                    change { $0.tap(tile) }
                }
            }
    }

    /// Before the first word that lies behind the finger in reading order; nil outside of the sentence.
    private func place(for tile: Int, at location: CGPoint) -> Int? {
        guard lineFrame.insetBy(dx: -8, dy: -16).contains(location) else { return nil }
        let others = board.placed.filter { $0 != tile }
        return others.firstIndex { other in
            guard let frame = frames[other] else { return false }
            if frame.minY - 4 > location.y { return true }
            guard frame.maxY + 4 >= location.y else { return false }
            return direction == .rightToLeft ? frame.midX < location.x : frame.midX > location.x
        } ?? others.count
    }

    private func change(_ action: (inout SentenceBoard) -> Void) {
        guard !isAnswered else { return }
        let before = board
        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) { action(&board) }
        if board != before { app.haptics.selection() }
    }

    private func check() {
        guard !isAnswered, board.isFull else { return }
        let isRight = board.isRight
        submit(isRight ? (usedHint ? .helped : .right) : .wrong, isRight ? nil : board.text, nil)
    }
}

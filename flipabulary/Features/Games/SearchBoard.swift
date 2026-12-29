import SwiftUI

struct SearchBoard: View {
    let stage: GameStage
    @State var game: SearchGame
    let onClose: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Under the finger.
    @State private var line: [WordSearchGrid.Place] = []
    /// The first of two taps.
    @State private var anchor: WordSearchGrid.Place?
    @State private var gone: Gone?
    @State private var firm: [UUID: [WordSearchGrid.Place]] = [:]
    @State private var waves: [WordSearchGrid.Place: Int] = [:]
    @State private var helped: UUID?

    private struct Gone: Identifiable {
        let id = UUID()
        let line: [WordSearchGrid.Place]
    }

    private var palette: GamePalette { stage.palette }
    private var grid: WordSearchGrid { game.grid }

    var body: some View {
        GameHead(stage: stage, progress: Double(game.found.count) / Double(grid.hidden.count), onClose: onClose) {
            Text(verbatim: L10n.format("%lld of %lld", game.found.count, grid.hidden.count)).contentTransition(.numericText())
        } caption: { Text("words found") }
        .animation(.gameMove, value: game.found.count)
        ZStack {
            GameHint(text: hint, palette: palette).opacity(line.count > 1 ? 0 : 1)
            if line.count > 1 {
                Text(verbatim: String(line.map { grid[$0] }))
                    .font(AppFont.font(18, .bold, upTo: 24))
                    .kerning(2)
                    .foregroundStyle(GamePalette.onInk)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 7)
                    .background(palette.ink, in: Capsule())
                    .accessibilityHidden(true)
            }
        }
        .frame(height: 48)
        GeometryReader { box in
            // On a wide screen the words stand beside the letters: under them there is no room.
            let isWide = box.size.width >= 600 && box.size.width > box.size.height
            let side = isWide ? min(560, box.size.height - 12, box.size.width * 0.6) : min(560, box.size.width - 24, box.size.height - 84)
            let layout = isWide ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                field(side)
                ScrollView {
                    FlowLayout(spacing: 10, lineSpacing: 10, isCentered: !isWide) {
                        ForEach(grid.hidden) { slip($0) }
                    }
                    .padding(isWide ? 12 : 20)
                    .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxWidth: isWide ? 300 : 560, maxHeight: isWide ? side : nil)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        #if DEBUG
        // For a picture of the store: some words are found.
        .onAppear { grid.hidden.prefix(DebugLaunch.value(of: "-DebugGameFound").flatMap(Int.init) ?? 0).forEach { check($0.places) } }
        #endif
        Button { help(nil) } label: {
            Label("Hint", systemImage: "questionmark.circle")
                .font(AppFont.font(15, .bold))
                .foregroundStyle(palette.ink)
                .padding(.horizontal, 20)
                .frame(minHeight: 48)
                .background(GamePalette.piece, in: Capsule())
        }
        .buttonStyle(GamePressStyle())
        .padding(.bottom, 12)
        .accessibilityIdentifier("search.help")
    }

    private var hint: String {
        guard let helped, let word = stage.words?.word(helped), let level = game.hints[helped] else { return L10n.text("Find the words by their translations") }
        return L10n.format(level == 1 ? "“%@” begins here" : "“%@” goes this way", word.translation)
    }

    // MARK: Grid

    private func field(_ side: CGFloat) -> some View {
        let margin: CGFloat = 10, cell = (side - margin * 2) / CGFloat(grid.size)
        let point = { (place: WordSearchGrid.Place) in CGPoint(x: margin + (CGFloat(place.column) + 0.5) * cell, y: margin + (CGFloat(place.row) + 0.5) * cell) }
        let marked = Set(firm.values.joined()), selected = Set(line)
        return ZStack {
            RoundedRectangle(cornerRadius: 28, style: .continuous).fill(GamePalette.piece).pieceShadow()
            ForEach(firm.sorted { $0.key.uuidString < $1.key.uuidString }, id: \.key) { _, places in
                LetterLine(from: point(places[0]), to: point(places[places.count - 1]))
                    .stroke(palette.tile, style: StrokeStyle(lineWidth: cell * 0.8, lineCap: .round))
                    .transition(.opacity)
            }
            if let gone {
                RubberLine(from: point(gone.line[0]), to: point(gone.line[gone.line.count - 1]), color: palette.ink.opacity(0.5), width: cell * 0.8, isQuiet: reduceMotion)
                    .id(gone.id)
            }
            if let first = line.first, let last = line.last {
                LetterLine(from: point(first), to: point(last))
                    .stroke(palette.ink, style: StrokeStyle(lineWidth: cell * 0.84, lineCap: .round))
                    .animation(.easeOut(duration: 0.07), value: line)
            }
            ForEach(helpRings, id: \.place) { ring in
                Circle().stroke(palette.ink, lineWidth: 3).frame(width: cell * 0.9, height: cell * 0.9)
                    .overlay {
                        if let turn = ring.turn {
                            Image(systemName: "arrow.right").font(.system(size: cell * 0.42, weight: .heavy)).foregroundStyle(palette.ink)
                                .offset(x: cell * 0.8).rotationEffect(turn)
                        }
                    }
                    .position(point(ring.place))
                    .transition(.pop(1.8))
            }
            ForEach(0..<(grid.size * grid.size), id: \.self) { index in
                let place = WordSearchGrid.Place(row: index / grid.size, column: index % grid.size), isSelected = selected.contains(place)
                Text(verbatim: String(grid[place]))
                    .font(AppFont.font(cell * 0.5, .semibold, upTo: cell * 0.5))
                    .foregroundStyle(isSelected ? GamePalette.onInk : marked.contains(place) ? palette.text : AppColor.textPrimary)
                    .scaleEffect(isSelected ? 1.12 : 1)
                    .animation(.easeOut(duration: 0.09), value: isSelected)
                    .hop(waves[place] ?? 0, delay: wavesDelay[place] ?? 0, to: 1.35)
                    .frame(width: cell, height: cell)
                    .dealt(place.row, of: grid.size)
                    .position(point(place))
            }
        }
        .frame(width: side, height: side)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { value in draw(value, margin: margin, cell: cell) }
            .onEnded { value in lift(value, margin: margin, cell: cell) })
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Grid of letters")
        .accessibilityIdentifier("search.grid")
        .accessibilityValue(DebugLaunch.has("-UITestInMemory") ? Text(verbatim: (0..<grid.size).map { row in String((0..<grid.size).map { grid[.init(row: row, column: $0)] }) }.joined(separator: "/")) : Text(verbatim: ""))
        .overlay { if UIAccessibility.isVoiceOverRunning { spokenGrid(cell: cell, margin: margin) } }
    }

    @State private var wavesDelay: [WordSearchGrid.Place: Double] = [:]

    /// Two taps, on the first and the last letter, do what the finger does.
    private func spokenGrid(cell: CGFloat, margin: CGFloat) -> some View {
        ZStack {
            ForEach(0..<(grid.size * grid.size), id: \.self) { index in
                let place = WordSearchGrid.Place(row: index / grid.size, column: index % grid.size)
                Button { tap(place) } label: { Color.clear.frame(width: cell, height: cell).contentShape(Rectangle()) }
                    .position(x: margin + (CGFloat(place.column) + 0.5) * cell, y: margin + (CGFloat(place.row) + 0.5) * cell)
                    .accessibilityLabel(Text(verbatim: String(grid[place])))
                    .accessibilityValue(Text(verbatim: L10n.format("Row %lld, column %lld", place.row + 1, place.column + 1)))
            }
        }
    }

    private var helpRings: [(place: WordSearchGrid.Place, turn: Angle?)] {
        grid.hidden.filter { !game.found.contains($0.id) }.compactMap { word in
            guard let level = game.hints[word.id] else { return nil }
            let down = Double(word.places[1].row - word.places[0].row), right = Double(word.places[1].column - word.places[0].column)
            return (word.places[0], level > 1 ? .radians(atan2(down, right)) : nil)
        }
    }

    // MARK: Drawing

    private func place(_ point: CGPoint, margin: CGFloat, cell: CGFloat) -> WordSearchGrid.Place {
        func clamp(_ value: CGFloat) -> Int { min(grid.size - 1, max(0, Int(((value - margin) / cell).rounded(.down)))) }
        return .init(row: clamp(point.y), column: clamp(point.x))
    }

    private func draw(_ value: DragGesture.Value, margin: CGFloat, cell: CGFloat) {
        guard stage.isRunning else { return }
        let start = place(value.startLocation, margin: margin, cell: cell)
        let new = grid.line(from: start, down: value.translation.height / cell, right: value.translation.width / cell, holding: line)
        guard new != line else { return }
        if new.count > 1 { anchor = nil }
        line = new
        stage.touch()
    }

    private func lift(_ value: DragGesture.Value, margin: CGFloat, cell: CGFloat) {
        let drawn = line
        line = []
        guard stage.isRunning, let first = drawn.first else { return }
        if drawn.count == 1 { tap(first) } else { check(drawn) }
    }

    private func tap(_ place: WordSearchGrid.Place) {
        guard stage.isRunning else { return }
        guard let start = anchor else {
            anchor = place
            line = [place]
            return
        }
        anchor = nil
        line = []
        if start != place, let drawn = grid.line(from: start, to: place) { check(drawn) }
    }

    @State private var doneAt: TimeInterval?

    private func check(_ drawn: [WordSearchGrid.Place]) {
        stage.act()
        guard let id = game.draw(drawn) else {
            gone = Gone(line: drawn)
            stage.app.haptics.impact(.light, intensity: 0.4)
            return
        }
        withAnimation(.gameFade) { firm[id] = drawn }
        for (index, place) in drawn.enumerated() {
            wavesDelay[place] = Double(index) * 0.04
            waves[place, default: 0] += 1
        }
        if helped == id { helped = nil }
        stage.right(game.found.count)
        stage.say(id)
        if let word = stage.words?.word(id) { stage.announce(L10n.format("Found: %@", word.word)) }
        if game.isOver {
            // The time of the last word, not of the celebration.
            doneAt = stage.elapsed
            stage.after(1.1, finish)
        }
    }

    // MARK: Slips

    private func slip(_ hidden: WordSearchGrid.Hidden) -> some View {
        let word = stage.words?.word(hidden.id), isFound = game.found.contains(hidden.id)
        return Button { help(hidden.id) } label: {
            HStack(spacing: 8) {
                if isFound { Image(systemName: "checkmark").font(.system(size: 12, weight: .heavy)) }
                Text(verbatim: (isFound ? word?.word : word?.translation) ?? "").font(AppFont.font(14.5, .bold, upTo: 22)).lineLimit(1).minimumScaleFactor(0.6)
                if !isFound {
                    Text(verbatim: hidden.letters.count.formatted()).font(AppFont.font(12, .bold, upTo: 17)).foregroundStyle(palette.text)
                }
            }
            .foregroundStyle(isFound ? GamePalette.onInk : AppColor.textPrimary)
            .padding(.horizontal, 15)
            .frame(minHeight: 42)
            .background(isFound ? palette.ink : GamePalette.piece, in: Capsule())
            .overlay { Capsule().stroke(palette.ink, lineWidth: 2).opacity(helped == hidden.id ? 1 : 0) }
            .pieceShadow(!isFound)
            .rotation3DEffect(.degrees(isFound && !reduceMotion ? 360 : 0), axis: (x: 1, y: 0, z: 0), perspective: 0.3)
        }
        .buttonStyle(GamePressStyle())
        .disabled(isFound)
        .animation(.easeInOut(duration: 0.4), value: isFound)
        .accessibilityLabel(Text(verbatim: isFound ? word?.word ?? "" : L10n.format("%@, %lld letters", word?.translation ?? "", hidden.letters.count)))
        .accessibilityHint(isFound ? Text("Found") : Text("Shows where the word begins"))
        .accessibilityIdentifier("search.slip")
    }

    private func help(_ id: UUID?) {
        guard stage.isRunning else { return }
        // The word that is helped with already goes on.
        guard let word = game.help(with: id ?? helped) else { return }
        stage.act()
        stage.touch()
        withAnimation(.gameMove) { helped = word.id }
        let first = word.places[0]
        // The second letter tells the direction.
        let shown = game.hints[word.id] == 2 ? [first, word.places[1]] : [first]
        stage.announce(([hint] + shown.map { L10n.format("Row %lld, column %lld", $0.row + 1, $0.column + 1) }).joined(separator: ". "))
    }

    private func finish() {
        let answers = game.answers
        let help = game.hints.isEmpty ? L10n.text("No help") : L10n.format("Help with %lld words", game.hints.count)
        stage.finish(
            size: game.size, value: (doneAt ?? stage.elapsed).rounded(.down), stars: game.stars, isAided: !game.hints.isEmpty, detail: help,
            answers: answers, lines: answers.map { ($0.wordID, game.hints[$0.wordID] == nil ? .right : .helped) }
        )
    }
}

private struct LetterLine: Shape {
    var from: CGPoint
    var to: CGPoint
    var animatableData: AnimatablePair<CGPoint.AnimatableData, CGPoint.AnimatableData> {
        get { .init(from.animatableData, to.animatableData) }
        set { (from.animatableData, to.animatableData) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: from)
            path.addLine(to: to)
        }
    }
}

/// A line that was no word goes back to its beginning.
private struct RubberLine: View {
    let from: CGPoint
    let to: CGPoint
    let color: Color
    let width: CGFloat
    let isQuiet: Bool
    @State private var isBack = false

    var body: some View {
        LetterLine(from: from, to: isBack && !isQuiet ? from : to)
            .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round))
            .opacity(isBack ? 0 : 1)
            .onAppear { withAnimation(.easeOut(duration: 0.2)) { isBack = true } }
    }
}

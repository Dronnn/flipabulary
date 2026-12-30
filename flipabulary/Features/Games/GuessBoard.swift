import SwiftUI
import UIKit

struct GuessBoard: View {
    let stage: GameStage
    @State var game: GuessGame
    let onClose: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var wave = 0
    @State private var shakes = 0
    @State private var typed = 0
    @State private var hint = ""
    @State private var inARow = 0
    @State private var usesPhone = false
    @State private var lacksKeyboard = false
    @State private var waiting: Task<Void, Never>?

    private var palette: GamePalette { stage.palette }
    private var puzzle: GuessGame.Puzzle { game.puzzle }
    private var language: String { puzzle.word.wordLanguage ?? "" }

    var body: some View {
        GameHead(stage: stage, progress: Double(game.log.count) / Double(game.puzzles.count), onClose: onClose) {
            Text(verbatim: L10n.format("%lld of %lld", game.number + 1, game.puzzles.count))
        } caption: { Text("word") }
        .animation(.gameMove, value: game.log.count)
        GeometryReader { box in
            let isTight = box.size.height < 560, showsKeys = !usesPhone && !game.isWordOver
            VStack(spacing: isTight ? 8 : 12) {
                Spacer(minLength: 0)
                Flower(left: game.petals, isOver: game.isWordOver, size: flowerSize(box.size, showsKeys: showsKeys))
                    .shake(shakes)
                VStack(spacing: 2) {
                    Text(verbatim: puzzle.word.translation).written(in: puzzle.word.translationLanguage)
                        .font(AppFont.font(25, .bold, upTo: 34)).foregroundStyle(AppColor.textPrimary)
                        .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.6)
                        .accessibilityIdentifier("guess.translation")
                    Text(verbatim: L10n.format(puzzle.alphabet.isBank ? "%lld signs" : "%lld letters", puzzle.letters.count { $0.isLetter }))
                        .font(AppFont.font(13, .medium, upTo: 18)).foregroundStyle(palette.text)
                }
                .padding(.horizontal, 20)
                word(min(560, box.size.width) - 40)
                if usesPhone, !game.isWordOver { tried }
                Spacer(minLength: 0)
                if showsKeys { keys(min(560, box.size.width) - 40, isTight: isTight) }
                if !hint.isEmpty { GameHint(text: hint, palette: palette) }
                Spacer(minLength: 0)
                controls
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, 12)
        }
        .id(game.number)
        .transition(.opacity)
        .background {
            if usesPhone, !game.isWordOver, stage.isRunning {
                PhoneKeyboard(language: language, needed: puzzle.needed.filter { !game.tried.contains($0) }, alphabet: puzzle.alphabet, onLetter: type) { lacksKeyboard = $0 }
                    .frame(width: 1, height: 1)
                    .opacity(0.02)
                    .accessibilityHidden(true)
            }
        }
        .onAppear { usesPhone = stage.app.preferences.preferences.gameKeyboards[language] ?? false }
        .onChange(of: game.number) { usesPhone = stage.app.preferences.preferences.gameKeyboards[language] ?? false }
        .modifier(LetterKeys(isOn: !usesPhone, onLetter: type))
        .onDisappear { waiting?.cancel() }
    }

    private func flowerSize(_ box: CGSize, showsKeys: Bool) -> CGFloat {
        let rows = showsKeys ? CGFloat((puzzle.keys.count + columns - 1) / columns) : 1
        return min(150, max(64, box.height - 250 - rows * (showsKeys ? 58 : 44)))
    }

    // MARK: Word

    private func word(_ width: CGFloat) -> some View {
        let count = CGFloat(puzzle.letters.count), gap: CGFloat = count > 10 ? 3 : 6
        let side = min(puzzle.alphabet.isBank ? 60 : 44, (width - gap * (count - 1)) / count)
        return HStack(spacing: gap) {
            ForEach(Array(puzzle.letters.enumerated()), id: \.offset) { index, letter in
                let isOpen = game.isOpen(index), isSign = puzzle.alphabet.key(for: letter) == nil
                // Opened at the end, not by the learner.
                let isGiven = game.isWordOver && !puzzle.isOpen(index, game.tried)
                ZStack {
                    if !isSign {
                        RoundedRectangle(cornerRadius: side * 0.24, style: .continuous).fill(isOpen ? GamePalette.piece : palette.tile.opacity(0.75)).pieceShadow(isOpen)
                        if !isOpen { Capsule().fill(palette.ink).frame(width: side * 0.5, height: 3).offset(y: side * 0.36) }
                    }
                    if isOpen {
                        Text(verbatim: isSign ? String(letter) : shown(letter)).written(in: language)
                            .font(AppFont.font(side * 0.52, .bold, upTo: side * 0.52))
                            .lineLimit(1).minimumScaleFactor(0.5)
                            .foregroundStyle(isGiven ? AppColor.danger : AppColor.textPrimary)
                            .transition(reduceMotion ? .opacity : .pop(0.3))
                    }
                }
                .frame(width: side, height: isSign ? side : side * 1.25)
                .hop(wave, delay: Double(index) * 0.05, to: 1.16)
                .animation(.gameMove.delay(isGiven ? Double(index) * 0.07 : 0), value: isOpen)
            }
        }
        .environment(\.layoutDirection, puzzle.word.direction)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: puzzle.letters.indices.map { game.isOpen($0) ? GuessAlphabet.written(puzzle.letters[$0]) : "_" }.joined(separator: " ")))
        .accessibilityIdentifier("guess.word")
    }

    private func shown(_ letter: Character) -> String {
        guard !puzzle.alphabet.isBank else { return String(letter) }
        return puzzle.alphabet.shown(String(letter).lowercased().first ?? letter)
    }

    // MARK: Keys

    private var columns: Int { puzzle.keys.count <= 28 ? 7 : puzzle.keys.count <= 40 ? 8 : 10 }

    private func keys(_ width: CGFloat, isTight: Bool) -> some View {
        let gap: CGFloat = 6, side = min(58, (width - gap * CGFloat(columns - 1)) / CGFloat(columns)), high = min(isTight ? 42 : 50, side * 1.2)
        return VStack(spacing: 7) {
            ForEach(Array(stride(from: 0, to: puzzle.keys.count, by: columns)), id: \.self) { start in
                HStack(spacing: gap) {
                    ForEach(puzzle.keys[start..<min(start + columns, puzzle.keys.count)], id: \.self) { key in
                        Button { guess(key) } label: { keyFace(key, width: side, height: high) }
                            .buttonStyle(GamePressStyle())
                            .disabled(game.tried.contains(key))
                            .accessibilityLabel(Text(verbatim: GuessAlphabet.written(key)))
                            .accessibilityIdentifier("guess.key")
                    }
                }
            }
        }
        .animation(.gameFade, value: game.tried)
    }

    private func keyFace(_ key: Character, width: CGFloat, height: CGFloat) -> some View {
        let isTried = game.tried.contains(key), isRight = isTried && puzzle.needed.contains(key), isWrong = isTried && !isRight
        return Text(verbatim: puzzle.alphabet.shown(key)).written(in: language)
            .font(AppFont.font(height * 0.42, .bold, upTo: height * 0.42))
            .lineLimit(1).minimumScaleFactor(0.6)
            .foregroundStyle(isRight ? GamePalette.onInk : isWrong ? AppColor.textMuted : AppColor.textPrimary)
            .frame(width: width, height: height)
            .background(isRight ? palette.ink : isWrong ? palette.tile.opacity(0.35) : GamePalette.piece, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if isWrong { Image(systemName: "xmark").font(.system(size: 9, weight: .black)).foregroundStyle(AppColor.danger).padding(4) }
            }
            .pieceShadow(!isTried)
    }

    /// What was typed on the keyboard of the phone.
    private var tried: some View {
        FlowLayout(spacing: 5, lineSpacing: 5, isCentered: true) {
            ForEach(game.tried.sorted(), id: \.self) { keyFace($0, width: 34, height: 34) }
            if let held = game.held { keyFace(held, width: 34, height: 34) }
        }
        .padding(.horizontal, 20)
        .frame(minHeight: 34)
    }

    // MARK: Below

    @ViewBuilder
    private var controls: some View {
        if game.isWordOver {
            GameButton(title: game.isOver ? "Result" : "Next word", palette: palette, action: goOn)
                .padding(.horizontal, 20)
                .frame(maxWidth: 600)
                .accessibilityIdentifier("guess.next")
        } else {
            HStack(spacing: 8) {
                Button(action: openLetter) {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles")
                        Text("Open a letter").lineLimit(1).minimumScaleFactor(0.6)
                        Petal().fill(GamePalette.petal).overlay { Petal().stroke(GamePalette.petalEdge, lineWidth: 1) }.frame(width: 11, height: 18)
                        Text(verbatim: "1")
                    }
                    .font(AppFont.font(14.5, .bold, upTo: 21))
                    .foregroundStyle(palette.ink)
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(GamePalette.piece, in: Capsule())
                    .opacity(game.canOpen ? 1 : 0.5)
                }
                .buttonStyle(GamePressStyle())
                .disabled(!game.canOpen)
                .accessibilityLabel("Open a letter for one petal")
                .accessibilityIdentifier("guess.open")
                HStack(spacing: 0) {
                    keyboardSwitch("square.grid.3x2", "Keys on the screen", isPhone: false)
                    keyboardSwitch("keyboard", "Keyboard of the phone", isPhone: true)
                }
                .padding(4)
                .background(GamePalette.piece, in: Capsule())
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: 600)
            if usesPhone, lacksKeyboard {
                Text(verbatim: L10n.format("Your phone has no keyboard for %@ yet. Add it in Settings > General > Keyboard.", languageName))
                    .font(AppFont.font(12, .medium)).foregroundStyle(palette.text).multilineTextAlignment(.center).padding(.horizontal, 24)
            }
        }
    }

    private var languageName: String { L10n.locale.localizedString(forIdentifier: language) ?? language }

    private func keyboardSwitch(_ icon: String, _ label: LocalizedStringKey, isPhone: Bool) -> some View {
        let isOn = usesPhone == isPhone
        return Button {
            stage.touch()
            stage.app.preferences.preferences.gameKeyboards[language] = isPhone
            withAnimation(.gameMove) { usesPhone = isPhone }
        } label: {
            Image(systemName: icon).font(.system(size: 17, weight: .semibold))
                .foregroundStyle(isOn ? GamePalette.onInk : palette.ink)
                .frame(width: 50, height: 40)
                .background { if isOn { Capsule().fill(palette.ink) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier(isPhone ? "guess.phone" : "guess.keys")
    }

    // MARK: Playing

    private func type(_ letter: Character) {
        guard stage.isRunning else { return }
        waiting?.cancel()
        withAnimation(.gameFade) { game.type(letter) }.forEach(guess)
        guard game.held != nil else { return }
        waiting = Task {
            try? await Task.sleep(for: .seconds(1.3))
            if !Task.isCancelled, let letter = game.release() { guess(letter) }
        }
    }

    private func guess(_ letter: Character) {
        guard stage.isRunning else { return }
        if letter.isLetter, puzzle.alphabet.key(for: letter) == nil {
            // From the keyboard of another language: said, or the learner would think that nothing works.
            hint = L10n.text("This letter is from another alphabet. Change the keyboard.")
            return stage.announce(hint)
        }
        if usesPhone { hint = "" }
        let event = withAnimation(.gameMove) { game.guess(letter) }
        show(event)
    }

    private func openLetter() {
        guard stage.isRunning else { return }
        guard let opened = withAnimation(.gameMove, { game.openLetter() }) else { return }
        show(opened.event)
        stage.announce(L10n.format("Letter %@", GuessAlphabet.written(opened.key)))
    }

    private func show(_ event: GuessGame.Event) {
        guard event != .none else { return }
        stage.act()
        switch event {
        case .none: break
        case .right:
            inARow += 1
            stage.right(inARow)
        case .wrong:
            inARow = 0
            stage.wrong()
            stage.announce(L10n.format("Wrong. %lld petals left", game.petals))
        case .solved:
            inARow = 0
            stage.stamp()
            let solved = puzzle.word.id
            stage.after(0.2) {
                wave += 1
                stage.play(.win)
                if puzzle.word.id == solved, game.isWordOver { stage.say(solved) }
            }
            hint = L10n.format("%lld petals are yours", game.petals)
            stage.announce(L10n.format("Right, it is “%@”", puzzle.word.word))
        case .lost:
            inARow = 0
            stage.wrong()
            shakes += 1
            hint = L10n.text("Next time! This is the word")
            stage.announce(L10n.format("It was “%@”", puzzle.word.word))
        }
    }

    private func goOn() {
        guard stage.isRunning else { return }
        hint = ""
        guard game.isOver else {
            stage.touch()
            return withAnimation(.easeInOut(duration: 0.22)) { game.next() }
        }
        let answers = game.answers
        stage.finish(
            size: game.puzzles.count, value: Double(game.kept), stars: game.stars, isAided: !game.helped.isEmpty,
            detail: L10n.format("of %lld petals", game.most), answers: answers,
            lines: answers.map { ($0.wordID, $0.outcome == .known ? .right : $0.outcome == .helped ? .helped : .wrong) }
        )
    }
}

// MARK: Flower

struct Petal: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            let top = CGPoint(x: rect.midX, y: rect.minY), foot = CGPoint(x: rect.midX, y: rect.maxY)
            path.move(to: foot)
            path.addCurve(to: top, control1: CGPoint(x: rect.minX - rect.width * 0.12, y: rect.maxY - rect.height * 0.3), control2: CGPoint(x: rect.minX, y: rect.minY))
            path.addCurve(to: foot, control1: CGPoint(x: rect.maxX, y: rect.minY), control2: CGPoint(x: rect.maxX + rect.width * 0.12, y: rect.maxY - rect.height * 0.3))
        }
    }
}

/// Six petals; a wrong letter lets one fall.
struct Flower: View {
    let left: Int
    var isOver = false
    var size: CGFloat = 150
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            ForEach(0..<GuessGame.petals, id: \.self) { index in
                let isThere = index < left, turn = Angle.degrees(Double(index) * 60)
                petal { $0.stroke(GamePalette.petalEdge.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4])) }
                    .opacity(isThere ? 0 : 1)
                    .rotationEffect(turn)
                petal { shape in shape.fill(GamePalette.petal).overlay { shape.stroke(GamePalette.petalEdge, lineWidth: 1.2) } }
                    .rotationEffect(turn)
                    .modifier(Falling(progress: isThere ? 0 : 1, side: index % 2 == 0 ? 1 : -1, height: size, isQuiet: reduceMotion))
                    .animation(isThere ? nil : .easeIn(duration: reduceMotion ? 0.15 : 0.75), value: isThere)
            }
            Circle().fill(GamePalette.petalEdge).frame(width: size * 0.26, height: size * 0.26)
            Circle().fill(GamePalette.petal.opacity(0.55)).frame(width: size * 0.16, height: size * 0.16)
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: L10n.format("%lld petals", left)))
        .accessibilityIdentifier("guess.flower")
    }

    private func petal(@ViewBuilder _ draw: (Petal) -> some View) -> some View {
        draw(Petal()).frame(width: size * 0.28, height: size * 0.42).offset(y: -size * 0.27)
    }

    private struct Falling: ViewModifier, Animatable {
        var progress: Double
        let side: Double
        let height: CGFloat
        let isQuiet: Bool
        var animatableData: Double {
            get { progress }
            set { progress = newValue }
        }

        func body(content: Content) -> some View {
            content
                .rotationEffect(.degrees(isQuiet ? 0 : progress * 130 * side))
                .offset(x: isQuiet ? 0 : sin(progress * 5) * 26 * side, y: isQuiet ? 0 : progress * height * 1.5)
                .opacity(progress < 0.65 ? 1 : max(0, 1 - (progress - 0.65) / 0.35))
        }
    }
}

// MARK: Keyboards

/// A keyboard with real keys works without a switch.
private struct LetterKeys: ViewModifier {
    let isOn: Bool
    let onLetter: (Character) -> Void
    @FocusState private var hasFocus: Bool

    func body(content: Content) -> some View {
        content
            .focusable(isOn)
            .focusEffectDisabled()
            .focused($hasFocus)
            .onKeyPress(phases: .down) { press in
                guard isOn, let letter = press.characters.first, letter.isLetter, press.modifiers.isDisjoint(with: [.command, .control]) else { return .ignored }
                onLetter(letter)
                return .handled
            }
            .onAppear { hasFocus = isOn }
    }
}

/// The keyboard of the phone without a field that is seen. A sign counts when it is finished; a right one at once.
struct PhoneKeyboard: UIViewRepresentable {
    let language: String
    let needed: Set<Character>
    let alphabet: GuessAlphabet
    let onLetter: (Character) -> Void
    let onLack: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> LanguageField {
        let field = LanguageField()
        field.language = language
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.autocapitalizationType = .none
        field.inlinePredictionType = .no
        field.smartQuotesType = .no
        field.tintColor = .clear
        field.textColor = .clear
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed), for: .editingChanged)
        let lacks = !field.hasOwnMode
        Task { @MainActor in onLack(lacks) }
        return field
    }

    func updateUIView(_ field: LanguageField, context: Context) { context.coordinator.parent = self }

    static func dismantleUIView(_ field: LanguageField, coordinator: Coordinator) {
        coordinator.pending?.cancel()
        field.resignFirstResponder()
    }

    final class LanguageField: UITextField {
        var language = ""

        private var ownMode: UITextInputMode? {
            let code = Locale(identifier: language).language.languageCode
            return UITextInputMode.activeInputModes.first { mode in
                mode.primaryLanguage.map { Locale(identifier: $0).language.languageCode == code } == true
            }
        }

        /// A field takes the keyboard only once it is on the screen.
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            Task { @MainActor in _ = becomeFirstResponder() }
        }

        var hasOwnMode: Bool { language.isEmpty || ownMode != nil }
        override var textInputMode: UITextInputMode? { ownMode ?? super.textInputMode }
        /// The system keeps the last keyboard for this field apart from others.
        override var textInputContextIdentifier: String? { "flipabulary.guess." + language }
    }

    @MainActor
    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: PhoneKeyboard
        var pending: Task<Void, Never>?

        init(_ parent: PhoneKeyboard) { self.parent = parent }

        @objc func changed(_ field: UITextField) {
            pending?.cancel()
            let text = Array(field.text ?? "")
            guard !text.isEmpty else { return }
            let isBeingMade = field.markedTextRange != nil
            // A right sign counts even while it is being put together.
            if isBeingMade || text.count == 1, let right = text.first(where: { parent.alphabet.key(for: $0).map(parent.needed.contains) == true }) {
                field.text = ""
                return parent.onLetter(right)
            }
            // Only whole signs are put together. A letter of an alphabet counts at once, whatever the keyboard makes of it.
            let canGrow = text.last.map(parent.alphabet.canGrow) == true
            if !parent.alphabet.isBank, !canGrow, text.contains(where: \.isLetter) { return take(field) }
            guard !isBeingMade || !parent.alphabet.isBank else { return }
            guard canGrow else { return take(field) }
            // A sign is finished when the next one begins or nothing follows.
            if text.count > 1 {
                text.dropLast().filter(isWhole).forEach(parent.onLetter)
                field.text = String(text.last!)
            }
            pending = Task { [weak field] in
                try? await Task.sleep(for: .seconds(1.3))
                guard !Task.isCancelled, let field else { return }
                take(field)
            }
        }

        private func isWhole(_ letter: Character) -> Bool { !(0x3130...0x318F).contains(letter.unicodeScalars.first?.value ?? 0) }

        private func take(_ field: UITextField) {
            let letters = Array(field.text ?? "").filter(isWhole)
            // Half a syllable waits for the rest.
            guard !letters.isEmpty || WordSearchGrid.Script(field.text?.last ?? " ") == nil else { return }
            if !letters.isEmpty { field.text = "" }
            letters.forEach(parent.onLetter)
        }

        func textFieldShouldReturn(_ field: UITextField) -> Bool {
            pending?.cancel()
            take(field)
            return false
        }
    }
}

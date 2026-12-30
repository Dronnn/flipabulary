import SwiftUI

/// Keeps a card swipe on the axis chosen when the gesture starts. Re-checking
/// the dominant axis on every update makes the card stall at the centre when
/// the swipe reverses direction.
struct SwipeAxisLock {
    /// The answer a finished swipe gives, or nil when the card should go back.
    static func grade(translation: CGSize, predictedWidth: CGFloat, threshold: CGFloat) -> ReviewGrade? {
        let actual = translation.width
        // Past the threshold the card already shows an answer. Pulling it back at the last moment must not
        // record the opposite one.
        if abs(actual) >= threshold, actual * predictedWidth < 0 { return nil }
        let width = abs(predictedWidth) > abs(actual) ? predictedWidth : actual
        guard abs(width) >= threshold, abs(width) > abs(translation.height) else { return nil }
        return width > 0 ? .good : .again
    }

    enum Axis {
        case horizontal, vertical
    }

    private(set) var axis: Axis?
    private let activationDistance: CGFloat = 8

    mutating func tracksHorizontal(_ translation: CGSize) -> Bool {
        if axis == nil {
            let horizontal = abs(translation.width)
            let vertical = abs(translation.height)
            guard horizontal >= activationDistance || vertical >= activationDistance else {
                return false
            }
            axis = horizontal > vertical ? .horizontal : .vertical
        }
        return axis == .horizontal
    }

    mutating func reset() {
        axis = nil
    }
}

/// The card of a review: a tap turns it, a swipe to the side answers it.
struct ReviewCardView: View {
    @Environment(AppEnvironment.self) private var app
    let card: VocabularyCard
    let ladder: RepeatLadder
    let isRetry: Bool
    let translationFirst: Bool
    let showsBack: Bool
    let size: Face.Size
    /// An answer is on its way: the card flies off. When the answer could not be saved, it comes back.
    let isThrown: Bool
    let flip: () -> Void
    let answer: (ReviewGrade) -> Void
    /// The window of the dictionary lies over the card.
    let covered: (Bool) -> Void

    /// Only for a word that has an entry.
    @State private var term: String?
    @State private var showsDictionary = false
    @State private var speechProblem: SpeechProblem?
    @State private var offset: CGSize = .zero
    @State private var axis = SwipeAxisLock()
    @State private var isPastThreshold = false
    @GestureState private var isDragging = false

    private let threshold: CGFloat = 120

    typealias Face = CardFace<CardSoundButton?>
    private var wordSide: Face.Side { Face.Side(text: card.word, example: card.sourceExample, phonetic: card.phonetic, language: card.stack?.wordLanguageCode) }
    private var translationSide: Face.Side { Face.Side(text: card.translation, example: card.translatedExample, language: card.stack?.translationLanguageCode) }

    var body: some View {
        let front = translationFirst ? translationSide : wordSide
        let back = translationFirst ? wordSide : translationSide
        CardFace(
            front: front,
            back: back,
            translationFirst: translationFirst,
            stateTitle: stateTitle,
            ladder: ladder,
            showsBack: showsBack,
            partOfSpeech: card.partOfSpeech,
            size: size,
            sound: { heard.map { CardSoundButton(word: $0, problem: $speechProblem) } },
            lookUp: term == nil ? nil : { showsDictionary = true }
        )
        .swiped(by: offset, threshold: threshold)
        .onTapGesture(perform: flip)
        .simultaneousGesture(drag)
        .onChange(of: isThrown) { _, isThrown in
            if !isThrown { offset = .zero }
        }
        .onChange(of: isDragging) { _, isDragging in
            // The system took the finger away (a call, a resized window): the swipe never ends by itself.
            guard !isDragging, axis.axis != nil else { return }
            axis.reset()
            isPastThreshold = false
            putBack()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: showsBack ? "\(back.spoken()), \(front.spoken())" : front.spoken(phonetic: true)))
        .accessibilityHint(showsBack ? "Double tap to flip back. Use Again or Good to rate." : "Double tap to flip the card and show the answer.")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, flip)
        .accessibilityActions {
            if let heard, !translationFirst || showsBack {
                Button("Listen") { app.toggleVoice(heard, problem: $speechProblem) }
                if card.recording == nil || heard.choice == .apple { Button("Listen slowly") { app.toggleVoice(heard, slowly: true, problem: $speechProblem) } }
            }
            if term != nil, showsBack { Button("Show the dictionary entry") { showsDictionary = true } }
        }
        .accessibilityIdentifier("review.card")
        .task(id: card.word) {
            term = nil
            term = await SystemDictionary.term(for: card.word)
        }
        .dictionaryWindow(term, isPresented: $showsDictionary)
        .onChange(of: showsDictionary) { _, isOpen in covered(isOpen) }
        .speechProblem($speechProblem)
        .onChange(of: speechProblem == nil) { _, isGone in covered(!isGone) }
    }

    /// Nil when there is nothing to hear: no speaker then.
    private var heard: HeardWord? {
        let word = app.heard(card)
        switch app.voice.source(of: word) {
        // Without a voice for the language the button says how to get one.
        case .recording, .speech, .needsLanguage, .noVoice: return word
        case .silent, .nothing: return nil
        }
    }

    private var stateTitle: String {
        switch card.snapshot.lifecycle {
        case .new: isRetry ? "REPEAT · NEW" : "NEW CARD"
        case .learning: isRetry ? "REPEAT · LEARNING" : "LEARNING"
        case .learned: isRetry ? "REPEAT · LEARNED" : "LEARNED"
        }
    }

    // MARK: Swipe

    private var drag: some Gesture {
        DragGesture(minimumDistance: 12)
            .updating($isDragging) { _, isDragging, _ in isDragging = true }
            .onChanged { value in
                guard !isThrown, axis.tracksHorizontal(value.translation) else { return }
                offset = CGSize(width: value.translation.width, height: value.translation.height * 0.25)
                let isPast = abs(value.translation.width) >= threshold
                if isPast, !isPastThreshold { app.haptics.impact(value.translation.width > 0 ? .medium : .rigid) }
                isPastThreshold = isPast
            }
            .onEnded { value in
                let wasSideways = axis.axis == .horizontal
                axis.reset()
                isPastThreshold = false
                guard !isThrown else { return }
                guard wasSideways, let grade = SwipeAxisLock.grade(
                    translation: value.translation,
                    predictedWidth: value.predictedEndTranslation.width,
                    threshold: threshold
                ) else {
                    return putBack()
                }
                withAnimation(.easeOut(duration: 0.28)) { offset.width = grade == .good ? 900 : -900 }
                answer(grade)
            }
    }

    private func putBack() {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { offset = .zero }
    }
}

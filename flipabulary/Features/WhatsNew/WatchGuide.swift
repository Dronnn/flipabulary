import SwiftUI

/// Everything Flipabulary shows on the watch: a small one to try out, then each part with a picture.
/// The pictures are drawn by the same code as the watch app and its widgets.
struct WatchGuide: View {
    @Environment(AppEnvironment.self) private var app
    @State private var watch = WatchTryoutModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Your words on Apple Watch")
                    .font(AppFont.fieldValue())
                    .foregroundStyle(AppColor.textPrimary)
                Text("Cards that turn over, a word list and the words you choose. Free.")
                    .font(AppFont.body())
                    .foregroundStyle(AppColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            WatchTryout(watch: watch).frame(maxWidth: .infinity)
            if let card = watch.cards.first {
                inTheApp(card)
                WatchGuideHeading(title: "In the Smart Stack")
                WatchGuideStack(cards: watch.cards)
                WatchGuideHeading(title: "On the watch face", text: "Touch and hold the watch face, tap Edit and choose Flipabulary for a free place. This is what it can show:")
                WatchGuideFaces(cards: watch.cards)
            }
        }
        .task { await watch.load(app) }
    }

    @ViewBuilder
    private func inTheApp(_ card: WidgetCardSnapshot) -> some View {
        WatchGuideHeading(title: "In the app")
        WatchGuideRow(title: "Cards", text: "One word at a time. A tap turns the card, a swipe brings the next one.") {
            WatchGuideScreen { cardScreen(card, turns: 1) }
        }
        WatchGuideRow(title: "Listen", text: "The speaker reads the word aloud. The watch has to know the language of the stack: set it in the settings of the stack.") {
            WatchGuideScreen {
                cardScreen(card, turns: 0).overlay(alignment: .topTrailing) {
                    Image(systemName: "hand.tap.fill").font(.system(size: 40)).foregroundStyle(.white).shadow(radius: 6).offset(x: -4, y: 34)
                }
            }
        }
        WatchGuideRow(title: "Word list", text: "All words one under the other. The translations stay covered until you tap the eye.") {
            WatchGuideScreen {
                VStack(spacing: 6) {
                    WatchBar { WatchBarSymbol(name: WatchSymbol.cards) }.padding(.bottom, 2)
                    ForEach(watch.cards.prefix(3)) { WatchWordRow(card: $0, translationFirst: false, isOpen: $0.id != watch.cards[1].id) }
                }
                .frame(maxHeight: .infinity, alignment: .top)
                .overlay(alignment: .bottomTrailing) { WatchEye(isOpen: false).padding(6) }
            }
        }
        WatchGuideRow(
            title: "Choose words",
            text: "All words, one stack or a set of your own. Only the difficult ones or those waiting for review, in order or shuffled."
        ) {
            WatchGuideScreen {
                VStack(spacing: 6) {
                    WatchBar { Color.clear.frame(width: 32, height: 32) }
                    WatchChoiceRow(title: Text("All words"), count: nil, isChosen: true) {}
                    ForEach(watch.stacks.prefix(2), id: \.name) { stack in
                        WatchChoiceRow(title: Text(verbatim: stack.name), count: stack.count, isChosen: false) {}
                    }
                    WatchChoiceRow(title: Text("Difficult"), count: nil, isChosen: false) {}
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        WatchGuideRow(
            title: "Two fingers",
            text: "If your watch knows the double tap, tap thumb and index finger together twice: the card turns, then the next one comes."
        ) {
            WatchGuideScreen {
                cardScreen(card, turns: 0).overlay {
                    Image(systemName: "hand.pinch.fill").font(.system(size: 54)).foregroundStyle(.white).shadow(radius: 6).offset(x: 44, y: 56)
                }
            }
        }
    }

    private func cardScreen(_ card: WidgetCardSnapshot, turns: Int) -> some View {
        VStack(spacing: 8) {
            WatchBar { WatchBarSymbol(name: "list.bullet") } trailing: { WatchBarSymbol(name: WatchSymbol.listen) }
            WatchCardView(card: card, example: watch.examples[card.id], translationFirst: false, turns: turns, isDimmed: false)
            WatchChip(position: 1, count: watch.cards.count)
        }
        .padding(.bottom, 12)
    }
}

/// The page in the settings, for whoever wants to look again.
struct WatchGuideView: View {
    var body: some View {
        ScrollView {
            WatchGuide()
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity)
                .padding(20)
        }
        .pageBackground()
        .navigationTitle(Text(verbatim: "Apple Watch"))
        .navigationBarTitleDisplayMode(.large)
    }
}

struct WatchGuideHeading: View {
    let title: LocalizedStringKey
    var text: LocalizedStringKey?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(AppFont.font(20, .bold))
                .foregroundStyle(AppColor.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if let text {
                Text(text)
                    .font(AppFont.body())
                    .foregroundStyle(AppColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, 8)
    }
}

/// A picture and what it is. With very large text the words stand below.
private struct WatchGuideRow<Picture: View>: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let title: LocalizedStringKey
    let text: LocalizedStringKey
    @ViewBuilder let picture: Picture

    var body: some View {
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 16))
        layout {
            picture
                .environment(\.colorScheme, .dark)
                .environment(\.dynamicTypeSize, .large)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(AppFont.fieldValue()).foregroundStyle(AppColor.textPrimary)
                Text(text).font(AppFont.body()).foregroundStyle(AppColor.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("watchGuide.row")
    }
}

/// A screen of the watch app, made small.
private struct WatchGuideScreen<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(.horizontal, 8)
            .frame(width: 198, height: 236)
            .shrunk(to: 0.62, from: CGSize(width: 198, height: 236))
            .background(.black)
            .clipShape(.rect(cornerRadius: 27, style: .continuous))
            .padding(4)
            .background(Color(white: 0.27), in: .rect(cornerRadius: 31, style: .continuous))
    }
}

/// The card in the Smart Stack. It turns and goes on here too.
private struct WatchGuideStack: View {
    @Environment(AppEnvironment.self) private var app
    let cards: [WidgetCardSnapshot]
    @State private var index = 0
    @State private var turns = 0

    var body: some View {
        let card = cards[index % cards.count]
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Button {
                    app.haptics.impact()
                    turns += 1
                } label: { WatchTurningWord(card: card, turns: turns).id(card.id) }
                    .accessibilityLabel(Text(verbatim: turns % 2 == 1 ? "\(card.word), \(card.translation)" : card.word))
                    .accessibilityHint("Turn over")
                    .accessibilityIdentifier("watchGuide.stack")
                Button { (index, turns) = (index + 1, 0) } label: { WatchNextSymbol(ink: WatchColor.ink) }
                    .accessibilityLabel("Next")
                    .accessibilityIdentifier("watchGuide.next")
            }
            .buttonStyle(.plain)
            .foregroundStyle(WatchColor.ink)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(width: 204, height: 92)
            .background(WatchColor.tile(card.id), in: .rect(cornerRadius: 26, style: .continuous))
            .padding(14)
            .frame(maxWidth: .infinity)
            .background(.black, in: .rect(cornerRadius: 28, style: .continuous))
            .environment(\.dynamicTypeSize, .large)
            Text("Turn the crown up on the watch face. A tap turns the card, the arrow brings the next word.")
                .font(AppFont.body())
                .foregroundStyle(AppColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Every kind of complication. The words are the learner's own, the numbers are examples.
private struct WatchGuideFaces: View {
    let cards: [WidgetCardSnapshot]

    private static let waiting = 12
    private static let done = 0.6
    private static let learned = 0.64
    private static let week = zip([8, 14, 5, 17, 12, 20, 18], 0...).map { (day: Calendar.current.date(byAdding: .day, value: $1 - 6, to: .now) ?? .now, answers: $0) }
    /// Letters along an edge are set one by one, which not every script allows. So this word is always the same.
    private static let edgeWord = OnboardingSample.cards[0]
    /// With the translation when both fit into the picture.
    private static var edgeLine: String {
        let line = "\(edgeWord.word) - \(edgeWord.translation)"
        return line.count < 20 ? line : edgeWord.word
    }

    private var card: WidgetCardSnapshot { cards[0] }
    private var short: WidgetCardSnapshot { cards.min { $0.word.count < $1.word.count } ?? card }

    var body: some View {
        large
        round
        edges
    }

    @ViewBuilder
    private var large: some View {
        WatchGuideRow(title: "Word and translation", text: "A new word every half hour. A tap opens its card.") {
            place { WatchFaceWord(card: card, note: "1/\(cards.count)") }
        }
        WatchGuideRow(title: "Word only", text: "Try to remember the translation. A tap opens the card with the answer.") {
            place { WatchFaceWord(card: cards[1], showsTranslation: false, note: "2/\(cards.count)") }
        }
        WatchGuideRow(title: "Two words", text: "Two words with their translations.") {
            place { WatchTwoWords(cards: Array(cards.prefix(2))) }
        }
        WatchGuideRow(title: "Waiting for review", text: "How many words are waiting, and your answers of the last seven days.") {
            place { WatchWeek(waiting: Self.waiting, caption: Text("waiting"), week: Self.week) }
        }
    }

    @ViewBuilder
    private var round: some View {
        WatchGuideRow(title: "A word in a circle", text: "For a small round place.") {
            panel { circle { WatchShortWord(word: short.word) } }
        }
        WatchGuideRow(title: "A number in a circle", text: "How many words are waiting. A check mark when everything is reviewed.") {
            panel {
                HStack(spacing: 10) {
                    circle {
                        VStack(spacing: -1) {
                            Image(systemName: WatchSymbol.cards).font(.system(size: 12)).foregroundStyle(WatchColor.accent)
                            number(Self.waiting, 20)
                        }
                    }
                    circle { Image(systemName: "checkmark").font(.system(size: 22, weight: .bold)).foregroundStyle(WatchColor.success) }
                }
            }
        }
        WatchGuideRow(title: "Learned", text: "How many of your words are learned.") {
            panel {
                circle {
                    WatchRing(value: Self.learned, color: WatchColor.success)
                    Text(Self.learned, format: .percent.precision(.fractionLength(0))).font(WatchFont.font(13, .bold)).foregroundStyle(WatchColor.text)
                }
            }
        }
    }

    @ViewBuilder
    private var edges: some View {
        WatchGuideRow(title: "A circle with a line", text: "On faces with a round edge: the number, a ring for what is done today and a word along the edge.") {
            panel {
                ZStack {
                    EdgeText(text: Self.edgeLine, radius: 126).position(x: 64, y: 144)
                    circle {
                        WatchRing(value: Self.done, color: WatchColor.accent)
                        number(Self.waiting, 17)
                    }
                    .position(x: 64, y: 62)
                }
            }
        }
        WatchGuideRow(title: "A number in the corner", text: "How many words are waiting. The arc shows how much is done today.") {
            corner { number(Self.waiting, 24) } edge: {
                ZStack {
                    arc(1).stroke(WatchColor.track, style: .init(lineWidth: 6, lineCap: .round))
                    arc(Self.done).stroke(WatchColor.accent, style: .init(lineWidth: 6, lineCap: .round))
                }
                .frame(width: 212, height: 212)
            }
        }
        WatchGuideRow(title: "A word in the corner", text: "The word runs along the edge.") {
            corner { Image(systemName: WatchSymbol.cards).font(.system(size: 24)).foregroundStyle(WatchColor.accent) } edge: {
                EdgeText(text: Self.edgeWord.word, radius: 106, middle: .degrees(-45))
            }
        }
        WatchGuideRow(title: "One line", text: "Word and translation above the time.") {
            panel {
                VStack(spacing: 2) {
                    HStack(spacing: 4) {
                        Image(systemName: WatchSymbol.cards).font(.system(size: 9)).foregroundStyle(WatchColor.accent)
                        Text(verbatim: "\(short.word) - \(short.translation)").font(WatchFont.font(12, .semibold)).lineLimit(1).minimumScaleFactor(0.6)
                    }
                    Text(Date.now, format: .dateTime.hour().minute()).font(WatchFont.font(34, .medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                }
                .foregroundStyle(WatchColor.text)
                .padding(.horizontal, 10)
            }
        }
    }

    // MARK: Places on the watch face

    /// The large place, as wide as the face.
    private func place(@ViewBuilder _ content: () -> some View) -> some View {
        let size = CGSize(width: 172, height: 66)
        return panel { content().frame(width: size.width, height: size.height).shrunk(to: 0.66, from: size) }
    }

    private func panel(@ViewBuilder _ content: () -> some View) -> some View {
        content().frame(width: 128, height: 92).background(.black).clipShape(.rect(cornerRadius: 22, style: .continuous))
    }

    private func circle(@ViewBuilder _ content: () -> some View) -> some View {
        ZStack {
            Circle().fill(.white.opacity(0.14))
            content()
        }
        .frame(width: 50, height: 50)
    }

    /// The upper left corner of a face with a round dial.
    private func corner(@ViewBuilder _ content: () -> some View, @ViewBuilder edge: () -> some View) -> some View {
        panel {
            ZStack {
                Circle().stroke(WatchColor.track.opacity(0.5), lineWidth: 1).frame(width: 176, height: 176).position(x: 136, y: 128)
                edge().position(x: 136, y: 128)
                content().position(x: 34, y: 30)
            }
        }
    }

    private func arc(_ value: Double) -> some Shape {
        Circle().trim(from: 0, to: value * 0.14).rotation(.degrees(-160))
    }

    private func number(_ value: Int, _ size: CGFloat) -> some View {
        Text(verbatim: "\(value)").font(WatchFont.font(size, .bold)).foregroundStyle(WatchColor.text)
    }
}

/// Letters around a center, as the watch sets them along the edge of a dial.
private struct EdgeText: View {
    let text: String
    let radius: CGFloat
    var middle = Angle.zero

    var body: some View {
        let font = UIFont.systemFont(ofSize: 12, weight: .semibold)
        let widths = text.map { (String($0) as NSString).size(withAttributes: [.font: font]).width + 0.6 }
        let whole = widths.reduce(0, +)
        ZStack {
            ForEach(Array(text.enumerated()), id: \.offset) { index, letter in
                let before = widths.prefix(index).reduce(0, +) + widths[index] / 2 - whole / 2
                Text(verbatim: String(letter)).font(WatchFont.font(12, .semibold)).foregroundStyle(WatchColor.text)
                    .fixedSize()
                    .offset(y: -radius)
                    .rotationEffect(.radians(before / radius) + middle)
            }
        }
        .frame(width: 1, height: 1)
    }
}

private extension View {
    func shrunk(to scale: CGFloat, from size: CGSize) -> some View {
        scaleEffect(scale).frame(width: size.width * scale, height: size.height * scale)
    }
}

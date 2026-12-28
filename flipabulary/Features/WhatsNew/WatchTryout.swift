import SwiftUI

/// The watch app in small, with the learner's own words: everything on it works.
/// Below it stands what to try next. Nothing has to be done in this order.
struct WatchTryout: View {
    let watch: WatchTryoutModel

    var body: some View {
        VStack(spacing: 14) {
            Text("Try it right here")
                .font(AppFont.fieldValue())
                .foregroundStyle(AppColor.accentStrong)
            WatchTryoutCase(watch: watch)
            hint
        }
    }

    private var hint: some View {
        let hint = watch.hint
        return HStack(spacing: 10) {
            Image(systemName: hint?.icon ?? "checkmark.circle.fill")
                .foregroundStyle(hint == nil ? AppColor.success : AppColor.accentStrong)
                .accessibilityHidden(true)
            Text(hint?.text ?? "That is how it works on your watch")
                .foregroundStyle(AppColor.textPrimary)
                .multilineTextAlignment(.leading)
        }
        .font(AppFont.body())
        .id(hint)
        .transition(.opacity)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 48)
        .background(AppColor.accentSoft, in: .rect(cornerRadius: 16, style: .continuous))
        .animation(.easeInOut(duration: 0.25), value: hint)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("whatsNew.hint")
    }
}

@MainActor
@Observable
final class WatchTryoutModel {
    enum Screen { case cards, list, face }

    /// What can be tried, in the order in which it is suggested.
    enum Hint: CaseIterable {
        case turn, swipe, list, crown, eye, press, word

        var screens: [Screen] {
            switch self {
            case .turn, .swipe, .list: [.cards]
            case .crown, .eye: [.list]
            case .press: [.cards, .list]
            case .word: [.face]
            }
        }

        var icon: String {
            switch self {
            case .turn, .word: "hand.tap.fill"
            case .swipe: "hand.draw.fill"
            case .list: "list.bullet"
            case .crown: "digitalcrown.arrow.counterclockwise.fill"
            case .eye: "eye.fill"
            case .press: "digitalcrown.press.fill"
            }
        }

        var text: LocalizedStringKey {
            switch self {
            case .turn: "Tap the card to turn it over"
            case .swipe: "Swipe the card to the left"
            case .list: "Open the word list"
            case .crown: "Turn the crown to scroll"
            case .eye: "Tap the eye to see the translations"
            case .press: "Press the crown to see the watch face"
            case .word: "Tap the word to open its card"
            }
        }
    }

    private(set) var cards: [WidgetCardSnapshot] = []
    private(set) var examples: [UUID: String] = [:]
    private(set) var stacks: [(name: String, count: Int)] = []
    private(set) var step = 0
    private(set) var turns = 0
    private(set) var screen = Screen.cards
    private(set) var opened: Set<UUID> = []
    private(set) var opensAll = false
    private var tried: Set<Hint> = []

    /// The next thing not tried yet that this screen can do.
    var hint: Hint? { Hint.allCases.first { !tried.contains($0) && $0.screens.contains(screen) } }

    var card: WidgetCardSnapshot? { cards.isEmpty ? nil : cards[step % cards.count] }
    var neighbours: [(step: Int, card: WidgetCardSnapshot)] {
        cards.isEmpty ? [] : (max(step - 1, 0)...step + 1).map { ($0, cards[$0 % cards.count]) }
    }

    /// The learner's first words. With fewer than three there is nothing to swipe or scroll: then sample words.
    func load(_ app: AppEnvironment) async {
        guard cards.isEmpty else { return }
        let store = app.maintenance.snapshotStore
        let own = await Task.detached { store.load() }.value
        let words = own?.cards(of: .all) ?? []
        let snapshot = own.flatMap { words.count > 2 ? $0 : nil } ?? .sample
        cards = Array((snapshot.cards(of: .all) ?? []).prefix(12))
        stacks = snapshot.stacks.filter { !$0.cards.isEmpty }.map { ($0.name, $0.cards.count) }
        for card in cards { examples[card.id] = app.library.card(id: card.id)?.sourceExample.nonBlank }
    }

    func turn() {
        turns += 1
        tried.insert(.turn)
    }

    func goOn() { go(to: step + 1) }
    func goBack() { go(to: step - 1) }

    private func go(to step: Int) {
        guard step >= 0 else { return }
        (self.step, turns) = (step, 0)
        tried.insert(.swipe)
    }

    func openList() {
        (screen, opened) = (.list, [])
        tried.insert(.list)
    }

    func openCards() {
        (screen, turns) = (.cards, 0)
    }

    /// From the watch face.
    func openWord() {
        openCards()
        tried.insert(.word)
    }

    func pressCrown() {
        guard screen != .face else { return openCards() }
        screen = .face
        tried.insert(.press)
    }

    func scrolled() { tried.insert(.crown) }

    func toggle(_ id: UUID) {
        if !opensAll { opened.formSymmetricDifference([id]) }
    }

    func toggleAll() {
        opened = []
        opensAll.toggle()
        tried.insert(.eye)
    }
}

/// The watch itself: case, crown and screen.
private struct WatchTryoutCase: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let watch: WatchTryoutModel

    /// How far the crown was turned, in points of the finger.
    @State private var crown: CGFloat = 0
    @State private var lastDrag: CGFloat?
    @State private var isPressed = false
    @State private var list = ScrollPosition()
    @State private var listOffset: CGFloat = 0
    @State private var listEnd: CGFloat = 0
    @State private var isMoving = false

    private static let metal = Color(white: 0.27)

    var body: some View {
        screen
            .frame(width: 198, height: 236)
            .background(.black)
            .clipShape(.rect(cornerRadius: 42, style: .continuous))
            .padding(9)
            .background(.black, in: .rect(cornerRadius: 51, style: .continuous))
            .padding(5)
            .background(Self.metal, in: .rect(cornerRadius: 56, style: .continuous))
            .overlay(alignment: .topTrailing) { crownButton.offset(x: 27, y: 48) }
            .environment(\.colorScheme, .dark)
            .environment(\.dynamicTypeSize, .large)
    }

    private var screen: some View {
        ZStack {
            switch watch.screen {
            case .cards: cards.transition(.opacity)
            case .list: words.transition(.opacity)
            case .face: face.transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: watch.screen)
    }

    // MARK: Cards

    private var cards: some View {
        VStack(spacing: 8) {
            bar("list.bullet", "Word list", id: "whatsNew.list", beckons: watch.hint == .list, action: watch.openList)
            WatchCardPager(
                cards: watch.neighbours, step: watch.step, turns: watch.turns, examples: watch.examples, isMoving: $isMoving,
                turn: { app.haptics.impact(); watch.turn() }, goOn: watch.goOn, goBack: watch.goBack
            )
            .accessibilityIdentifier("whatsNew.card")
            WatchChip(position: watch.cards.isEmpty ? 0 : watch.step % watch.cards.count + 1, count: watch.cards.count)
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 12)
    }

    // MARK: List

    private var words: some View {
        ScrollView {
            VStack(spacing: 6) {
                ForEach(watch.cards) { card in
                    WatchWordRow(card: card, translationFirst: false, isOpen: watch.opensAll || watch.opened.contains(card.id))
                        .onTapGesture { withAnimation(.easeInOut(duration: 0.2)) { watch.toggle(card.id) } }
                }
            }
            .padding(.bottom, 56)
        }
        .scrollIndicators(.hidden)
        .scrollPosition($list)
        .onScrollGeometryChange(for: [CGFloat].self) { list in
            // Counted from the first row, which begins under the bar.
            [list.contentOffset.y + list.contentInsets.top, max(0, list.contentSize.height + list.contentInsets.top - list.containerSize.height)]
        } action: { _, new in
            (listOffset, listEnd) = (new[0], new[1])
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            bar(WatchSymbol.cards, "Cards", id: "whatsNew.cards", beckons: false, action: watch.openCards)
                .padding(.bottom, 8)
                .background(LinearGradient(colors: [.black, .black, .black.opacity(0)], startPoint: .top, endPoint: .bottom))
        }
        .padding(.horizontal, 8)
        .overlay(alignment: .bottomTrailing) {
            Button { withAnimation(.easeInOut(duration: 0.2)) { watch.toggleAll() } } label: {
                WatchEye(isOpen: watch.opensAll).beckoning(watch.hint == .eye)
            }
            .buttonStyle(.plain)
            .padding(14)
            .accessibilityLabel(watch.opensAll ? "Hide translations" : "Show translations")
            .accessibilityIdentifier("whatsNew.eye")
        }
    }

    // MARK: Watch face

    private var face: some View {
        VStack(alignment: .leading, spacing: 0) {
            TimelineView(.everyMinute) { time in
                VStack(alignment: .leading, spacing: 0) {
                    Text(time.date, format: .dateTime.weekday(.abbreviated).day()).font(WatchFont.font(17, .semibold)).foregroundStyle(WatchColor.accent)
                    Text(time.date, format: .dateTime.hour().minute()).font(WatchFont.font(58, .medium)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.5).foregroundStyle(WatchColor.text)
                }
            }
            Spacer(minLength: 0)
            if let card = watch.card {
                Button(action: watch.openWord) {
                    HStack(spacing: 7) {
                        Capsule().fill(WatchColor.tile(card.id)).frame(width: 4, height: 44)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(verbatim: card.word).font(WatchFont.font(18, .bold))
                            Text(verbatim: card.translation).font(WatchFont.font(16, .medium))
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .foregroundStyle(WatchColor.text)
                        Spacer(minLength: 0)
                    }
                    .padding(8)
                    .contentShape(.rect)
                    .beckoning(watch.hint == .word, corner: 16)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("whatsNew.word")
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 24)
        .padding(.bottom, 26)
    }

    // MARK: Parts

    private func bar(_ icon: String, _ title: LocalizedStringKey, id: String, beckons: Bool, action: @escaping () -> Void) -> some View {
        WatchBar {
            Button(action: action) { WatchBarSymbol(name: icon).beckoning(beckons).padding(6).contentShape(.rect) }
                .buttonStyle(.plain)
                .padding(-6)
                .accessibilityLabel(title)
                .accessibilityIdentifier(id)
        }
    }

    private var crownButton: some View {
        Canvas { context, size in
            var y = crown.truncatingRemainder(dividingBy: 5) - 5
            while y < size.height + 5 {
                context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1.5)), with: .color(.black.opacity(0.5)))
                y += 5
            }
        }
        .frame(width: 13, height: 46)
        .background(LinearGradient(colors: [Color(white: 0.2), Color(white: 0.55), Color(white: 0.2)], startPoint: .top, endPoint: .bottom))
        .clipShape(.rect(cornerRadius: 5, style: .continuous))
        .offset(x: isPressed ? -3 : 0)
        .beckoning(watch.hint == .crown || watch.hint == .press, corner: 9)
        // Wide enough for a finger.
        .padding(.leading, 14)
        .padding(.trailing, 20)
        .padding(.vertical, 10)
        .contentShape(.rect)
        .highPriorityGesture(crownGesture)
        .accessibilityElement()
        .accessibilityLabel("Digital Crown")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { watch.pressCrown() }
        .accessibilityAdjustableAction { turnCrown(by: $0 == .increment ? -40 : 40) }
        .accessibilityIdentifier("whatsNew.crown")
    }

    /// A short touch presses the crown, a finger that moves turns it.
    private var crownGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { drag in
                let way = drag.translation.height
                if lastDrag == nil, abs(way) < 5 { return isPressed = true }
                isPressed = false
                turnCrown(by: way - (lastDrag ?? 0))
                lastDrag = way
            }
            .onEnded { _ in
                if lastDrag == nil { app.haptics.impact(.medium); watch.pressCrown() }
                (lastDrag, isPressed) = (nil, false)
            }
    }

    private func turnCrown(by way: CGFloat) {
        let notch = Int(crown / 12)
        crown += way
        guard watch.screen == .list else { return }
        // The words follow the finger, as on the watch: upwards brings the next ones.
        let goal = min(max(0, listOffset - way * 2.5), listEnd)
        guard goal != listOffset else { return }
        list.scrollTo(y: goal)
        if Int(crown / 12) != notch { app.haptics.selection() }
        watch.scrolled()
    }
}

/// The upper line of the watch app: a button and the time.
struct WatchBar<Leading: View>: View {
    @ViewBuilder let leading: Leading

    var body: some View {
        HStack(alignment: .top) {
            leading
            Spacer()
            TimelineView(.everyMinute) { time in
                Text(time.date, format: .dateTime.hour().minute()).font(WatchFont.font(15, .medium)).foregroundStyle(.white)
            }
            .padding(.top, 3)
            .padding(.trailing, 8)
            .accessibilityHidden(true)
        }
        .padding(.leading, 6)
        .padding(.top, 14)
    }
}

struct WatchBarSymbol: View {
    let name: String

    var body: some View {
        Image(systemName: name).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
            .frame(width: 32, height: 32)
            .background(.white.opacity(0.16), in: .circle)
    }
}

/// Which words, and where one stands among them.
struct WatchChip: View {
    let position: Int
    let count: Int

    var body: some View {
        HStack(spacing: 6) {
            Text("All words")
            Text(verbatim: "\(position)/\(count)").monospacedDigit()
        }
        .font(WatchFont.font(13, .semibold))
        .foregroundStyle(WatchColor.text)
        .lineLimit(1)
        .padding(.horizontal, 14)
        .frame(height: 28)
        .background(.white.opacity(0.13), in: .capsule)
        .accessibilityHidden(true)
    }
}

private extension View {
    /// A soft ring around what is to be tried next.
    @ViewBuilder
    func beckoning(_ isOn: Bool, corner: CGFloat = 40) -> some View {
        overlay { if isOn { BeckoningRing(corner: corner).allowsHitTesting(false).accessibilityHidden(true) } }
    }
}

private struct BeckoningRing: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let corner: CGFloat

    var body: some View {
        let ring = RoundedRectangle(cornerRadius: corner, style: .continuous).stroke(WatchColor.accent, lineWidth: 2.5)
        if reduceMotion { ring.padding(-4) } else {
            ring.phaseAnimator([false, true]) { ring, isWide in
                ring.padding(isWide ? -7 : -1).opacity(isWide ? 0.15 : 1)
            } animation: { _ in .easeInOut(duration: 0.8) }
        }
    }
}

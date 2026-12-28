import Observation
import SwiftUI
import WatchKit
import WidgetKit

/// Why there are no cards to show.
enum WatchEmptyState: Equatable {
    /// The phone is sending the words.
    case coming
    /// The phone does not answer.
    case openPhone
    /// The chosen stack or set is empty, others are not.
    case emptySource
    case noWords, sourceDeleted, nothingWaiting, nothingDifficult
}

@MainActor
@Observable
final class WatchModel {
    private struct Place: Codable {
        var round = 0
        var cardID: UUID?
    }

    private(set) var words: WatchCopy?
    private(set) var empty: WatchEmptyState?
    private(set) var step = 0
    /// Counts the turns of the card: it always turns on in the same direction.
    private(set) var turns = 0
    /// The last moment when the phone said these are its words.
    private(set) var checked: Date?
    private var deck = WatchDeck([], order: .inOrder)

    var choice: WatchChoice {
        didSet {
            guard choice != oldValue else { return }
            WatchStore.write(choice, .choice)
            var sides = oldValue
            sides.translationFirst = choice.translationFirst
            // The other side first: the cards stay where they are.
            if sides == choice { return cover() }
            step = 0
            arrange(at: Place(cardID: choice.source == oldValue.source ? card?.id : nil))
            // The widgets follow only the stack or the set.
            if choice.source != oldValue.source { WidgetCenter.shared.reloadAllTimelines() }
        }
    }

    var showsList: Bool { didSet { WatchStore.write(showsList, .showsList) } }
    var opensAll: Bool { didSet { WatchStore.write(opensAll, .opensAll) } }

    @ObservationIgnored private var receiver: WatchReceiver?
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var nextChange: Task<Void, Never>?

    var locale: Locale { words?.snapshot.languageCode.map(Locale.init(identifier:)) ?? .autoupdatingCurrent }
    var count: Int { deck.count }
    var position: Int { deck.count > 0 ? step % deck.count + 1 : 0 }
    var showsBack: Bool { turns % 2 == 1 }
    private(set) var card: WidgetCardSnapshot?
    /// The card before, this one and the next.
    private(set) var neighbours: [(step: Int, card: WidgetCardSnapshot)] = []
    /// The words of the round, for the list.
    private(set) var round: [WidgetCardSnapshot] = []

    init() {
        choice = WatchStore.read(.choice) ?? WatchChoice()
        showsList = WatchStore.read(.showsList) ?? false
        opensAll = WatchStore.read(.opensAll) ?? false
        checked = WatchStore.read(.checked)
        words = WatchStore.loadWords()
        #if DEBUG
        if WatchDebug.isDemo {
            words = .demo
            (choice, showsList, opensAll) = (WatchChoice(), WatchDebug.shows("list") || WatchDebug.shows("open"), WatchDebug.shows("open"))
        }
        #endif
        arrange(at: WatchStore.read(.place) ?? Place())
        #if DEBUG
        if let step = WatchDebug.step { show(step: step) }
        if WatchDebug.shows("back") { turn() }
        if let state = WatchDebug.empty { empty = state }
        #endif
        receiver = WatchReceiver(
            received: { [weak self] in self?.receive($0) },
            checked: { [weak self] in self?.confirm($0) },
            refused: { [weak self] in self?.phoneIsSilent() }
        )
    }

    // MARK: Words from the phone

    func becameActive() {
        // The file could not be read before the watch was unlocked for the first time.
        if words == nil, !WatchDebug.isDemo, let stored = WatchStore.loadWords() { receive(stored) }
        askPhone()
        // What is waiting follows from the clock.
        if choice.words == .due { arrange(at: place) }
    }

    private func askPhone() {
        if WatchDebug.isDemo { return }
        receiver?.ask()
        guard words == nil, waiting == nil else { return }
        empty = .coming
        waiting = Task { [weak self] in
            try? await Task.sleep(for: .seconds(30))
            if !Task.isCancelled { self?.phoneIsSilent() }
        }
    }

    private func phoneIsSilent() {
        waiting?.cancel()
        waiting = nil
        if words == nil { empty = .openPhone }
    }

    private func receive(_ copy: WatchCopy) {
        waiting?.cancel()
        waiting = nil
        let place = place
        words = copy
        confirm(copy.snapshot.generatedAt)
        arrange(at: place)
    }

    private func confirm(_ date: Date) {
        guard date > checked ?? .distantPast else { return }
        checked = date
        WatchStore.write(date, .checked)
    }

    // MARK: Cards

    private var place: Place { Place(round: count > 0 ? step / count : 0, cardID: card?.id ?? (WatchStore.read(.place) as Place?)?.cardID) }

    /// Puts the chosen words in order and goes on at the same word when it is still among them.
    private func arrange(at place: Place) {
        guard let words else { return empty = empty ?? .coming }
        watchClock()
        let cards = words.cards(of: choice.source, words: choice.words, at: .now)
        deck = WatchDeck(cards ?? [], order: choice.order)
        empty = if words.snapshot.isEmpty { .noWords } else if cards == nil { .sourceDeleted } else if deck.count > 0 { nil } else {
            switch choice.words {
            case .all: .emptySource
            case .difficult: .nothingDifficult
            case .due: .nothingWaiting
            }
        }
        guard empty == nil else { return show(step: 0) }
        let known = deck.step(of: place.cardID, inRound: place.round)
        let wasOpen = showsBack && card != nil && card?.id == place.cardID && known != nil
        show(step: known ?? place.round * deck.count, keepsSide: wasOpen)
    }

    /// More words are waiting at the next date of a word or on a new day.
    private func watchClock() {
        nextChange?.cancel()
        guard choice.words == .due, let words else { return nextChange = nil }
        let now = Date.now
        let due = words.snapshot.cards(of: choice.source)?.compactMap(\.dueAt).filter { $0 > now }.min()
        let midnight = Calendar.current.dateInterval(of: .day, for: now)?.end
        guard let next = [due, midnight].compactMap(\.self).min() else { return }
        nextChange = Task { [weak self] in
            try? await Task.sleep(for: .seconds(next.timeIntervalSince(now) + 1))
            if !Task.isCancelled, let self { self.arrange(at: self.place) }
        }
    }

    private func show(step: Int, keepsSide: Bool = false) {
        // Another card begins with its front. Only a card that stays turns back.
        if step != self.step { turns = 0 } else if !keepsSide { cover() }
        self.step = step
        neighbours = (step - 1...step + 1).compactMap { step in deck.card(at: step).map { (step, $0) } }
        card = deck.card(at: step)
        round = deck.round(at: step)
        if empty == nil { WatchStore.write(place, .place) }
    }

    func turn() { turns += 1 }

    /// Shows the front again.
    func cover() { if showsBack { turns += 1 } }

    func goOn() {
        show(step: step + 1)
        // The round begins again.
        if count > 1, step % count == 0 { WKInterfaceDevice.current().play(.click) }
    }

    func goBack() { if step > 0 { show(step: step - 1) } }

    var canGoBack: Bool { step > 0 }

    /// The two fingers do what comes next: turn the card, then go on.
    func doNext() { if showsBack { goOn() } else { turn() } }

    func show(_ id: UUID?) {
        if count > 0, id != card?.id, let step = deck.step(of: id, inRound: step / count) { show(step: step) }
    }

    /// A tap on the watch face opens the word that stood there.
    func open(_ id: UUID, withAnswer: Bool) {
        guard let words else { return }
        if deck.step(of: id, inRound: 0) == nil {
            guard words.snapshot.stacks.contains(where: { $0.cards.contains { $0.id == id } }) else { return }
            choice.words = .all
            if deck.step(of: id, inRound: 0) == nil { choice.source = .all }
        }
        showsList = false
        show(id)
        if withAnswer, card?.id == id, !showsBack { turn() }
    }
}

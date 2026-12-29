import ActivityKit
import Foundation
import Observation
import UIKit
import WidgetKit

/// Live words as the app sees them: what is up, what is planned, and why something did not work.
@MainActor
@Observable
final class LiveWordsService {
    /// iOS does not tell how many cards may wait. It takes as many of these as it likes.
    static let plannedDays = 5

    private(set) var isAllowed = true
    private(set) var runningUntil: Date?
    private(set) var planned: [Date] = []
    /// iOS took none of the chosen days.
    private(set) var planWasRefused = false
    private(set) var isWorking = false
    /// Set by the last start.
    private(set) var problem: LiveWords.Problem?

    static var canPlan: Bool { if #available(iOS 26, *) { true } else { false } }

    @ObservationIgnored private let maintenance: MaintenanceService
    @ObservationIgnored private var refreshing: Task<Void, Never>?
    @ObservationIgnored private var needsRefresh = false
    @ObservationIgnored private var waiting: Task<Void, Never>?
    /// How many days iOS took when it did not take all of them.
    @ObservationIgnored private var acceptedDays: Int?

    init(maintenance: MaintenanceService) {
        self.maintenance = maintenance
    }

    func start() async {
        guard !isWorking else { return }
        isWorking = true
        // Never with older words: some of them may have been deleted or left out since.
        if await maintenance.isPublished() {
            do {
                try await LiveWords.start()
                problem = nil
            } catch {
                problem = error
            }
        } else {
            problem = .refused
        }
        await refresh()
        isWorking = false
    }

    func end() async {
        await LiveWords.end()
        await refresh()
    }

    /// Brings the card and the planned days in line with the settings and the words. One pass at a time; a request
    /// made during a pass starts one more.
    func refresh() async {
        needsRefresh = true
        if refreshing == nil {
            refreshing = Task {
                while needsRefresh {
                    needsRefresh = false
                    await update()
                }
                refreshing = nil
            }
        }
        await refreshing?.value
    }

    private func update() async {
        await LiveWords.inTurn { [self] in await updateAll() }
        waitForNextChange()
    }

    /// A planned card starts and a running one ends without the app being asked.
    private func waitForNextChange() {
        waiting?.cancel()
        let now = maintenance.clock.now
        guard let next = (planned + [runningUntil].compactMap(\.self)).filter({ $0 > now }).min() else { return }
        waiting = Task { [weak self] in
            try? await Task.sleep(for: .seconds(next.timeIntervalSince(now) + 2))
            if !Task.isCancelled { await self?.refresh() }
        }
    }

    private func updateAll() async {
        isAllowed = ActivityAuthorizationInfo().areActivitiesEnabled
        let store = maintenance.snapshotStore, now = maintenance.clock.now
        // Unreadable words are no reason to take the card away.
        if let snapshot = await Task.detached(priority: .utility, operation: { store.load() }).value {
            // Again when iOS is late with a card, or a planned one has begun meanwhile.
            for _ in 0..<3 {
                guard await updateCards(snapshot, now: now) else { continue }
                guard #available(iOS 26, *) else { break }
                if await plan(snapshot, now: now) { break }
            }
        }
        runningUntil = LiveWords.running?.content.state.endsAt
        planned = LiveWords.Card.activities.filter(LiveWords.isPlanned).map(\.attributes.startsAt).sorted()
    }

    /// False when a running card has not taken its change over: nothing can be planned around it then.
    private func updateCards(_ snapshot: WidgetSnapshot, now: Date) async -> Bool {
        var isCurrent = true
        for card in LiveWords.cards {
            let state = card.content.state.refreshed(
                snapshot: snapshot, settings: snapshot.lockScreen.live, startsAt: card.attributes.startsAt, now: now
            )?.inSystemAppearance()
            if let state, state.endsAt > now {
                if state != card.content.state, await !LiveWords.change(card, to: state), card.activityState == .active { isCurrent = false }
            } else {
                await card.end(nil, dismissalPolicy: .immediate)
            }
        }
        // Also a planned card moves the learner on.
        if let state = LiveWords.running?.content.state, LiveWordsPosition(state) != .load() { LiveWordsPosition(state).save() }
        return isCurrent
    }

    /// False when a planned card has begun meanwhile: the plan was made without it.
    @available(iOS 26, *)
    private func plan(_ snapshot: WidgetSnapshot, now: Date) async -> Bool {
        let settings = snapshot.lockScreen.live
        // While one card is up, no second one comes.
        let free = max(now, LiveWords.running?.content.state.endsAt ?? now)
        // As it is set now: what was switched off ends also when the words could not be published.
        let wanted = maintenance.preferences.preferences.lockScreen.live.schedule.starts(after: free, count: Self.plannedDays, calendar: maintenance.calendar)
        // Every day begins with other words, the first one where the learner is now.
        var position = LiveWordsPosition.load(), states: [LiveWordsState] = []
        for start in wanted {
            guard let state = LiveWordsState(
                snapshot: snapshot, settings: settings, after: position.last, place: position.place, startsAt: start, now: start
            )?.inSystemAppearance() else { break }
            states.append(state)
            position = LiveWordsPosition(state)
        }
        let waiting = LiveWords.Card.activities.filter(LiveWords.isPlanned)
            .sorted { $0.attributes.startsAt < $1.attributes.startsAt }
        let expected = Array(zip(wanted, states).prefix(acceptedDays ?? wanted.count))
        let isCurrent = waiting.count == expected.count && zip(waiting, expected).allSatisfy {
            $0.attributes.startsAt == $1.0 && $0.content.state == $1.1
        }
        if isCurrent, !waiting.isEmpty || states.isEmpty {
            planWasRefused = false
            return true
        }
        // iOS plans only for an app in use. Until then days with words that are gone must not come, and none beside
        // the card that is up.
        guard states.isEmpty || UIApplication.shared.applicationState == .active else {
            let known = Set(snapshot.cards(of: settings.source)?.map(\.id) ?? [])
            for card in waiting where LiveWords.isPlanned(card) && (card.attributes.startsAt < free || !known.isSuperset(of: card.content.state.words.map(\.id))) {
                await card.end(nil, dismissalPolicy: .immediate)
            }
            return true
        }
        for card in waiting where LiveWords.isPlanned(card) { await card.end(nil, dismissalPolicy: .immediate) }
        if waiting.contains(where: { $0.activityState == .active }) { return false }
        guard !states.isEmpty, isAllowed else {
            planWasRefused = false
            return true
        }

        var accepted = 0
        for (start, state) in zip(wanted, states) {
            // No name of a stack: the alert shows on a locked device.
            let time = L10n.format("Until %@", L10n.time(state.endsAt))
            let alert = AlertConfiguration(
                title: LocalizedStringResource(stringLiteral: L10n.text("Live words")),
                body: LocalizedStringResource(stringLiteral: time), sound: .default
            )
            do {
                _ = try LiveWords.Card.request(
                    attributes: LiveWordsAttributes(startsAt: start), content: LiveWords.content(state),
                    pushType: nil, style: .standard, alertConfiguration: alert, start: start
                )
            } catch {
                break
            }
            accepted += 1
        }
        acceptedDays = accepted < states.count ? accepted : nil
        planWasRefused = accepted == 0
        return true
    }
}

/// Which widgets of the Lock Screen the learner has placed. iOS tells the kinds and their settings, not the place.
struct PlacedLockWidgets: Equatable, Sendable {
    /// How many there are, and whether each follows the source chosen in the app.
    struct Kind: Equatable, Sendable {
        var count = 0
        var hasOwnSource = false
    }

    var underClock = Kind(), aboveClock = Kind(), due = Kind()

    var isEmpty: Bool { underClock.count + aboveClock.count + due.count == 0 }

    static func current() async -> PlacedLockWidgets {
        let infos = await withCheckedContinuation { continuation in
            WidgetCenter.shared.getCurrentConfigurations { continuation.resume(returning: (try? $0.get()) ?? []) }
        }
        var placed = PlacedLockWidgets()
        func add(_ source: LockSourceEntity?, to kind: inout Kind) {
            kind.count += 1
            if source?.source != nil { kind.hasOwnSource = true }
        }
        for info in infos {
            switch info.kind {
            case LockWordUnderClockWidget.kind:
                add(info.widgetConfigurationIntent(of: LockWordIntent.self)?.source, to: &placed.underClock)
            case LockWordAboveClockWidget.kind:
                add(info.widgetConfigurationIntent(of: LockWordIntent.self)?.source, to: &placed.aboveClock)
            case LockDueWidget.kind:
                add(info.widgetConfigurationIntent(of: LockDueIntent.self)?.source, to: &placed.due)
            default: break
            }
        }
        return placed
    }
}

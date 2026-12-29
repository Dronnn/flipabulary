import Foundation
import SwiftData
import UIKit
import WidgetKit

protocol WidgetReloading: Sendable {
    func reloadAll()
}

struct SystemWidgetReloader: WidgetReloading {
    func reloadAll() {
        WidgetCenter.shared.reloadAllTimelines()
    }
}

extension Task where Success == Void, Failure == Never {
    /// Starts work that iOS lets finish when the learner leaves the app meanwhile.
    @MainActor
    @discardableResult
    static func withBackgroundTime(_ work: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        let application = UIApplication.shared
        var assertion = UIBackgroundTaskIdentifier.invalid
        let endAssertion = { @MainActor in
            guard assertion != .invalid else { return }
            application.endBackgroundTask(assertion)
            assertion = .invalid
        }
        assertion = application.beginBackgroundTask(expirationHandler: endAssertion)
        return Task { @MainActor in
            await work()
            endAssertion()
        }
    }
}

@MainActor
final class MaintenanceService {
    let modelContext: ModelContext
    /// Held here because background work can outlive the context, which does not keep its container alive.
    let container: ModelContainer
    let preferences: PreferencesStore
    let clock: DateProviding
    var calendar: Calendar
    let snapshotStore: WidgetSnapshotStore
    let widgetReloader: WidgetReloading

    /// Test hook: throws as a library that cannot be read right now.
    var readOverride: (() throws -> Void)?
    private(set) var publicationFailed = false
    var onPublicationEnded: (() -> Void)?
    private var publicationTask: Task<Void, Never>?
    private var needsPublication = false

    init(
        modelContext: ModelContext,
        preferences: PreferencesStore,
        clock: DateProviding = SystemClock(),
        calendar: Calendar = .autoupdatingCurrent,
        snapshotStore: WidgetSnapshotStore = .shared,
        widgetReloader: WidgetReloading = SystemWidgetReloader()
    ) {
        self.modelContext = modelContext
        container = modelContext.container
        self.preferences = preferences
        self.clock = clock
        self.calendar = calendar
        self.snapshotStore = snapshotStore
        self.widgetReloader = widgetReloader
    }

    func stacks() -> [VocabularyStack] { (try? fetchStacks()) ?? [] }

    func fetchStacks() throws -> [VocabularyStack] {
        try readOverride?()
        return try modelContext.fetch(FetchDescriptor<VocabularyStack>(
            sortBy: [SortDescriptor(\.sortOrder), SortDescriptor(\.createdAt)]
        ))
    }

    func cards() -> [VocabularyCard] {
        (try? modelContext.fetch(FetchDescriptor<VocabularyCard>())) ?? []
    }

    func refresh() {
        reconcileDecay()
        publishSnapshot()
    }

    func reconcileDecay() {
        let now = clock.now
        let learned = CardLifecycle.learned.rawValue
        var descriptor = FetchDescriptor<CardLearningState>(predicate: #Predicate { state in
            if let due = state.nextDueAt { state.lifecycleRaw == learned && due <= now } else { false }
        })
        descriptor.relationshipKeyPathsForPrefetching = [\.card]
        var changed = false
        for state in (try? modelContext.fetch(descriptor)) ?? [] {
            guard let stack = state.card?.stack else { continue }
            let rules = stack.effectiveRules(global: preferences.preferences.rules)
            let transition = LearningEngine.reconcileDecay(state.snapshot, rules: rules, at: now, calendar: calendar)
            if transition.after != transition.before {
                state.apply(transition.after, rulesVersion: rules.version)
                changed = true
            }
        }
        if changed, save() {
            publishSnapshot()
        }
    }

    /// A second record of the same day would replace the first one, so a failed read makes none.
    private func appUsageRecord(dayKey: String) throws -> AppUsageRecord {
        let known = FetchDescriptor<AppUsageRecord>(predicate: #Predicate { $0.dayKey == dayKey })
        if let record = try modelContext.fetch(known).first { return record }
        let record = AppUsageRecord(dayKey: dayKey)
        modelContext.insert(record)
        return record
    }

    func addAppUsage(from start: Date, to end: Date) {
        guard end > start else { return }
        for segment in AppUsageDaySplitter.split(from: start, to: end, calendar: calendar) {
            (try? appUsageRecord(dayKey: segment.dayKey))?.seconds += segment.seconds
        }
        _ = save()
    }

    /// The cards of a review that starts now.
    func sessionQueue(of stack: VocabularyStack, config: SessionConfig, now: Date) throws -> [UUID] {
        LearningEngine.buildQueue(
            candidates: LibraryProjection.candidates(stack.cards),
            cardsPerSession: config.cardsPerSession,
            newCardsPerDay: config.newCardsPerDay,
            consumedNewCardIDs: try consumedNewCardIDs(stackID: stack.id, now: now),
            shuffle: config.shuffle,
            seed: config.seed,
            now: now
        ).admittedIDs
    }

    /// The new words a stack has taken on a day. As with the use of the app, a failed read is not an empty day.
    func dailyRecord(stackID: UUID, now: Date? = nil) throws -> DailyAdmissionRecord {
        if let record = try knownDailyRecord(stackID: stackID, now: now) { return record }
        let record = DailyAdmissionRecord(
            stackID: stackID,
            dayKey: CalendarTools.dayKey(for: now ?? clock.now, calendar: calendar),
            calendarIdentifier: String(describing: calendar.identifier),
            timeZoneIdentifier: calendar.timeZone.identifier
        )
        modelContext.insert(record)
        return record
    }

    private func knownDailyRecord(stackID: UUID, now: Date?) throws -> DailyAdmissionRecord? {
        try readOverride?()
        let scopeKey = "\(stackID.uuidString)|\(CalendarTools.dayKey(for: now ?? clock.now, calendar: calendar))"
        return try modelContext.fetch(
            FetchDescriptor<DailyAdmissionRecord>(predicate: #Predicate { $0.scopeKey == scopeKey })
        ).first
    }

    func consumedNewCardIDs(stackID: UUID, now: Date? = nil) throws -> Set<UUID> {
        try knownDailyRecord(stackID: stackID, now: now)?.cardIDs ?? []
    }

    func remainingNewAllowance(stack: VocabularyStack, now: Date? = nil) throws -> Int {
        let consumed = try consumedNewCardIDs(stackID: stack.id, now: now).count
        return max(0, stack.newCardsPerDay - consumed)
    }

    // MARK: Counts

    /// Words that can be reviewed now, with the new ones still allowed today. Nil when the library cannot be read.
    func dueCount(scopeID: UUID?) -> Int? {
        try? fetchStacks().filter { scopeID == nil || $0.id == scopeID }.reduce(0) { try $0 + dueCount(of: $1) }
    }

    func stackDisplays() -> [StackDisplayModel]? {
        try? fetchStacks().map(display)
    }

    func display(of stack: VocabularyStack) throws -> StackDisplayModel {
        StackDisplayModel(
            id: stack.id,
            name: stack.displayName,
            savedCount: try modelContext.wordCount(in: stack.id),
            dueCount: try dueCount(of: stack),
            learnedCount: try modelContext.learnedCount(in: stack.id)
        )
    }

    /// Words of a set that are still in the library.
    func wordCount(of set: WidgetWordSet) -> Int {
        let ids = set.cardIDs
        return (try? modelContext.fetchCount(FetchDescriptor<VocabularyCard>(predicate: #Predicate { ids.contains($0.id) }))) ?? 0
    }

    private func dueCount(of stack: VocabularyStack) throws -> Int {
        let due = try modelContext.dueCount(in: stack.id, at: clock.now)
        let allowed = try remainingNewAllowance(stack: stack)
        return allowed > 0 ? due + min(try modelContext.newCount(in: stack.id), allowed) : due
    }

    /// Rebuilds the widget data from the saved library in the background. Passes run one at a time and a request
    /// made during a pass starts one more, so the newest saved state always wins.
    func publishSnapshot() {
        needsPublication = true
        guard publicationTask == nil else { return }
        publicationTask = Task.withBackgroundTime {
            while self.needsPublication {
                self.needsPublication = false
                await self.publishSavedLibrary()
            }
            self.publicationTask = nil
        }
    }

    /// Returns once every snapshot requested so far is written.
    func waitForPublication() async {
        await publicationTask?.value
    }

    /// False when the file still holds older words and settings. One more attempt is made.
    func isPublished() async -> Bool {
        await waitForPublication()
        guard publicationFailed else { return true }
        publishSnapshot()
        await waitForPublication()
        return !publicationFailed
    }

    /// The widget data for the saved library, built in the background.
    func buildSnapshot() async -> Result<WidgetSnapshot, Error> {
        let container = container
        let preferences = preferences.preferences
        let now = clock.now
        let calendar = calendar
        return await Task.detached(priority: .utility) {
            Result {
                let context = ModelContext(container)
                var cards = FetchDescriptor<VocabularyCard>()
                cards.relationshipKeyPathsForPrefetching = [\.stack, \.learningState]
                return LibraryProjection.widgetSnapshot(
                    stacks: try context.fetch(FetchDescriptor<VocabularyStack>(
                        sortBy: [SortDescriptor(\.sortOrder), SortDescriptor(\.createdAt)]
                    )),
                    cards: try context.fetch(cards),
                    records: try context.fetch(FetchDescriptor<DailyAdmissionRecord>()),
                    preferences: preferences,
                    now: now,
                    calendar: calendar
                )
            }
        }.value
    }

    private func publishSavedLibrary() async {
        let store = snapshotStore
        // A failed read must keep the last good widget data, not replace it with an empty library.
        let snapshot = await buildSnapshot()
        let result = await Task.detached(priority: .utility) {
            Result { try store.save(snapshot.get()) }
        }.value
        switch result {
        case .success:
            publicationFailed = false
            widgetReloader.reloadAll()
        case .failure:
            publicationFailed = true
        }
        // Also after a failure: the library has changed, and reminders are read from it.
        onPublicationEnded?()
    }

    /// When something will be waiting again, asked while nothing is: the nearest scheduled word, or midnight
    /// when only today's new-word limit holds new words back.
    func nextDueDate(scopeID: UUID?) -> Date? {
        let now = clock.now
        let scope = stacks().filter { scopeID == nil || $0.id == scopeID }
        let scheduled = scope.compactMap { try? modelContext.nextDueDate(in: $0.id, after: now) }.min()
        let newWordsWait = scope.contains { $0.newCardsPerDay > 0 && (try? modelContext.newCount(in: $0.id)) ?? 0 > 0 }
        let tomorrow = newWordsWait ? CalendarTools.nextMidnight(after: now, calendar: calendar) : nil
        return [scheduled, tomorrow].compactMap(\.self).min()
    }

    @discardableResult
    func save() -> Bool {
        do {
            try modelContext.save()
            return true
        } catch {
            modelContext.rollback()
            return false
        }
    }
}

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

struct NoopWidgetReloader: WidgetReloading {
    func reloadAll() {}
}

extension Task where Success == Void, Failure == Never {
    /// Starts work that iOS lets finish when the learner leaves the app meanwhile.
    @MainActor
    @discardableResult
    static func finishingInBackground(_ work: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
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

    var lastError: String?
    var onSnapshotPublished: (() -> Void)?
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

    private func fetchStacks() throws -> [VocabularyStack] {
        try modelContext.fetch(FetchDescriptor<VocabularyStack>(
            sortBy: [SortDescriptor(\.sortOrder), SortDescriptor(\.createdAt)]
        ))
    }

    func records() -> [DailyAdmissionRecord] {
        (try? modelContext.fetch(FetchDescriptor<DailyAdmissionRecord>())) ?? []
    }

    func cards() -> [VocabularyCard] {
        (try? modelContext.fetch(FetchDescriptor<VocabularyCard>())) ?? []
    }

    func cardsForList() -> [VocabularyCard] {
        var descriptor = FetchDescriptor<VocabularyCard>()
        descriptor.relationshipKeyPathsForPrefetching = [\.stack, \.learningState, \.tags]
        return (try? modelContext.fetch(descriptor)) ?? []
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

    func appUsageRecord(dayKey: String) -> AppUsageRecord {
        let key = dayKey
        if let existing = try? modelContext.fetch(
            FetchDescriptor<AppUsageRecord>(predicate: #Predicate { $0.dayKey == key })
        ).first {
            return existing
        }
        let record = AppUsageRecord(dayKey: key)
        modelContext.insert(record)
        return record
    }

    func addAppUsage(from start: Date, to end: Date) {
        guard end > start else { return }
        for segment in AppUsageDaySplitter.split(from: start, to: end, calendar: calendar) {
            appUsageRecord(dayKey: segment.dayKey).seconds += segment.seconds
        }
        _ = save()
    }

    func addAppUsage(seconds: Double, at date: Date = Date()) {
        guard seconds > 0 else { return }
        addAppUsage(from: date.addingTimeInterval(-seconds), to: date)
    }

    func appUsageByDay() -> [String: Double] {
        let records = (try? modelContext.fetch(FetchDescriptor<AppUsageRecord>())) ?? []
        return records.reduce(into: [:]) { result, record in
            result[record.dayKey] = record.seconds
        }
    }

    func dailyRecord(stackID: UUID, now: Date? = nil) -> DailyAdmissionRecord {
        let date = now ?? clock.now
        let key = CalendarTools.dayKey(for: date, calendar: calendar)
        let scopeKey = "\(stackID.uuidString)|\(key)"
        let descriptor = FetchDescriptor<DailyAdmissionRecord>(predicate: #Predicate { $0.scopeKey == scopeKey })
        if let existing = try? modelContext.fetch(descriptor).first {
            return existing
        }
        let record = DailyAdmissionRecord(
            stackID: stackID,
            dayKey: key,
            calendarIdentifier: String(describing: calendar.identifier),
            timeZoneIdentifier: calendar.timeZone.identifier
        )
        modelContext.insert(record)
        return record
    }

    func consumedNewCardIDs(stackID: UUID, now: Date? = nil) -> Set<UUID> {
        let date = now ?? clock.now
        let key = CalendarTools.dayKey(for: date, calendar: calendar)
        let scopeKey = "\(stackID.uuidString)|\(key)"
        let descriptor = FetchDescriptor<DailyAdmissionRecord>(predicate: #Predicate { $0.scopeKey == scopeKey })
        return (try? modelContext.fetch(descriptor).first)?.cardIDs ?? []
    }

    func remainingNewAllowance(stack: VocabularyStack, now: Date? = nil) -> Int {
        let consumed = consumedNewCardIDs(stackID: stack.id, now: now).count
        return max(0, stack.newCardsPerDay - consumed)
    }

    // MARK: Counts. The database counts, the words themselves are not read.

    /// Words that can be reviewed now, with the new ones still allowed today. Nil when the library cannot be read.
    func dueCount(scopeID: UUID?) -> Int? {
        try? fetchStacks().filter { scopeID == nil || $0.id == scopeID }.reduce(0) { try $0 + dueCount(of: $1) }
    }

    func stackDisplays() -> [StackDisplayModel]? {
        try? fetchStacks().map(display)
    }

    func display(of stack: VocabularyStack) throws -> StackDisplayModel {
        let id = stack.id, learned = CardLifecycle.learned.rawValue
        return StackDisplayModel(
            id: id,
            name: stack.displayName,
            savedCount: try savedCount(of: stack),
            dueCount: try dueCount(of: stack),
            learnedCount: try modelContext.fetchCount(FetchDescriptor<CardLearningState>(
                predicate: #Predicate { $0.card?.stack?.id == id && $0.lifecycleRaw == learned }
            ))
        )
    }

    private func savedCount(of stack: VocabularyStack) throws -> Int {
        let id = stack.id
        return try modelContext.fetchCount(FetchDescriptor<VocabularyCard>(predicate: #Predicate { $0.stack?.id == id }))
    }

    private func dueCount(of stack: VocabularyStack) throws -> Int {
        let id = stack.id, now = clock.now
        let learning = CardLifecycle.learning.rawValue, learned = CardLifecycle.learned.rawValue
        let due = try modelContext.fetchCount(FetchDescriptor<CardLearningState>(predicate: #Predicate { state in
            if state.card?.stack?.id == id, state.lifecycleRaw == learning || state.lifecycleRaw == learned {
                if let date = state.nextDueAt { date <= now } else { state.lifecycleRaw == learning }
            } else {
                false
            }
        }))
        let allowed = remainingNewAllowance(stack: stack)
        guard allowed > 0 else { return due }
        let started = try modelContext.fetchCount(FetchDescriptor<CardLearningState>(predicate: #Predicate { state in
            state.card?.stack?.id == id && (state.lifecycleRaw == learning || state.lifecycleRaw == learned)
        }))
        return due + min(try savedCount(of: stack) - started, allowed)
    }

    /// Rebuilds the widget data from the saved library in the background. Passes run one at a time and a request
    /// made during a pass starts one more, so the newest saved state always wins.
    func publishSnapshot() {
        needsPublication = true
        guard publicationTask == nil else { return }
        publicationTask = Task.finishingInBackground {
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
            widgetReloader.reloadAll()
            lastError = nil
            onSnapshotPublished?()
        case .failure(let error):
            lastError = L10n.format("Widget data could not be published: %@", error.localizedDescription)
        }
    }

    /// When something will be waiting again, asked while nothing is: the nearest scheduled word, or midnight
    /// when only today's new-word limit holds new words back.
    func nextDueDate(scopeID: UUID?) -> Date? {
        let now = clock.now
        let descriptor = FetchDescriptor<CardLearningState>(
            predicate: #Predicate { state in
                if let due = state.nextDueAt { due > now } else { false }
            },
            sortBy: [SortDescriptor(\.nextDueAt)]
        )
        let scheduled = (try? modelContext.fetch(descriptor))?
            .first { state in
                guard let stack = state.card?.stack else { return false }
                return scopeID == nil || stack.id == scopeID
            }?
            .nextDueAt
        let newWordsWait = stacks().contains { stack in
            (scopeID == nil || stack.id == scopeID)
                && stack.newCardsPerDay > 0
                && stack.cards.contains { $0.snapshot.lifecycle == .new }
        }
        let tomorrow = newWordsWait ? CalendarTools.nextMidnight(after: now, calendar: calendar) : nil
        return [scheduled, tomorrow].compactMap { $0 }.min()
    }

    @discardableResult
    func save() -> Bool {
        do {
            try modelContext.save()
            return true
        } catch {
            modelContext.rollback()
            lastError = L10n.format("Changes could not be saved: %@", error.localizedDescription)
            return false
        }
    }
}

import Foundation
import SwiftData
import Observation
import UIKit
import UserNotifications

@MainActor
protocol NotificationCenterAdapter: AnyObject {
    func requestAuthorization() async -> Bool
    func authorizationState() async -> ReminderAuthorization
    func add(_ request: ReminderRequest) async throws
    func pendingFeatureRequests() async -> [String]
    func deliveredFeatureRequests() async -> [String]
    func removePending(identifiers: [String]) async
    func removeDelivered(identifiers: [String]) async
}

@MainActor
final class UserNotificationCenterAdapter: NotificationCenterAdapter {
    private let center: UNUserNotificationCenter

    init(center: UNUserNotificationCenter = .current()) {
        self.center = center
    }

    func requestAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func authorizationState() async -> ReminderAuthorization {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined: return .notDetermined
        case .denied: return .denied
        case .authorized: return .authorized
        case .provisional: return .provisional
        case .ephemeral: return .ephemeral
        @unknown default: return .unknown
        }
    }

    func add(_ request: ReminderRequest) async throws {
        let content = Self.content(for: request)
        let trigger: UNNotificationTrigger
        if request.isTest {
            trigger = UNTimeIntervalNotificationTrigger(
                timeInterval: max(1, request.fireDate.timeIntervalSinceNow),
                repeats: false
            )
        } else {
            let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: request.fireDate)
            trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        }
        let notification = UNNotificationRequest(identifier: request.identifier, content: content, trigger: trigger)
        try await center.add(notification)
    }

    /// The notification text is fixed when it is scheduled, so it is written in the in-app language.
    static func content(for request: ReminderRequest) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = L10n.text(request.isTest ? "Test reminder" : "Time to review")
        content.body = L10n.text("Your words are ready for another look.")
        if request.soundEnabled {
            content.sound = .default
        }
        content.badge = nil
        var userInfo: [String: Any] = [:]
        if request.isTest {
            userInfo["route"] = "words"
            userInfo["test"] = true
        } else {
            userInfo["route"] = "review"
            if let scopeID = request.scopeID {
                userInfo["stack"] = scopeID.uuidString
            }
        }
        content.userInfo = userInfo
        return content
    }

    func pendingFeatureRequests() async -> [String] {
        await center.pendingNotificationRequests()
            .map(\.identifier)
            .filter { $0.hasPrefix(ReminderRequest.identifierPrefix) }
    }

    func deliveredFeatureRequests() async -> [String] {
        await center.deliveredNotifications()
            .map(\.request.identifier)
            .filter { $0.hasPrefix(ReminderRequest.identifierPrefix) }
    }

    func removePending(identifiers: [String]) async {
        guard !identifiers.isEmpty else { return }
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    func removeDelivered(identifiers: [String]) async {
        guard !identifiers.isEmpty else { return }
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }
}

@MainActor
@Observable
final class ReminderService {
    let preferences: PreferencesStore
    let maintenance: MaintenanceService
    let notifications: NotificationCenterAdapter
    let clock: DateProviding
    var calendar: Calendar

    private(set) var authorization: ReminderAuthorization = .notDetermined
    private(set) var nextScheduledAt: Date?
    private(set) var isReconciling = false
    @ObservationIgnored private var reconcileTask: Task<Void, Never>?
    @ObservationIgnored private var needsAnotherPass = false
    var lastError: String?

    init(
        preferences: PreferencesStore,
        maintenance: MaintenanceService,
        notifications: NotificationCenterAdapter? = nil,
        clock: DateProviding = SystemClock(),
        calendar: Calendar = .autoupdatingCurrent
    ) {
        self.preferences = preferences
        self.maintenance = maintenance
        self.notifications = notifications ?? UserNotificationCenterAdapter()
        self.clock = clock
        self.calendar = calendar
    }

    var prefs: ReminderPreferences {
        get { preferences.preferences.reminders }
        set { preferences.preferences.reminders = newValue }
    }

    var isEnabled: Bool { prefs.enabled && authorization.allowsScheduling }

    func refreshAuthorization() async {
        let status = await notifications.authorizationState()
        authorization = status
        if prefs.enabled && !status.allowsScheduling {
            prefs.enabled = false
        }
    }

    func setEnabled(_ enabled: Bool) async {
        if enabled {
            let granted = await notifications.requestAuthorization()
            let status = await notifications.authorizationState()
            authorization = status
            prefs.enabled = granted && status.allowsScheduling
        } else {
            prefs.enabled = false
        }
        await reconcile()
    }

    func refreshAndReconcile() async {
        await refreshAuthorization()
        await reconcile()
    }

    /// Brings scheduled reminders in line with the current state. A call made while a pass is running asks
    /// for one more pass and waits for it, so the last state always wins and nobody returns early.
    func reconcile() async {
        if let running = reconcileTask {
            needsAnotherPass = true
            await running.value
            return
        }
        isReconciling = true
        let task = Task {
            repeat {
                needsAnotherPass = false
                await reconcilePass()
            } while needsAnotherPass
            reconcileTask = nil
            isReconciling = false
        }
        reconcileTask = task
        await task.value
    }

    private func reconcilePass() async {
        let status = await notifications.authorizationState()
        authorization = status
        if prefs.enabled && !status.allowsScheduling {
            prefs.enabled = false
        }
        let stackIDs = maintenance.stacks().map(\.id)
        if let scopeID = prefs.stackID, !stackIDs.isEmpty, !stackIDs.contains(scopeID) {
            prefs.stackID = nil
        }

        let desired: [ReminderRequest]
        if prefs.enabled, status.allowsScheduling {
            guard let requests = await desiredRequests(authorization: status) else { return }
            desired = requests
        } else {
            desired = []
        }
        let pending = await notifications.pendingFeatureRequests()
        let desiredIDs = Set(desired.map(\.identifier))
        let stale = pending.filter { identifier in
            if identifier == ReminderRequest.testIdentifier {
                return !prefs.enabled
            }
            return !desiredIDs.contains(identifier)
        }
        await notifications.removePending(identifiers: stale)

        // Adding a request with the same ID replaces it, so a reminder is never gone in between.
        lastError = nil
        var scheduled: [ReminderRequest] = []
        for request in desired {
            do {
                try await notifications.add(request)
                scheduled.append(request)
            } catch {
                lastError = L10n.format("A reminder could not be scheduled: %@", error.localizedDescription)
            }
        }

        nextScheduledAt = ReminderScheduler.nextScheduledDate(in: scheduled)

        let delivered = await notifications.deliveredFeatureRequests()
        await notifications.removeDelivered(identifiers: delivered)
    }

    /// True when iOS accepted the reminder.
    func sendTestReminder() async -> Bool {
        guard prefs.enabled, authorization.allowsScheduling else { return false }
        let request = ReminderRequest(
            identifier: ReminderRequest.testIdentifier,
            fireDate: clock.now.addingTimeInterval(5),
            scopeID: prefs.stackID,
            isTest: true,
            soundEnabled: prefs.soundEnabled
        )
        do {
            await notifications.removePending(identifiers: [ReminderRequest.testIdentifier])
            try await notifications.add(request)
            lastError = nil
            return true
        } catch {
            lastError = L10n.format("The test reminder could not be scheduled: %@", error.localizedDescription)
            return false
        }
    }

    func nextScheduledText() -> String {
        let language = preferences.preferences.language
        let failed = nextScheduledAt == nil && lastError != nil
        guard prefs.enabled, authorization.allowsScheduling, !failed else {
            return L10n.string("No reminder is scheduled.", language: language)
        }
        guard let nextScheduledAt else {
            return L10n.string("All caught up. No review work is expected in the next seven days.", language: language)
        }
        return L10n.date(nextScheduledAt, language: language)
    }

    /// Reads the whole library, so it works in the background. Returns nil when the library cannot be read:
    /// the reminders already scheduled then stay as they are.
    private func desiredRequests(authorization: ReminderAuthorization) async -> [ReminderRequest]? {
        let container = maintenance.container
        let reminderPreferences = prefs
        let globalRules = preferences.preferences.rules
        let now = clock.now
        let calendar = calendar
        return await Task.detached(priority: .utility) {
            guard let work = try? Self.workSnapshot(
                context: ModelContext(container),
                globalRules: globalRules,
                dayKey: CalendarTools.dayKey(for: now, calendar: calendar)
            ) else { return nil }
            return ReminderScheduler.desiredRequests(
                preferences: reminderPreferences,
                authorization: authorization,
                work: work,
                now: now,
                calendar: calendar
            )
        }.value
    }

    private nonisolated static func workSnapshot(
        context: ModelContext,
        globalRules: LearningRules,
        dayKey: String
    ) throws -> ReminderWorkSnapshot {
        let records = try context.fetch(
            FetchDescriptor<DailyAdmissionRecord>(predicate: #Predicate { $0.dayKey == dayKey })
        )
        let consumedByStack = Dictionary(records.map { ($0.stackID, $0.cardIDs) }, uniquingKeysWith: { first, _ in first })
        var descriptor = FetchDescriptor<VocabularyCard>()
        descriptor.relationshipKeyPathsForPrefetching = [\.stack, \.learningState]
        var cardsByStack: [UUID: [VocabularyCard]] = [:]
        for card in try context.fetch(descriptor) {
            guard let stackID = card.stack?.id else { continue }
            cardsByStack[stackID, default: []].append(card)
        }
        let stacks = try context.fetch(FetchDescriptor<VocabularyStack>()).map { stack in
            ReminderStackWork(
                id: stack.id,
                name: stack.displayName,
                newPerDay: stack.newCardsPerDay,
                consumedToday: consumedByStack[stack.id] ?? [],
                rules: stack.effectiveRules(global: globalRules),
                cards: (cardsByStack[stack.id] ?? []).map { card in
                    let state = card.snapshot
                    return ReminderCardWork(
                        lifecycle: state.lifecycle,
                        repeatCount: state.repeatCount,
                        nextDueAt: state.nextDueAt,
                        learnedAnchor: state.learnedAnchor,
                        appliedMilestones: state.appliedMilestones
                    )
                }
            )
        }
        return ReminderWorkSnapshot(stacks: stacks)
    }
}

@MainActor
@Observable
final class NotificationInbox {
    static let shared = NotificationInbox()

    var pendingDestination: AppDestination?
    /// The stack of every review on screen, by session.
    var activeReviews: [UUID: UUID] = [:]

    @ObservationIgnored private var deliver: ((AppDestination) -> Void)?

    /// Delivers a tapped notification right away once the app is ready; before that it waits.
    func receive(_ destination: AppDestination) {
        if let deliver {
            deliver(destination)
        } else {
            pendingDestination = destination
        }
    }

    /// Called once the app is ready. A tap that arrived earlier (cold launch) is delivered now.
    func startDelivering(to handler: @escaping (AppDestination) -> Void) {
        deliver = handler
        if let destination = consume() {
            handler(destination)
        }
    }

    func consume() -> AppDestination? {
        defer { pendingDestination = nil }
        return pendingDestination
    }

    func destination(from userInfo: [AnyHashable: Any]) -> AppDestination? {
        let route = userInfo["route"] as? String
        let stackID = (userInfo["stack"] as? String).flatMap(UUID.init(uuidString:))
        switch route {
        case "review":
            return .review(stackID: stackID)
        case "words":
            return .words(stackID: stackID)
        default:
            return nil
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        let stackID = (notification.request.content.userInfo["stack"] as? String).flatMap(UUID.init(uuidString:))
        return await MainActor.run {
            let stacks = NotificationInbox.shared.activeReviews.values
            if stacks.contains(where: { stackID == nil || stackID == $0 }) { return [] }
            return [.banner, .sound]
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let route = response.notification.request.content.userInfo["route"] as? String
        let stackID = (response.notification.request.content.userInfo["stack"] as? String)
            .flatMap(UUID.init(uuidString:))
        let destination: AppDestination?
        switch route {
        case "review": destination = .review(stackID: stackID)
        case "words": destination = .words(stackID: stackID)
        default: destination = nil
        }
        await MainActor.run {
            if let destination {
                NotificationInbox.shared.receive(destination)
            }
        }
    }
}

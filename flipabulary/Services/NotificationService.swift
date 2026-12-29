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
        try await center.add(UNNotificationRequest(identifier: request.identifier, content: content, trigger: trigger))
    }

    /// The notification text is fixed when it is scheduled, so it is written in the in-app language.
    static func content(for request: ReminderRequest) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = L10n.text(request.isTest ? "Test reminder" : "Time to review")
        content.body = L10n.text("Your words are ready for another look.")
        content.sound = request.soundEnabled ? .default : nil
        if request.isTest {
            content.userInfo = ["route": "words", "test": true]
        } else {
            content.userInfo = ["route": "review"]
            content.userInfo["stack"] = request.scopeID?.uuidString
        }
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
        #if DEBUG
        self.notifications = notifications ?? (StoreDemo.file == nil ? UserNotificationCenterAdapter() : StoreNotificationCenter())
        #else
        self.notifications = notifications ?? UserNotificationCenterAdapter()
        #endif
        self.clock = clock
        self.calendar = calendar
    }

    @ObservationIgnored private var switches = 0

    var prefs: ReminderPreferences {
        get { preferences.preferences.reminders }
        set { preferences.preferences.reminders = newValue }
    }

    var isEnabled: Bool { prefs.enabled && authorization.allowsScheduling }

    /// Reminders are off when iOS does not allow them.
    func refreshAuthorization() async {
        authorization = await notifications.authorizationState()
        if prefs.enabled, !authorization.allowsScheduling { prefs.enabled = false }
    }

    func setEnabled(_ enabled: Bool) async {
        switches += 1
        let mine = switches
        let isGranted = enabled ? await notifications.requestAuthorization() : false
        // Switched once more in another window while iOS was asking: the last one counts.
        guard mine == switches else { return }
        prefs.enabled = isGranted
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
        let task = Task {
            repeat {
                needsAnotherPass = false
                await reconcilePass()
            } while needsAnotherPass
            reconcileTask = nil
        }
        reconcileTask = task
        await task.value
    }

    private func reconcilePass() async {
        await refreshAuthorization()
        let stackIDs = maintenance.stacks().map(\.id)
        if let scopeID = prefs.stackID, !stackIDs.isEmpty, !stackIDs.contains(scopeID) {
            prefs.stackID = nil
        }

        var desired: [ReminderRequest] = []
        if prefs.enabled {
            guard let requests = await desiredRequests() else { return }
            desired = requests
        }
        let pending = await notifications.pendingFeatureRequests()
        let desiredIDs = Set(desired.map(\.identifier))
        let stale = pending.filter { $0 == ReminderRequest.testIdentifier ? !prefs.enabled : !desiredIDs.contains($0) }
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

        nextScheduledAt = scheduled.map(\.fireDate).min()

        let delivered = await notifications.deliveredFeatureRequests()
        await notifications.removeDelivered(identifiers: delivered)
    }

    /// True when iOS accepted the reminder.
    @discardableResult
    func sendTestReminder() async -> Bool {
        guard isEnabled else { return false }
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
        let failed = nextScheduledAt == nil && lastError != nil
        guard isEnabled, !failed else { return L10n.text("No reminder is scheduled.") }
        return nextScheduledAt.map(L10n.dateTime)
            ?? L10n.text("All caught up. No review work is expected in the next seven days.")
    }

    /// Nil when the library cannot be read: the reminders already scheduled then stay as they are.
    private func desiredRequests() async -> [ReminderRequest]? {
        let container = maintenance.container
        let prefs = prefs, authorization = authorization
        let now = clock.now, calendar = calendar
        return await Task.detached(priority: .utility) {
            guard let work = try? Self.work(
                in: ModelContext(container), dayKey: CalendarTools.dayKey(for: now, calendar: calendar)
            ) else { return nil }
            return ReminderScheduler.desiredRequests(
                preferences: prefs, authorization: authorization, work: work, now: now, calendar: calendar
            )
        }.value
    }

    private nonisolated static func work(in context: ModelContext, dayKey: String) throws -> [ReminderStackWork] {
        let today = try context.fetch(FetchDescriptor<DailyAdmissionRecord>(predicate: #Predicate { $0.dayKey == dayKey }))
        return try context.fetch(FetchDescriptor<VocabularyStack>()).map { stack in
            ReminderStackWork(
                id: stack.id,
                hasNewWords: try context.newCount(in: stack.id) > 0,
                newPerDay: stack.newCardsPerDay,
                takenToday: today.first { $0.stackID == stack.id }?.cardIDs.count ?? 0,
                nextDueAt: try context.nextDueDate(in: stack.id)
            )
        }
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

    static nonisolated func destination(from userInfo: [AnyHashable: Any]) -> AppDestination? {
        switch userInfo["route"] as? String {
        case "review": .review(stackID: stackID(from: userInfo))
        case "words": .words(stackID: stackID(from: userInfo))
        default: nil
        }
    }

    static nonisolated func stackID(from userInfo: [AnyHashable: Any]) -> UUID? {
        (userInfo["stack"] as? String).flatMap(UUID.init(uuidString:))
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
        let stackID = NotificationInbox.stackID(from: notification.request.content.userInfo)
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
        guard let destination = NotificationInbox.destination(from: response.notification.request.content.userInfo) else { return }
        await NotificationInbox.shared.receive(destination)
    }
}

import XCTest
@testable import flipabulary

/// Preferences hold user content (widget word sets) next to settings. One unreadable field must never
/// reset everything else, and unreadable data must be kept aside instead of being overwritten.
@MainActor
final class PreferencesResilienceTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        suiteName = "flipabulary.prefs.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    private let setA = WidgetWordSet(name: "Глаголы", cardIDs: [UUID(), UUID()])
    private let setB = WidgetWordSet(name: "Travel", cardIDs: [UUID()])

    private func storedJSON() throws -> [String: Any] {
        var preferences = AppPreferences.default
        preferences.appearance = .dark
        preferences.language = .russian
        preferences.filter = .learning
        preferences.widgetWordSets = [setA, setB]
        preferences.widgetDefaults.wordSetID = setA.id
        preferences.widgetDefaults.sort = .alphabetical
        preferences.reminders.enabled = true
        preferences.reminders.times = [ReminderTime(hour: 8, minute: 30)]
        preferences.reminders.weekdays = [2, 4]
        preferences.hapticsEnabled = false
        let data = try JSONEncoder().encode(preferences)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func load(_ json: [String: Any]) throws -> PreferencesStore {
        defaults.set(try JSONSerialization.data(withJSONObject: json), forKey: PreferencesStore.storageKey)
        return PreferencesStore(defaults: defaults)
    }

    func testUnknownTopLevelValuesFallBackOneFieldAtATime() throws {
        var json = try storedJSON()
        json["filter"] = "someFutureFilter"
        json["appearance"] = 42
        json["rules"] = "broken"
        let preferences = try load(json).preferences

        XCTAssertEqual(preferences.filter, .all)
        XCTAssertEqual(preferences.appearance, .system)
        XCTAssertEqual(preferences.rules, .default)
        XCTAssertEqual(preferences.widgetWordSets, [setA, setB], "word sets are user content and must survive")
        XCTAssertEqual(preferences.language, .russian)
        XCTAssertTrue(preferences.reminders.enabled)
        XCTAssertEqual(preferences.reminders.weekdays, [2, 4])
        XCTAssertEqual(preferences.widgetDefaults.wordSetID, setA.id)
        XCTAssertFalse(preferences.hapticsEnabled)
    }

    func testBadNestedFieldsKeepTheirSiblings() throws {
        var json = try storedJSON()
        var widget = try XCTUnwrap(json["widgetDefaults"] as? [String: Any])
        widget["sort"] = "byMood"
        json["widgetDefaults"] = widget
        var reminders = try XCTUnwrap(json["reminders"] as? [String: Any])
        reminders["weekdays"] = "weekends"
        json["reminders"] = reminders
        let preferences = try load(json).preferences

        XCTAssertEqual(preferences.widgetDefaults.wordSetID, setA.id)
        XCTAssertEqual(preferences.widgetDefaults.sort, WidgetDefaults.default.sort)
        XCTAssertTrue(preferences.reminders.enabled)
        XCTAssertEqual(preferences.reminders.allTimes.map(\.hour), [8])
        XCTAssertEqual(preferences.reminders.weekdays, ReminderPreferences.default.weekdays)
    }

    func testOneUnreadableWordSetDoesNotDropTheOthers() throws {
        var json = try storedJSON()
        var sets = try XCTUnwrap(json["widgetWordSets"] as? [[String: Any]])
        sets.insert(["name": "No id"], at: 1)
        json["widgetWordSets"] = sets
        XCTAssertEqual(try load(json).preferences.widgetWordSets, [setA, setB])
    }

    func testUnreadablePreferencesAreKeptAsideBeforeDefaultsReplaceThem() throws {
        let garbage = Data("not json at all".utf8)
        defaults.set(garbage, forKey: PreferencesStore.storageKey)
        let store = PreferencesStore(defaults: defaults)
        XCTAssertEqual(store.preferences, .default)
        XCTAssertEqual(defaults.data(forKey: PreferencesStore.backupKey), garbage)

        store.preferences.appearance = .light
        XCTAssertEqual(defaults.data(forKey: PreferencesStore.backupKey), garbage, "the backup is never overwritten by a normal save")
        XCTAssertEqual(PreferencesStore(defaults: defaults).preferences.appearance, .light)
    }

    func testReadablePreferencesDoNotCreateABackup() throws {
        _ = try load(try storedJSON())
        XCTAssertNil(defaults.data(forKey: PreferencesStore.backupKey))
    }

    func testOldPreferencesWithoutRatingRequestStillDecode() throws {
        var json = try storedJSON()
        json.removeValue(forKey: "lastRatingRequest")
        let preferences = try load(json).preferences

        XCTAssertNil(preferences.lastRatingRequest)
        XCTAssertEqual(preferences.appearance, .dark)
        XCTAssertEqual(preferences.language, .russian)
        XCTAssertEqual(preferences.widgetWordSets, [setA, setB])
        XCTAssertTrue(preferences.reminders.enabled)
        XCTAssertFalse(preferences.hapticsEnabled)
    }

    func testUnreadableRatingRequestKeepsTheRest() throws {
        var json = try storedJSON()
        json["lastRatingRequest"] = ["date": "yesterday", "version": 5]
        let preferences = try load(json).preferences

        XCTAssertNil(preferences.lastRatingRequest)
        XCTAssertEqual(preferences.widgetWordSets, [setA, setB])
        XCTAssertEqual(preferences.language, .russian)
    }
}

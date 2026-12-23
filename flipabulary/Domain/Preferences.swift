import Foundation
import Observation
import SwiftUI

enum AppLanguage: String, Codable, CaseIterable, Identifiable, Sendable {
    case system
    case english = "en"
    case german = "de"
    case spanish = "es"
    case portugueseBrazil = "pt-BR"
    case french = "fr"
    case russian = "ru"
    case polish = "pl"
    case ukrainian = "uk"
    case chineseSimplified = "zh-Hans"
    case korean = "ko"
    case japanese = "ja"
    case vietnamese = "vi"
    case italian = "it"
    case dutch = "nl"
    case turkish = "tr"
    case indonesian = "id"

    var id: String { rawValue }

    var isSystem: Bool { self == .system }

    /// The app language for an iOS language identifier ("ru", "en-GB", "zh-Hans-CN"), if the app has it.
    static func matching(_ identifier: String) -> AppLanguage? {
        let wanted = Locale.Language(identifier: identifier).maximalIdentifier
        let wantedLanguage = Locale.Language(identifier: wanted)
        return allCases.first { candidate in
            guard !candidate.isSystem else { return false }
            let language = Locale.Language(identifier: Locale.Language(identifier: candidate.rawValue).maximalIdentifier)
            return language.languageCode == wantedLanguage.languageCode && language.script == wantedLanguage.script
        }
    }

    var locale: Locale {
        if self == .system {
            return Locale.current
        }
        return Locale(identifier: rawValue)
    }

    var nativeName: String {
        switch self {
        case .system: "System"
        case .english: "English"
        case .german: "Deutsch"
        case .spanish: "Español"
        case .portugueseBrazil: "Português (Brasil)"
        case .french: "Français"
        case .russian: "Русский"
        case .polish: "Polski"
        case .ukrainian: "Українська"
        case .chineseSimplified: "简体中文"
        case .korean: "한국어"
        case .japanese: "日本語"
        case .vietnamese: "Tiếng Việt"
        case .italian: "Italiano"
        case .dutch: "Nederlands"
        case .turkish: "Türkçe"
        case .indonesian: "Bahasa Indonesia"
        }
    }
}

struct WidgetWordSet: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    var name: String
    var cardIDs: [UUID]

    init(id: UUID = UUID(), name: String, cardIDs: [UUID] = []) {
        self.id = id
        self.name = name
        self.cardIDs = cardIDs
    }

    /// The edited order on top of what another window did to the set since it was read.
    static func merge(edited: [UUID], base: [UUID], latest: [UUID]) -> [UUID] {
        guard latest != base else { return edited }
        let known = Set(base).union(edited)
        let removed = Set(base).subtracting(latest)
        return edited.filter { !removed.contains($0) } + latest.filter { !known.contains($0) }
    }
}

struct WidgetDefaults: Codable, Equatable, Sendable {
    var stackID: UUID?
    var wordSetID: UUID?
    var sort: WidgetSort
    var showTranslations: Bool

    static let `default` = WidgetDefaults(stackID: nil, wordSetID: nil, sort: .dueFirst, showTranslations: false)

    init(stackID: UUID?, wordSetID: UUID?, sort: WidgetSort, showTranslations: Bool) {
        self.stackID = stackID
        self.wordSetID = wordSetID
        self.sort = sort
        self.showTranslations = showTranslations
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = Self.default
        stackID = container.lenient(UUID?.self, .stackID, default: nil)
        wordSetID = container.lenient(UUID?.self, .wordSetID, default: nil)
        sort = container.lenient(WidgetSort.self, .sort, default: fallback.sort)
        showTranslations = container.lenient(Bool.self, .showTranslations, default: fallback.showTranslations)
    }
}

struct ReminderTime: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    var hour: Int
    var minute: Int

    init(id: UUID = UUID(), hour: Int, minute: Int) {
        self.id = id
        self.hour = hour
        self.minute = minute
    }

    var timeText: String {
        let components = DateComponents(hour: hour, minute: minute)
        let date = Calendar.current.date(from: components) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }
}

struct ReminderPreferences: Codable, Equatable, Sendable {
    static let legacyTimeID = UUID(uuidString: "00000000-0000-0000-0000-00000000B001")!

    var enabled: Bool
    var hour: Int
    var minute: Int
    var weekdays: Set<Int>
    var stackID: UUID?
    var soundEnabled: Bool
    var times: [ReminderTime]? = nil

    static let `default` = ReminderPreferences(
        enabled: false,
        hour: 20,
        minute: 0,
        weekdays: Set(1...7),
        stackID: nil,
        soundEnabled: true
    )

    var allTimes: [ReminderTime] {
        if let times, !times.isEmpty {
            return times.sorted {
                ($0.hour, $0.minute) < ($1.hour, $1.minute)
            }
        }
        return [ReminderTime(id: Self.legacyTimeID, hour: hour, minute: minute)]
    }

    var timeText: String {
        allTimes.first?.timeText ?? ""
    }

    /// Changes one of the times. `hour` and `minute` repeat the first one for earlier versions.
    mutating func setTime(_ id: UUID, hour: Int, minute: Int) {
        var times = allTimes
        guard let index = times.firstIndex(where: { $0.id == id }) else { return }
        times[index].hour = hour
        times[index].minute = minute
        self.times = times
        let first = allTimes[0]
        self.hour = first.hour
        self.minute = first.minute
    }

    init(
        enabled: Bool,
        hour: Int,
        minute: Int,
        weekdays: Set<Int>,
        stackID: UUID?,
        soundEnabled: Bool,
        times: [ReminderTime]? = nil
    ) {
        self.enabled = enabled
        self.hour = hour
        self.minute = minute
        self.weekdays = weekdays
        self.stackID = stackID
        self.soundEnabled = soundEnabled
        self.times = times
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = Self.default
        enabled = container.lenient(Bool.self, .enabled, default: fallback.enabled)
        hour = container.lenient(Int.self, .hour, default: fallback.hour)
        minute = container.lenient(Int.self, .minute, default: fallback.minute)
        weekdays = container.lenient(Set<Int>.self, .weekdays, default: fallback.weekdays)
        stackID = container.lenient(UUID?.self, .stackID, default: nil)
        soundEnabled = container.lenient(Bool.self, .soundEnabled, default: fallback.soundEnabled)
        times = container.lossyArray(ReminderTime.self, .times)
    }

    var weekdayText: String {
        if weekdays.count == 7 { return "Every day" }
        let labels = ["", "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        return weekdays.sorted().map { labels[$0] }.joined(separator: ", ")
    }
}

struct RatingRequestRecord: Codable, Equatable, Sendable {
    var date: Date
    var version: String
}

struct AppPreferences: Codable, Equatable, Sendable {
    var schemaVersion: Int
    var appearance: AppearancePreference
    var selectedStackID: UUID?
    var filter: CardFilter
    var rules: LearningRules
    var widgetDefaults: WidgetDefaults
    var reminders: ReminderPreferences
    var language: AppLanguage?
    var widgetWordSets: [WidgetWordSet]
    var hapticsEnabled: Bool
    /// The learner's recording is heard as soon as the word is seen on a card.
    var playsRecordings: Bool
    var lastRatingRequest: RatingRequestRecord?
    var lastDonationOffer: Date?
    /// Modes chosen for the last practice.
    var practiceModes: [PracticeMode]
    var practiceSkipsLearned: Bool

    init(
        schemaVersion: Int,
        appearance: AppearancePreference,
        selectedStackID: UUID?,
        filter: CardFilter,
        rules: LearningRules,
        widgetDefaults: WidgetDefaults,
        reminders: ReminderPreferences,
        language: AppLanguage?,
        widgetWordSets: [WidgetWordSet] = [],
        hapticsEnabled: Bool = true,
        playsRecordings: Bool = false,
        lastRatingRequest: RatingRequestRecord? = nil,
        lastDonationOffer: Date? = nil,
        practiceModes: [PracticeMode] = [.quiz, .pairs, .letters],
        practiceSkipsLearned: Bool = true
    ) {
        self.schemaVersion = schemaVersion
        self.appearance = appearance
        self.selectedStackID = selectedStackID
        self.filter = filter
        self.rules = rules
        self.widgetDefaults = widgetDefaults
        self.reminders = reminders
        self.language = language
        self.widgetWordSets = widgetWordSets
        self.hapticsEnabled = hapticsEnabled
        self.playsRecordings = playsRecordings
        self.lastRatingRequest = lastRatingRequest
        self.lastDonationOffer = lastDonationOffer
        self.practiceModes = practiceModes
        self.practiceSkipsLearned = practiceSkipsLearned
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case appearance
        case selectedStackID
        case filter
        case rules
        case widgetDefaults
        case reminders
        case language
        case widgetWordSets
        case hapticsEnabled
        case playsRecordings
        case lastRatingRequest
        case lastDonationOffer
        case practiceModes
        case practiceSkipsLearned
    }

    /// Decodes field by field: an unreadable value falls back to its default without resetting the rest.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = Self.default
        schemaVersion = container.lenient(Int.self, .schemaVersion, default: fallback.schemaVersion)
        appearance = container.lenient(AppearancePreference.self, .appearance, default: fallback.appearance)
        selectedStackID = container.lenient(UUID?.self, .selectedStackID, default: nil)
        filter = container.lenient(CardFilter.self, .filter, default: fallback.filter)
        rules = container.lenient(LearningRules.self, .rules, default: fallback.rules)
        widgetDefaults = container.lenient(WidgetDefaults.self, .widgetDefaults, default: fallback.widgetDefaults)
        reminders = container.lenient(ReminderPreferences.self, .reminders, default: fallback.reminders)
        language = container.lenient(AppLanguage?.self, .language, default: fallback.language)
        widgetWordSets = container.lossyArray(WidgetWordSet.self, .widgetWordSets) ?? []
        hapticsEnabled = container.lenient(Bool.self, .hapticsEnabled, default: fallback.hapticsEnabled)
        playsRecordings = container.lenient(Bool.self, .playsRecordings, default: false)
        lastRatingRequest = container.lenient(RatingRequestRecord?.self, .lastRatingRequest, default: nil)
        lastDonationOffer = container.lenient(Date?.self, .lastDonationOffer, default: nil)
        practiceModes = container.lossyArray(PracticeMode.self, .practiceModes) ?? fallback.practiceModes
        practiceSkipsLearned = container.lenient(Bool.self, .practiceSkipsLearned, default: fallback.practiceSkipsLearned)
    }

    static let `default` = AppPreferences(
        schemaVersion: 1,
        appearance: .system,
        selectedStackID: nil,
        filter: .all,
        rules: .default,
        widgetDefaults: .default,
        reminders: .default,
        language: .system
    )

    /// Widgets that showed the set go back to all words.
    mutating func deleteWordSet(_ id: UUID) {
        widgetWordSets.removeAll { $0.id == id }
        guard widgetDefaults.wordSetID == id else { return }
        widgetDefaults.wordSetID = nil
        if widgetDefaults.sort == .manual { widgetDefaults.sort = .dueFirst }
    }

    func widgetWordSet(id: UUID?) -> WidgetWordSet? {
        guard let id else { return nil }
        return widgetWordSets.first(where: { $0.id == id })
    }
}

extension AppearancePreference {
    var colorScheme: ColorScheme? {
        switch self {
        case .light: .light
        case .dark: .dark
        case .system: nil
        }
    }
}

@MainActor
@Observable
final class PreferencesStore {
    static let storageKey = "flipabulary.preferences.v1"
    static let backupKey = "flipabulary.preferences.v1.unreadable"

    private let defaults: UserDefaults
    private(set) var storageError: String?
    var preferences: AppPreferences {
        didSet { persist() }
    }

    init(defaults: UserDefaults = .standard, reset: Bool = false) {
        self.defaults = defaults
        if reset {
            defaults.removeObject(forKey: Self.storageKey)
        }
        if let data = defaults.data(forKey: Self.storageKey) {
            if let decoded = try? JSONDecoder().decode(AppPreferences.self, from: data) {
                self.preferences = decoded
            } else {
                // Keep the unreadable payload aside once so a later save cannot destroy it.
                if defaults.data(forKey: Self.backupKey) == nil {
                    defaults.set(data, forKey: Self.backupKey)
                }
                self.preferences = .default
            }
        } else {
            self.preferences = .default
        }
    }

    func reconcile(validStackIDs: Set<UUID>) {
        // There is always a starting stack: an empty list means the library could not be read.
        guard !validStackIDs.isEmpty else { return }
        var updated = preferences
        if let selected = updated.selectedStackID, !validStackIDs.contains(selected) {
            updated.selectedStackID = nil
        }
        if let widgetStack = updated.widgetDefaults.stackID, !validStackIDs.contains(widgetStack) {
            updated.widgetDefaults.stackID = nil
        }
        if let reminderStack = updated.reminders.stackID, !validStackIDs.contains(reminderStack) {
            updated.reminders.stackID = nil
        }
        if updated != preferences {
            preferences = updated
        }
    }

    func reset() {
        defaults.removeObject(forKey: Self.storageKey)
        preferences = .default
        storageError = nil
    }

    private func persist() {
        do {
            let data = try JSONEncoder().encode(preferences)
            defaults.set(data, forKey: Self.storageKey)
            storageError = nil
        } catch {
            storageError = L10n.format("Preferences could not be saved: %@", error.localizedDescription)
        }
    }
}

extension KeyedDecodingContainer {
    /// Decodes a value, or returns `fallback` when the key is missing or its value is unreadable.
    func lenient<T: Decodable>(_ type: T.Type, _ key: Key, default fallback: T) -> T {
        guard contains(key) else { return fallback }
        return (try? decode(type, forKey: key)) ?? fallback
    }

    /// Decodes an array and drops only the elements that cannot be read.
    func lossyArray<T: Decodable>(_ type: T.Type, _ key: Key) -> [T]? {
        guard contains(key), let items = try? decode([LossyElement<T>].self, forKey: key) else { return nil }
        return items.compactMap(\.value)
    }
}

private struct LossyElement<T: Decodable>: Decodable {
    let value: T?

    init(from decoder: Decoder) throws {
        value = try? T(from: decoder)
    }
}

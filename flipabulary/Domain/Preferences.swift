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
        isSystem ? .current : Locale(identifier: rawValue)
    }

    /// In the language itself.
    var displayName: String { isSystem ? L10n.text("System") : nativeName }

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
    var id = UUID()
    var name: String
    var cardIDs: [UUID] = []

    /// The edited order on top of what another window did to the set since it was read.
    static func merge(edited: [UUID], base: [UUID], latest: [UUID]) -> [UUID] {
        guard latest != base else { return edited }
        let known = Set(base).union(edited)
        let removed = Set(base).subtracting(latest)
        let left = Set(edited)
        if edited.filter(Set(base).contains) == base.filter(left.contains) {
            // Only added or removed here: the order of the other window stays.
            let there = Set(latest).union(base)
            return latest.filter { !base.contains($0) || left.contains($0) } + edited.filter { !there.contains($0) }
        }
        return edited.filter { !removed.contains($0) } + latest.filter { !known.contains($0) }
    }
}

struct WidgetDefaults: Codable, Equatable, Sendable {
    var stackID: UUID?
    var wordSetID: UUID?
    var sort = WidgetSort.dueFirst
    var showTranslations = false
}

extension WidgetDefaults {
    init(from decoder: Decoder) throws {
        self.init()
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        saved.read(.stackID, into: &stackID)
        saved.read(.wordSetID, into: &wordSetID)
        saved.read(.sort, into: &sort)
        saved.read(.showTranslations, into: &showTranslations)
    }
}

struct ReminderTime: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var hour: Int
    var minute: Int

    /// Today at this time.
    var date: Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
    }
}

struct ReminderPreferences: Codable, Equatable, Sendable {
    static let legacyTimeID = UUID(uuidString: "00000000-0000-0000-0000-00000000B001")!

    var enabled = false
    /// The first of the times, for earlier versions.
    private(set) var hour = 20
    private(set) var minute = 0
    var weekdays = Set(1...7)
    var stackID: UUID?
    var soundEnabled = true
    var times: [ReminderTime]?

    var allTimes: [ReminderTime] {
        if let times, !times.isEmpty {
            return times.sorted {
                ($0.hour, $0.minute) < ($1.hour, $1.minute)
            }
        }
        return [ReminderTime(id: Self.legacyTimeID, hour: hour, minute: minute)]
    }

    mutating func setTime(_ id: UUID, hour: Int, minute: Int) {
        var times = allTimes
        guard let index = times.firstIndex(where: { $0.id == id }) else { return }
        times[index].hour = hour
        times[index].minute = minute
        setTimes(times)
    }

    mutating func setTime(_ id: UUID, to date: Date) {
        let time = Calendar.current.dateComponents([.hour, .minute], from: date)
        setTime(id, hour: time.hour ?? 20, minute: time.minute ?? 0)
    }

    /// Half an hour after the last one, or at the next free half hour.
    mutating func addTime() {
        let taken = Set(allTimes.map { $0.hour * 60 + $0.minute })
        var minutes = taken.max() ?? 0
        repeat { minutes = (minutes + 30) % (24 * 60) } while taken.contains(minutes) && taken.count < 48
        setTimes(allTimes + [ReminderTime(hour: minutes / 60, minute: minutes % 60)])
    }

    /// One time always stays.
    mutating func removeTime(_ id: UUID) {
        guard allTimes.count > 1 else { return }
        setTimes(allTimes.filter { $0.id != id })
    }

    private mutating func setTimes(_ times: [ReminderTime]) {
        self.times = times
        let first = allTimes[0]
        hour = first.hour
        minute = first.minute
    }
}

extension ReminderPreferences {
    init(from decoder: Decoder) throws {
        self.init()
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        saved.read(.enabled, into: &enabled)
        saved.read(.hour, into: &hour)
        saved.read(.minute, into: &minute)
        saved.read(.weekdays, into: &weekdays)
        saved.read(.stackID, into: &stackID)
        saved.read(.soundEnabled, into: &soundEnabled)
        times = saved.readList(.times)
    }
}

struct RatingRequestRecord: Codable, Equatable, Sendable {
    var date: Date
    var version: String
}

struct AppPreferences: Codable, Equatable, Sendable {
    var schemaVersion = 1
    var appearance = AppearancePreference.system
    var selectedStackID: UUID?
    var filter = CardFilter.all
    var rules = LearningRules.default
    var widgetDefaults = WidgetDefaults()
    var lockScreen = LockScreenSettings()
    var reminders = ReminderPreferences()
    var language: AppLanguage? = .system
    var widgetWordSets: [WidgetWordSet] = []
    var hapticsEnabled = true
    /// The learner's recording is heard as soon as the word is seen on a card.
    var playsRecordings = false
    var lastRatingRequest: RatingRequestRecord?
    var lastDonationOffer: Date?
    /// Modes chosen for the last practice.
    var practiceModes: [PracticeMode] = [.quiz, .pairs, .letters]
    var practiceSkipsLearned = true
    /// The next question comes by itself after a right answer.
    var practiceGoesOn = true
    /// Words of the games; nothing chosen means all.
    var gameChoice = GameChoice()
    /// The size of the last game, by the name of the game.
    var gameSizes: [String: Int] = [:]
    var gamesHaveSound = true
    /// Games whose rules were shown.
    var gameRulesSeen: [GameKind] = []
    /// Languages whose words are guessed with the keyboard of the phone, and those with our keys.
    var gameKeyboards: [String: Bool] = [:]
    var speech = SpeechSettings()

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

extension AppPreferences {
    /// Field by field: an unreadable value falls back to its default without resetting the rest.
    init(from decoder: Decoder) throws {
        self.init()
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        saved.read(.schemaVersion, into: &schemaVersion)
        saved.read(.appearance, into: &appearance)
        saved.read(.selectedStackID, into: &selectedStackID)
        saved.read(.filter, into: &filter)
        saved.read(.rules, into: &rules)
        saved.read(.widgetDefaults, into: &widgetDefaults)
        saved.read(.lockScreen, into: &lockScreen)
        saved.read(.reminders, into: &reminders)
        saved.read(.language, into: &language)
        widgetWordSets = saved.readList(.widgetWordSets) ?? widgetWordSets
        saved.read(.hapticsEnabled, into: &hapticsEnabled)
        saved.read(.playsRecordings, into: &playsRecordings)
        saved.read(.lastRatingRequest, into: &lastRatingRequest)
        saved.read(.lastDonationOffer, into: &lastDonationOffer)
        practiceModes = saved.readList(.practiceModes) ?? practiceModes
        saved.read(.practiceSkipsLearned, into: &practiceSkipsLearned)
        saved.read(.practiceGoesOn, into: &practiceGoesOn)
        saved.read(.gameChoice, into: &gameChoice)
        saved.read(.gameSizes, into: &gameSizes)
        saved.read(.gamesHaveSound, into: &gamesHaveSound)
        gameRulesSeen = saved.readList(.gameRulesSeen) ?? gameRulesSeen
        saved.read(.gameKeyboards, into: &gameKeyboards)
        saved.read(.speech, into: &speech)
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
        let data = defaults.data(forKey: Self.storageKey)
        let saved = data.flatMap { try? JSONDecoder().decode(AppPreferences.self, from: $0) }
        // An unreadable payload is kept aside once, so a later save cannot destroy it.
        if let data, saved == nil, defaults.data(forKey: Self.backupKey) == nil {
            defaults.set(data, forKey: Self.backupKey)
        }
        preferences = saved ?? AppPreferences()
    }

    func reconcile(validStackIDs: Set<UUID>) {
        // There is always a starting stack: an empty list means the library could not be read.
        guard !validStackIDs.isEmpty else { return }
        var updated = preferences
        func drop(_ id: inout UUID?) {
            if let known = id, !validStackIDs.contains(known) { id = nil }
        }
        drop(&updated.selectedStackID)
        drop(&updated.widgetDefaults.stackID)
        drop(&updated.reminders.stackID)
        updated.gameChoice.stacks.removeAll { !validStackIDs.contains($0) }
        let known = updated
        updated.gameChoice.sets.removeAll { known.widgetWordSet(id: $0) == nil }
        if updated != preferences {
            preferences = updated
        }
    }

    /// Words that are gone need no voice.
    /// - Parameter known: nil when the library could not be read.
    func forgetVoices(except known: Set<UUID>?) {
        guard let known else { return }
        let left = preferences.speech.words.filter { known.contains($0.key) }
        if left.count < preferences.speech.words.count { preferences.speech.words = left }
    }

    /// What is heard for the first word is heard for the second as well.
    func copyVoice(from old: UUID, to new: UUID) {
        guard let choice = preferences.speech.words[old], preferences.speech.words[new] == nil else { return }
        preferences.speech.words[new] = choice
    }

    func reset() {
        defaults.removeObject(forKey: Self.storageKey)
        preferences = AppPreferences()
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

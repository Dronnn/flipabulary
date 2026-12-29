import Foundation
import os

enum L10n {
    /// The in-app language, kept in sync by `AppEnvironment`. `nil` or `.system` follows the device.
    /// Lets services and models produce messages in the chosen language when they create them.
    /// Behind a lock: work beside the main thread reads it as well.
    static var language: AppLanguage? {
        get { chosen.withLock { $0 } }
        set { chosen.withLock { $0 = newValue } }
    }

    private static let chosen = OSAllocatedUnfairLock<AppLanguage?>(initialState: nil)

    static var locale: Locale { language?.locale ?? .current }

    static let systemLanguagesKey = "AppleLanguages"

    /// Tells iOS which language this app uses (the per-app language from iOS Settings), so text the system
    /// draws for the app - back buttons, share sheets, pickers, permission prompts - follows it from the next
    /// launch. "System" hands the choice back to the device.
    static func applyToSystem(_ language: AppLanguage?, defaults: UserDefaults = .standard) {
        if let language, !language.isSystem {
            defaults.set([language.rawValue], forKey: systemLanguagesKey)
        } else {
            defaults.removeObject(forKey: systemLanguagesKey)
        }
    }

    static let handedToSystemKey = "flipabulary.language.handedToSystem"

    /// At launch, brings the in-app language and the iOS per-app language together and returns the one to
    /// use. The first time, the in-app choice wins (that is what the learner saw). After that a change made in
    /// iOS Settings > Flipabulary > Language is adopted. "System" leaves iOS alone: it already follows iOS.
    static func syncWithSystem(
        _ chosen: AppLanguage?,
        defaults: UserDefaults = .standard,
        domain: String = Bundle.main.bundleIdentifier ?? ""
    ) -> AppLanguage? {
        defer { defaults.set(true, forKey: handedToSystemKey) }
        guard let chosen, !chosen.isSystem else { return chosen }
        let perApp = (defaults.persistentDomain(forName: domain)?[systemLanguagesKey] as? [String])?.first
        if defaults.bool(forKey: handedToSystemKey) {
            guard let perApp else { return .system }
            if let adopted = AppLanguage.matching(perApp), adopted != chosen { return adopted }
            if AppLanguage.matching(perApp) == nil { return .system }
        }
        applyToSystem(chosen, defaults: defaults)
        return chosen
    }

    /// A text of its own put in the middle of a line. German nouns stay as they are.
    static func inLine(_ key: String) -> String {
        let text = text(key)
        guard locale.language.languageCode != .german else { return text }
        return text.prefix(1).lowercased(with: locale) + text.dropFirst()
    }

    /// A catalog string in the in-app language.
    static func text(_ key: String) -> String {
        string(key, language: language)
    }

    /// A catalog format string in the in-app language, filled with locale-aware arguments.
    static func format(_ key: String, _ arguments: CVarArg...) -> String {
        String(format: text(key), locale: locale, arguments: arguments)
    }

    static func string(_ key: String, language: AppLanguage?) -> String {
        guard let language, !language.isSystem,
              let path = Bundle.main.path(forResource: language.rawValue, ofType: "lproj"),
              let bundle = Bundle(path: path) else {
            return NSLocalizedString(key, comment: "")
        }
        return bundle.localizedString(forKey: key, value: key, table: nil)
    }

    /// "21 Nov 2026, 18:30" in the in-app language.
    static func dateTime(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(locale))
    }

    /// "21 Nov 2026" in the in-app language.
    static func day(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale))
    }

    /// "January 1" in the in-app language.
    static func dayOfMonth(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(locale: locale).day().month(.wide))
    }

    /// "18:30" in the in-app language.
    static func time(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(locale))
    }

    /// "45%" (or "45 %") in the in-app language.
    static func percent(_ value: Double) -> String {
        value.formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }

    /// Monday first. The number is the one of `Calendar`, where Sunday is 1.
    static let weekdays = [2, 3, 4, 5, 6, 7, 1]

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        return calendar
    }
}

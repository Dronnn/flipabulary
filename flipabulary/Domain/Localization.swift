import Foundation

enum L10n {
    /// The in-app language, kept in sync by `AppEnvironment`. `nil` or `.system` follows the device.
    /// Lets services and models produce messages in the chosen language when they create them.
    static var language: AppLanguage?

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

    static func format(_ key: String, language: AppLanguage?, _ arguments: CVarArg...) -> String {
        String(format: string(key, language: language), locale: language?.locale ?? .current, arguments: arguments)
    }

    /// "21 Nov 2026, 18:30" in the in-app language.
    static func dateTime(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(locale))
    }

    /// "45%" (or "45 %") in the in-app language.
    static func percent(_ value: Double) -> String {
        value.formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }

    static func date(_ date: Date, language: AppLanguage?) -> String {
        let formatter = DateFormatter()
        formatter.locale = language?.locale ?? Locale.current
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}

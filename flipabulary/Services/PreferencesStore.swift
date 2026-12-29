import Foundation
import Observation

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

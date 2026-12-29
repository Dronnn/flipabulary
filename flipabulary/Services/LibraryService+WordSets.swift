import Foundation

/// Own word sets serve the widgets, Cram and the games. They lie in the settings, not in the library.
extension LibraryService {
    @discardableResult
    func createWordSet(name: String, cardIDs: [UUID]) -> WidgetWordSet {
        let set = WidgetWordSet(name: name, cardIDs: cardIDs)
        preferences.preferences.widgetWordSets.append(set)
        maintenance.publishSnapshot()
        return set
    }

    func deleteWordSet(_ id: UUID) {
        preferences.preferences.deleteWordSet(id)
        maintenance.publishSnapshot()
    }

    /// The same set can be open in a second iPad window: only what was changed since `base` is written.
    /// Returns the set as it is now, nil when it was deleted meanwhile.
    func saveWordSet(_ edited: WidgetWordSet, since base: WidgetWordSet) -> WidgetWordSet? {
        var sets = preferences.preferences.widgetWordSets, saved = edited
        guard let index = sets.firstIndex(where: { $0.id == edited.id }) else { return nil }
        if edited.name != base.name { sets[index].name = edited.name }
        if edited.cardIDs != base.cardIDs {
            let merged = WidgetWordSet.merge(edited: edited.cardIDs, base: base.cardIDs, latest: sets[index].cardIDs)
            // Deleted words leave the set. A library that cannot be read leaves them in it.
            saved.cardIDs = (try? cards(ids: merged).map(\.id)) ?? merged
            sets[index].cardIDs = saved.cardIDs
        }
        if sets != preferences.preferences.widgetWordSets {
            preferences.preferences.widgetWordSets = sets
            maintenance.publishSnapshot()
        }
        return saved
    }
}

import Foundation
import SwiftData

@MainActor
enum SeedService {
    /// There is always a starting stack. The message says what went wrong.
    @discardableResult
    static func prepare(
        context: ModelContext,
        preferences: PreferencesStore,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> String? {
        do {
            var stacks = try context.fetch(FetchDescriptor<VocabularyStack>(sortBy: [SortDescriptor(\.createdAt)]))
            let home: VocabularyStack
            if let known = stacks.first(where: \.isDefault) {
                home = known
            } else if let oldest = stacks.first {
                home = oldest
                home.isDefault = true
                home.updatedAt = now
            } else {
                home = VocabularyStack(name: VocabularyStack.defaultName, isDefault: true, createdAt: now)
                context.insert(home)
                stacks = [home]
                // Later on, no stack means "All stacks", and that is the learner's choice.
                preferences.preferences.selectedStackID = home.id
                preferences.preferences.widgetDefaults.stackID = home.id
            }
            preferences.reconcile(validStackIDs: Set(stacks.map(\.id)))
            #if DEBUG
            try DemoLibrary.seed(in: context, stacks: stacks, home: home, now: now, calendar: calendar)
            #endif
            try context.save()
            return nil
        } catch {
            context.rollback()
            return L10n.format("Could not prepare the library: %@", error.localizedDescription)
        }
    }
}

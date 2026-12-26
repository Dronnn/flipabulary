import Foundation
import SwiftUI
import WidgetKit

/// Holds only what the widget draws. A timeline has up to 50 entries, and 50 copies of a large library would not
/// fit into the memory a widget gets.
struct FlipWidgetEntry: TimelineEntry {
    let date: Date
    let generatedAt: Date
    let languageCode: String?
    let sourceName: String?
    let summary: WidgetSummary
    let cards: [WidgetCardSnapshot]
    let stackID: UUID?
    let wordSetID: UUID?
    let sort: WidgetSort
    var showTranslations: Bool
    var look = WidgetLook.cards
    let missingConfiguredStack: Bool
    let missingConfiguredWordSet: Bool

    init(
        date: Date,
        snapshot: WidgetSnapshot,
        stackID: UUID?,
        wordSetID: UUID?,
        sort: WidgetSort,
        showTranslations: Bool,
        missingConfiguredStack: Bool,
        missingConfiguredWordSet: Bool
    ) {
        self.date = date
        generatedAt = snapshot.generatedAt
        languageCode = snapshot.languageCode
        sourceName = snapshot.wordSet(id: wordSetID)?.name ?? snapshot.stack(id: stackID)?.name
        var summary = snapshot.summary(stackID: stackID, wordSetID: wordSetID)
        summary.cards = Array(summary.upcomingCards.prefix(WidgetSizeClass.extraLarge.entryCapacity))
        self.summary = summary
        cards = snapshot.listCards(stackID: stackID, wordSetID: wordSetID, sort: sort, size: .extraLarge)
        self.stackID = stackID
        self.wordSetID = wordSetID
        self.sort = sort
        self.showTranslations = showTranslations
        self.missingConfiguredStack = missingConfiguredStack
        self.missingConfiguredWordSet = missingConfiguredWordSet
    }

    var scopeName: String {
        sourceName ?? WidgetL10n.string("All stacks", locale: locale)
    }

    var wordsURL: URL {
        AppLinks.words(stackID: stackID, wordSetID: wordSetID)
    }

    /// What the learner has to know before the words, in one line.
    var notice: Text? {
        if missingConfiguredWordSet { return Text("Configured word set unavailable. Showing \(scopeName).") }
        if missingConfiguredStack { return Text("Configured stack unavailable. Showing \(scopeName).") }
        return isStale ? Text("Open Flipabulary to refresh this snapshot.") : nil
    }

    var locale: Locale {
        if let languageCode {
            return Locale(identifier: languageCode)
        }
        return Locale.current
    }

    var isStale: Bool {
        generatedAt != .distantPast && date.timeIntervalSince(generatedAt) > 7 * 86_400
    }
}

enum WidgetData {
    static func snapshot(preview: Bool) -> WidgetSnapshot {
        if preview { return .galleryPlaceholder }
        return WidgetSnapshotStore.shared.load() ?? .empty
    }

    static func makeEntry(
        date: Date,
        snapshot: WidgetSnapshot,
        source: WidgetSourceEntity? = nil,
        requestedStack: WidgetStackEntity? = nil,
        sortOverride: WidgetSort? = nil,
        translationsOverride: Bool? = nil
    ) -> FlipWidgetEntry {
        var stackID: UUID?, wordSetID: UUID?
        var missingStack = false, missingSet = false
        let defaultStackID = snapshot.stack(id: snapshot.defaultStackID)?.id
        let defaultSetID = snapshot.wordSet(id: snapshot.defaultWordSetID)?.id

        switch source?.kind {
        case .all: break
        case .stack:
            stackID = snapshot.stack(id: source?.stackID)?.id
            missingStack = stackID == nil
            stackID = stackID ?? defaultStackID
        case .wordSet:
            wordSetID = snapshot.wordSet(id: source?.wordSetID)?.id
            missingSet = wordSetID == nil
            wordSetID = wordSetID ?? defaultSetID
        case nil:
            if let requestedStack {
                missingStack = !requestedStack.isAllStacks && snapshot.stack(id: requestedStack.stackID) == nil
                stackID = requestedStack.isAllStacks ? nil : snapshot.resolvedStackID(requestedStack.stackID)
            } else {
                wordSetID = defaultSetID
                stackID = wordSetID == nil ? defaultStackID : nil
            }
        }

        return FlipWidgetEntry(
            date: date,
            snapshot: snapshot.projected(at: date),
            stackID: stackID,
            wordSetID: wordSetID,
            sort: sortOverride ?? .dueFirst,
            showTranslations: translationsOverride ?? false,
            missingConfiguredStack: missingStack,
            missingConfiguredWordSet: missingSet
        )
    }

    private static let maxChanges = 48

    static func timeline(
        snapshot: WidgetSnapshot,
        now: Date,
        makeEntry: (Date) -> FlipWidgetEntry
    ) -> Timeline<FlipWidgetEntry> {
        Timeline(entries: changes(of: snapshot, now: now).map(makeEntry), policy: .atEnd)
    }

    /// Now, every moment today when a word becomes due, and midnight.
    static func changes(of snapshot: WidgetSnapshot, now: Date) -> [Date] {
        let calendar = Calendar.current
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(86_400)
        let changes = Set(snapshot.stacks.flatMap(\.cards).compactMap(\.dueAt))
            .filter { $0 > now && $0 < midnight }
            .union([midnight])
            .sorted()
        // When the day has more changes than fit, the widget asks for new entries after the last one here.
        return [now] + changes.prefix(maxChanges)
    }
}

struct WidgetEmptyState: View {
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 4) {
            Text(LocalizedStringKey(title))
                .font(AppFont.font(12, .semibold))
                .foregroundStyle(AppColor.textPrimary)
            Text(LocalizedStringKey(message))
                .font(AppFont.font(9, .regular))
                .foregroundStyle(AppColor.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(8)
    }
}

/// Catalog lookup in the language the app chose (the snapshot's locale), for text built outside SwiftUI views.
/// SwiftUI `Text` in widgets already follows `\.locale`, which the widget views set from the snapshot.
enum WidgetL10n {
    static func string(_ key: String, locale: Locale) -> String {
        let identifier = locale.identifier
        let candidates = [identifier, locale.language.languageCode?.identifier].compactMap { $0 }
        for candidate in candidates {
            if let path = Bundle.main.path(forResource: candidate, ofType: "lproj"), let bundle = Bundle(path: path) {
                return bundle.localizedString(forKey: key, value: key, table: nil)
            }
        }
        return Bundle.main.localizedString(forKey: key, value: key, table: nil)
    }
}

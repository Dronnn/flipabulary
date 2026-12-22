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
    let missingConfiguredStack: Bool
    let missingConfiguredWordSet: Bool
    let isPlaceholder: Bool

    init(
        date: Date,
        snapshot: WidgetSnapshot,
        stackID: UUID?,
        wordSetID: UUID?,
        sort: WidgetSort,
        showTranslations: Bool,
        missingConfiguredStack: Bool,
        missingConfiguredWordSet: Bool,
        isPlaceholder: Bool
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
        self.isPlaceholder = isPlaceholder
    }

    var scopeName: String {
        sourceName ?? WidgetL10n.string("All stacks", locale: locale)
    }

    var wordsURL: URL {
        AppLinks.words(stackID: stackID, wordSetID: wordSetID)
    }

    var locale: Locale {
        if let languageCode {
            return Locale(identifier: languageCode)
        }
        return Locale.current
    }

    var localizedDate: String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.dateStyle = .full
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }

    var isStale: Bool {
        guard !isPlaceholder, generatedAt != .distantPast else { return false }
        return date.timeIntervalSince(generatedAt) > 7 * 86_400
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
        translationsOverride: Bool? = nil,
        isPlaceholder: Bool = false
    ) -> FlipWidgetEntry {
        let stackID: UUID?
        let wordSetID: UUID?
        var missingStack = false
        var missingSet = false

        if let source {
            switch source.kind {
            case .all:
                stackID = nil
                wordSetID = nil
            case .stack:
                if let id = source.stackID, snapshot.stack(id: id) != nil {
                    stackID = id
                    wordSetID = nil
                } else {
                    missingStack = true
                    stackID = snapshot.defaultStackID
                    wordSetID = nil
                }
            case .wordSet:
                if let id = source.wordSetID, snapshot.wordSet(id: id) != nil {
                    wordSetID = id
                    stackID = nil
                } else {
                    missingSet = true
                    if let id = snapshot.defaultWordSetID, snapshot.wordSet(id: id) != nil {
                        wordSetID = id
                    } else {
                        wordSetID = nil
                    }
                    stackID = nil
                }
            }
        } else if let requestedStack {
            stackID = requestedStack.isAllStacks ? nil : snapshot.resolvedStackID(requestedStack.stackID)
            wordSetID = nil
        } else if let defaultSetID = snapshot.defaultWordSetID, snapshot.wordSet(id: defaultSetID) != nil {
            wordSetID = defaultSetID
            stackID = nil
        } else if let defaultStackID = snapshot.defaultStackID, snapshot.stack(id: defaultStackID) != nil {
            wordSetID = nil
            stackID = defaultStackID
        } else {
            wordSetID = nil
            stackID = nil
        }

        return FlipWidgetEntry(
            date: date,
            snapshot: snapshot.projected(at: date),
            stackID: stackID,
            wordSetID: wordSetID,
            sort: sortOverride ?? .dueFirst,
            showTranslations: translationsOverride ?? false,
            missingConfiguredStack: missingStack,
            missingConfiguredWordSet: missingSet,
            isPlaceholder: isPlaceholder
        )
    }

    private static let maxChanges = 48

    static func timeline(
        snapshot: WidgetSnapshot,
        now: Date,
        makeEntry: (Date) -> FlipWidgetEntry
    ) -> Timeline<FlipWidgetEntry> {
        let calendar = Calendar.current
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(86_400)
        let changes = Set(snapshot.stacks.flatMap(\.cards).compactMap(\.dueAt))
            .filter { $0 > now && $0 < midnight }
            .union([midnight])
            .sorted()
        // When the day has more changes than fit, the widget asks for new entries after the last one here.
        let entries = ([now] + changes.prefix(maxChanges)).map(makeEntry)
        return Timeline(entries: entries, policy: .atEnd)
    }
}

struct WidgetHeader: View {
    let title: String
    let detail: String
    var trailing: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(LocalizedStringKey(title))
                    .font(AppFont.font(15, .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                    .lineLimit(1)
                Text(detail)
                    .font(AppFont.font(9, .regular))
                    .foregroundStyle(AppColor.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if let trailing {
                Text(trailing)
                    .font(AppFont.font(10, .medium))
                    .foregroundStyle(AppColor.textSecondary)
                    .monospacedDigit()
            }
        }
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

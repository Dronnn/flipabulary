import Foundation

/// `-WatchDemo` shows sample words without a phone, `-WatchShow back|list|open|choice|<empty state>` a screen, `-WatchStep 2` a card.
/// A release never listens.
enum WatchDebug {
    #if DEBUG
    private static let arguments = ProcessInfo.processInfo.arguments
    #else
    private static let arguments: [String] = []
    #endif

    static let isDemo = arguments.contains("-WatchDemo")
    static let step = value(of: "-WatchStep").flatMap(Int.init)

    static func shows(_ screen: String) -> Bool { value(of: "-WatchShow") == screen }

    static var empty: WatchEmptyState? {
        let states: [WatchEmptyState] = [.coming, .openPhone, .noWords, .sourceDeleted, .nothingWaiting, .nothingDifficult]
        return states.first { shows("\($0)") }
    }

    private static func value(of argument: String) -> String? {
        arguments.firstIndex(of: argument).flatMap { arguments.dropFirst($0 + 1).first }
    }
}

#if DEBUG
extension WatchCopy {
    static let demo: WatchCopy = {
        func card(_ word: String, _ translation: String, _ phonetic: String? = nil, due: Bool = false) -> WidgetCardSnapshot {
            WidgetCardSnapshot(
                id: UUID(), word: word, translation: translation, lifecycle: "learning", repeatCount: 2, threshold: 13,
                dueAt: .now.addingTimeInterval(due ? -60 : 86_400), createdAt: .now, phonetic: phonetic
            )
        }
        let german = [
            card("die Verabredung", "встреча", "[fɛɐ̯ˈʔapʁeːdʊŋ]", due: true), card("der Schlüssel", "ключ", due: true),
            card("die Aufenthaltsgenehmigung", "вид на жительство", "[ˈaʊ̯fʔɛnthaltsɡəˌneːmɪɡʊŋ]"), card("die Gewohnheit", "привычка"),
            card("pünktlich", "вовремя"), card("der Zahnarzt", "зубной врач"), card("vielleicht", "может быть")
        ]
        let english = [card("to look forward to something", "ждать с нетерпением"), card("mitigate", "смягчать")]
        func stack(_ name: String, _ cards: [WidgetCardSnapshot]) -> WidgetStackSnapshot {
            WidgetStackSnapshot(
                id: UUID(), name: name, savedCount: cards.count, dueCount: 0, learnedCount: 0, learningCount: cards.count, newCount: 0, cards: cards
            )
        }
        var snapshot = WidgetSnapshot.empty
        snapshot.generatedAt = .now
        snapshot.stacks = [stack("Немецкий B1", german), stack("Английский", english)]
        return WatchCopy(
            snapshot: snapshot,
            examples: [
                german[0].id: "Ich habe heute eine Verabredung.", german[2].id: "Sie braucht eine Aufenthaltsgenehmigung, um hier zu arbeiten."
            ],
            difficult: [german[2].id],
            languages: [snapshot.stacks[0].id: "de", snapshot.stacks[1].id: "en"]
        )
    }()
}
#endif

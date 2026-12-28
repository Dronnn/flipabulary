import AppIntents
import Foundation
import WidgetKit

/// The buttons in the Smart Stack. They change only what the watch shows.
struct TurnWatchWordIntent: AppIntent {
    static let title: LocalizedStringResource = "Turn over"
    static let isDiscoverable = false

    /// The card to turn. Without one the next word comes.
    @Parameter(title: "Word") var cardID: String?

    init() {}
    init(turning card: UUID?) { cardID = card?.uuidString }

    /// On the main actor and without a pause: two quick taps never work on the same old place.
    @MainActor
    func perform() async throws -> some IntentResult {
        var word: WatchWord = WatchStore.read(.word) ?? .init()
        let card = cardID.flatMap(UUID.init(uuidString:))
        if let card { word.turn(card, at: .now, calendar: .current) } else { word.goOn() }
        WatchStore.write(word, .word)
        // The same word stands on the watch face.
        if card == nil { WidgetCenter.shared.reloadAllTimelines() }
        return .result()
    }
}

import AppIntents
import Foundation
import WidgetKit

/// The buttons in the Smart Stack. They change only what the watch shows.
struct TurnWatchWordIntent: AppIntent {
    static let title: LocalizedStringResource = "Turn over"
    static let isDiscoverable = false

    @Parameter(title: "Next") var goesOn: Bool

    init() {}
    init(goesOn: Bool) { self.goesOn = goesOn }

    /// On the main actor and without a pause: two quick taps never work on the same old place.
    @MainActor
    func perform() async throws -> some IntentResult {
        var word: WatchWord = WatchStore.read(.word) ?? .init()
        if goesOn { word.goOn(at: .now, calendar: .current) } else { word.turn(at: .now, calendar: .current) }
        WatchStore.write(word, .word)
        // The same word stands on the watch face.
        if goesOn { WidgetCenter.shared.reloadAllTimelines() }
        return .result()
    }
}

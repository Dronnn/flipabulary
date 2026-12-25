import SwiftUI
import WidgetKit

@main
struct FlipabularyWidgetsBundle: WidgetBundle {
    var body: some Widget {
        FlipabularySummaryWidget()
        FlipabularyListWidget()
        FlipabularyCardWidget()
        FlipabularyCountdownWidget()
        LockWordUnderClockWidget()
        LockWordAboveClockWidget()
        LockDueWidget()
        LiveWordsWidget()
    }
}

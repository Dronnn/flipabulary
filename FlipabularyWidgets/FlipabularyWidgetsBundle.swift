import SwiftUI
import WidgetKit

@main
struct FlipabularyWidgetsBundle: WidgetBundle {
    var body: some Widget {
        FlipabularySummaryWidget()
        FlipabularyListWidget()
        LockWordUnderClockWidget()
        LockWordAboveClockWidget()
        LockDueWidget()
        LiveWordsWidget()
    }
}

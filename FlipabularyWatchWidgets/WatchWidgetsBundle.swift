import SwiftUI
import WidgetKit

@main
struct WatchWidgetsBundle: WidgetBundle {
    var body: some Widget {
        WordWidget()
        WordOnlyWidget()
        TwoWordsWidget()
        WaitingWidget()
        LearnedWidget()
    }
}

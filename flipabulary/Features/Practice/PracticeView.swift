import SwiftUI

/// Practice from the setup to the end of the round, in one cover.
struct PracticeView: View {
    @Environment(AppEnvironment.self) private var app
    let launch: PracticeLaunch
    @State private var run: PracticeRun?

    init(launch: PracticeLaunch) {
        self.launch = launch
        _run = State(initialValue: launch.run)
    }

    var body: some View {
        if let run {
            PracticeSessionView(run: run) { app.router.practice = nil }
                .transition(.opacity)
        } else {
            PracticeSetupView(scope: launch.scope) { run in
                withAnimation(.easeInOut(duration: 0.25)) { self.run = run }
            }
        }
    }
}

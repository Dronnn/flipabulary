import SwiftUI

struct LearningRulesView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss
    let stackID: UUID
    var showsClose: Bool = false
    @State private var showSupport = false

    private var rules: LearningRules {
        app.library.stack(id: stackID)?.effectiveRules(global: app.preferences.preferences.rules)
            ?? app.preferences.preferences.rules
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Every stack has its own steps, so the rules always say whose they are.
                if let stack = app.library.stack(id: stackID) {
                    Label { Text(verbatim: stack.displayName) } icon: { Image(systemName: "rectangle.stack.fill") }
                        .font(AppFont.font(13, .semibold))
                        .foregroundStyle(AppColor.accentInk)
                        .accessibilityIdentifier("rules.stack")
                }
                SectionHeader(title: "Why there is a pause")
                GroupedSurface {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Why can't I repeat right away?")
                            .font(AppFont.fieldValue())
                        Text("It is on purpose. Right after an answer the word is still fresh in your memory, and a repeat gives almost nothing. Let at least a minute pass, think of something else, and you will have to recall the word. That is how it stays for long.")
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                SectionHeader(title: "Ladder of repeats")
                RepeatLadderView(
                    title: L10n.format("From %@ to 1 month", RepeatLadder(rules: rules).text(0)),
                    ladder: RepeatLadder(rules: rules), isOverview: true
                )
                .padding(16)
                .raisedSurface()
                .accessibilityIdentifier("rules.ladder")
                Text("Good moves a word one step up, Again back to the start.")
                    .font(AppFont.caption())
                    .padding(.horizontal, 4)
                SectionHeader(title: "Learning steps")
                GroupedSurface {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(rules.steps.map(duration).joined(separator: " · "))
                            .font(AppFont.fieldValue())
                        Text("Complete every learning interval before starting long-term reviews. Change learning steps in stack settings.")
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                SectionHeader(title: "Long-term reviews")
                GroupedSurface {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("1d · 3d · 7d · 14d · 1 month")
                            .font(AppFont.fieldValue())
                        Text("Each interval starts after the previous correct answer. When a long-term review becomes due, the repeat count decreases by one, once.")
                        Text("Good advances to the next interval. Again at any stage restarts learning from the first interval.")
                        Text("Overdue words stay due until answered. Early practice does not skip an interval. A correct final monthly review completes learning.")
                        Text("Editing the repeat count changes only the counter, not the learning stage.")
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityIdentifier("rules.sequence")
                GroupedSurface {
                    SettingsRow(title: "Support Flipabulary", showsChevron: true) { showSupport = true }
                }
            }
            .font(AppFont.body())
            .foregroundStyle(AppColor.textSecondary)
            .padding(20)
            .frame(maxWidth: 820)
            .frame(maxWidth: .infinity)
        }
        .pageBackground()
        .fullScreenCover(isPresented: $showSupport) {
            SupportView(purchasing: app.purchasing).environment(app)
        }
        .navigationTitle("Learning rules")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            if showsClose {
                ToolbarItem(placement: .topBarLeading) { Button("Close") { dismiss() } }
            }
        }
    }

    private func duration(_ seconds: TimeInterval) -> String {
        DurationFormatting.step(seconds)
    }
}

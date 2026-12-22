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

/// The way into Practice on the Words screen.
struct PracticeEntryRow: View {
    @Environment(AppEnvironment.self) private var app
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(AppColor.accentInk)
                    .frame(width: 44, height: 44)
                    .background(AppColor.accentSoft, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("Cram")
                        .font(AppFont.font(16, .bold))
                        .foregroundStyle(AppColor.textPrimary)
                    Text("Quiz, pairs, letters and more")
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textSecondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                if let badge = app.services.practiceAccess.badge {
                    Text(LocalizedStringKey(badge))
                        .font(AppFont.font(11, .semibold))
                        .foregroundStyle(AppColor.accentInk)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(AppColor.accentSoft, in: Capsule())
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppColor.textMuted)
            }
            .padding(10)
            .raisedSurface()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("words.practice")
    }
}

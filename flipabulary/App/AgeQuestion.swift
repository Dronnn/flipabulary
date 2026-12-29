import SwiftUI
#if canImport(DeclaredAgeRange)
import DeclaredAgeRange
#endif

extension View {
    /// The question comes over the uncovered main screen of this window, never in the way of another screen.
    @ViewBuilder
    func asksForAgeSignal() -> some View {
        #if canImport(DeclaredAgeRange)
        if #available(iOS 26.4, *) { modifier(AgeSignalQuestion()) } else { self }
        #else
        self
        #endif
    }
}

extension View {
    /// Before the first request for a set: where the system has to be asked for the age, its answer comes before ours.
    /// Goes on with false when that answer is still open.
    @ViewBuilder
    func checksAge(_ isChecking: Binding<Bool>, then go: @escaping @MainActor (Bool) -> Void) -> some View {
        #if canImport(DeclaredAgeRange)
        if #available(iOS 26.4, *) { modifier(AgeCheck(isChecking: isChecking, go: go)) } else { modifier(NoAgeCheck(isChecking: isChecking, go: go)) }
        #else
        modifier(NoAgeCheck(isChecking: isChecking, go: go))
        #endif
    }
}

private struct NoAgeCheck: ViewModifier {
    @Binding var isChecking: Bool
    let go: @MainActor (Bool) -> Void

    func body(content: Content) -> some View {
        content.onChange(of: isChecking) { _, isOn in
            guard isOn else { return }
            isChecking = false
            go(true)
        }
    }
}

#if canImport(DeclaredAgeRange)
@available(iOS 26.4, *)
private struct AgeCheck: ViewModifier {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.requestAgeRange) private var requestAgeRange
    @Binding var isChecking: Bool
    let go: @MainActor (Bool) -> Void

    func body(content: Content) -> some View {
        content.onChange(of: isChecking) { _, isOn in
            guard isOn else { return }
            Task {
                var isSettled = true
                if !DebugLaunch.has("-UITestInMemory") {
                    isSettled = await app.services.ageSignal.askIfRequired(mayAsk: { true }) { try await app.tellAge(requestAgeRange) }
                }
                isChecking = false
                go(isSettled)
            }
        }
    }
}

@available(iOS 26.4, *)
private extension AppEnvironment {
    func tellAge(_ request: DeclaredAgeRangeAction) async throws {
        if case .sharing(let range) = try await request(ageGates: 13, 16, 18) {
            services.topicSets.systemTold(from: range.lowerBound, to: range.upperBound)
        }
    }
}

@available(iOS 26.4, *)
private struct AgeSignalQuestion: ViewModifier {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.requestAgeRange) private var requestAgeRange

    func body(content: Content) -> some View {
        content.task(id: scenePhase == .active && app.isMainScreenFree) {
            guard !DebugLaunch.has("-UITestInMemory"), !DebugLaunch.hostsUnitTests else { return }
            // What's New and links come first.
            guard (try? await Task.sleep(for: .seconds(2))) != nil else { return }
            // Its own task: the window of the system makes the app inactive, which must not stop the question.
            Task {
                await app.services.ageSignal.askIfRequired(mayAsk: { app.isActive && app.isMainScreenFree }) {
                    try await app.tellAge(requestAgeRange)
                }
            }
        }
    }
}
#endif

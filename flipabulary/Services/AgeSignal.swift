import SwiftUI
#if canImport(DeclaredAgeRange)
import DeclaredAgeRange
#endif

/// Some regions, as California from 2027, want every app to ask the system once for the age range of its user.
/// Only the word sets by AI depend on it: `TopicSets` keeps the group (under 13, teen, adult), on this device.
@MainActor
final class AgeSignal {
    private let marker: URL
    private let isRequired: () async throws -> Bool
    private var isAsking = false

    /// The marker stays out of backups: the law speaks of every device.
    init(
        marker: URL = .applicationSupportDirectory.appending(path: "AgeSignalAsked"),
        isRequired: @escaping () async throws -> Bool = AgeSignal.systemRequires
    ) {
        self.marker = marker
        self.isRequired = isRequired
    }

    var wasAsked: Bool { FileManager.default.fileExists(atPath: marker.path) }

    /// Asks at most once on a device. A failure is silent and never keeps anybody from the app.
    func askIfRequired(mayAsk: () -> Bool, request: () async throws -> Void) async {
        guard !isAsking, !wasAsked else { return }
        isAsking = true
        defer { isAsking = false }
        // Another screen may have opened while the system was looking up the region.
        guard (try? await isRequired()) == true, mayAsk() else { return }
        do {
            try await request()
        } catch {
            guard Self.isAnswer(error) else { return }
        }
        remember()
    }

    private func remember() {
        try? FileManager.default.createDirectory(at: marker.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data().write(to: marker)
        var url = marker
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }

    nonisolated static func systemRequires() async throws -> Bool {
        #if canImport(DeclaredAgeRange)
        #if DEBUG
        if DebugLaunch.has("-DebugAgeSignal") { return true }
        #endif
        guard #available(iOS 26.4, *) else { return false }
        return try await AgeRangeService.shared.requiredRegulatoryFeatures.contains(.declaredAgeRangeRequired)
        #else
        return false
        #endif
    }

    /// The system reports a refusal as an error too. Any other error leaves the question for later.
    nonisolated static func isAnswer(_ error: any Error) -> Bool {
        #if canImport(DeclaredAgeRange)
        guard #available(iOS 26.0, *), let error = error as? AgeRangeService.Error else { return false }
        if #available(iOS 27.0, *), error == .declinedOnboarding { return true }
        return error == .notAvailable
        #else
        return false
        #endif
    }
}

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

#if canImport(DeclaredAgeRange)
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
                    if case .sharing(let range) = try await requestAgeRange(ageGates: 13, 16, 18) {
                        app.services.topicSets.systemTold(from: range.lowerBound, to: range.upperBound)
                    }
                }
            }
        }
    }
}
#endif

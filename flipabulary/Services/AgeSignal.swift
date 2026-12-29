import Foundation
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
    /// Its second name: version 1.8 asked and kept no answer, so the group is still to be told.
    init(
        marker: URL = .applicationSupportDirectory.appending(path: "AgeGroupAsked"),
        isRequired: @escaping () async throws -> Bool = AgeSignal.systemRequires
    ) {
        self.marker = marker
        self.isRequired = isRequired
    }

    var wasAsked: Bool { FileManager.default.fileExists(atPath: marker.path) }

    /// Asks at most once on a device. A failure is silent and never keeps anybody from the app.
    /// False when the question is still open: the law wants an answer, and only the connection or the moment was wrong.
    @discardableResult
    func askIfRequired(mayAsk: () -> Bool, request: () async throws -> Void) async -> Bool {
        // The other window waits for the same answer.
        while isAsking {
            guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return false }
        }
        guard !wasAsked else { return true }
        isAsking = true
        defer { isAsking = false }
        // Another screen may have opened while the system was looking up the region.
        do {
            guard try await isRequired() else { return true }
        } catch {
            return !Self.isConnection(error)
        }
        guard mayAsk() else { return false }
        do {
            try await request()
        } catch {
            guard Self.isAnswer(error) else { return !Self.isConnection(error) }
        }
        remember()
        return true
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

    /// Worth another try. With any other error the system cannot tell the age, and our own question counts.
    nonisolated static func isConnection(_ error: any Error) -> Bool {
        #if canImport(DeclaredAgeRange)
        if #available(iOS 27.0, *), let error = error as? AgeRangeService.Error { return error == .network }
        #endif
        return error is URLError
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

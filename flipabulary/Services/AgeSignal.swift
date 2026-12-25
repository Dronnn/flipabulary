import UIKit
#if canImport(DeclaredAgeRange)
import DeclaredAgeRange
#endif

/// Some regions, as California from 2027, want every app to ask the system once for the age range of its user.
/// Nothing in Flipabulary depends on age: the answer is neither read, kept nor sent.
@MainActor
final class AgeSignal {
    static let askedKey = "flipabulary.ageSignal.asked"

    private let defaults: UserDefaults
    private let isRequired: () async throws -> Bool
    private let request: (UIViewController) async throws -> Void
    private var isAsking = false

    init(
        defaults: UserDefaults = .standard,
        isRequired: @escaping () async throws -> Bool = AgeSignal.systemRequires,
        request: @escaping (UIViewController) async throws -> Void = AgeSignal.askSystem
    ) {
        self.defaults = defaults
        self.isRequired = isRequired
        self.request = request
    }

    /// Asks at most once on an installation. A failure is silent and never keeps anybody from the app.
    func askIfRequired(in viewController: UIViewController) async {
        guard !isAsking, !defaults.bool(forKey: Self.askedKey) else { return }
        isAsking = true
        defer { isAsking = false }
        do {
            guard try await isRequired() else { return }
        } catch {
            return
        }
        do {
            try await request(viewController)
        } catch {
            guard Self.isAnswer(error) else { return }
        }
        defaults.set(true, forKey: Self.askedKey)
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

    static func askSystem(in viewController: UIViewController) async throws {
        #if canImport(DeclaredAgeRange)
        guard #available(iOS 26.0, *) else { return }
        _ = try await AgeRangeService.shared.requestAgeRange(ageGates: 13, 16, 18, in: viewController)
        #endif
    }

    /// The system reports a refusal as an error too. Any other error leaves the question for the next launch.
    static func isAnswer(_ error: any Error) -> Bool {
        #if canImport(DeclaredAgeRange)
        guard #available(iOS 26.0, *), let error = error as? AgeRangeService.Error else { return false }
        if #available(iOS 27.0, *), error == .declinedOnboarding { return true }
        return error == .notAvailable
        #else
        return false
        #endif
    }
}

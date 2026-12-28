import UIKit
#if canImport(PermissionKit)
import PermissionKit
#endif

/// The parent answers on the own phone, in a request drawn by the system. The app never decides who a parent is.
@MainActor
protocol ParentAsking: AnyObject {
    /// The parent can also type the Screen Time passcode on this phone.
    var canAskInPerson: Bool { get }
    func ask(_ description: String, inPerson: Bool) async -> ParentAnswer
    /// Answers that come later, also after the app was closed.
    func observe(_ onAnswer: @escaping @MainActor (Bool) -> Void)
}

enum ParentAnswer: Equatable {
    case approved, declined, sent, cancelled
    /// No child account in Family Sharing, or a system that cannot ask.
    case impossible
}

@MainActor
final class SystemParentAsking: ParentAsking {
    private var listener: Task<Void, Never>?

    var canAskInPerson: Bool {
        #if canImport(PermissionKit)
        if #available(iOS 27.0, *) { return true }
        #endif
        return false
    }

    func ask(_ description: String, inPerson: Bool) async -> ParentAnswer {
        #if canImport(PermissionKit)
        guard #available(iOS 26.2, *), let screen = Self.topController else { return .impossible }
        let question = PermissionQuestion(significantAppUpdateTopic: SignificantAppUpdateTopic(description: description))
        do {
            if #available(iOS 27.0, *) {
                switch try await AskCenter.shared.askSignificantChangePermission(
                    for: question, permissionFlow: inPerson ? .approveInPerson : .askToApprove, in: screen
                ) {
                case .askToApprove(let didSend): return didSend ? .sent : .cancelled
                case .approveInPerson(let approved): return approved ? .approved : .declined
                case .cancel: return .cancelled
                @unknown default: return .cancelled
                }
            }
            try await AskCenter.shared.ask(question, in: screen)
            return .sent
        } catch {
            return .impossible
        }
        #else
        return .impossible
        #endif
    }

    func observe(_ onAnswer: @escaping @MainActor (Bool) -> Void) {
        #if canImport(PermissionKit)
        guard #available(iOS 26.2, *), listener == nil else { return }
        listener = Task {
            for await response in AskCenter.shared.responses(for: SignificantAppUpdateTopic.self) {
                onAnswer(response.choice.answer == .approval)
            }
        }
        #endif
    }

    private static var topController: UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = (scenes.first { $0.activationState == .foregroundActive } ?? scenes.first)?.keyWindow
        var controller = window?.rootViewController
        while let next = controller?.presentedViewController { controller = next }
        return controller
    }
}

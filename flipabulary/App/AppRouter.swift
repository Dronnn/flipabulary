import Foundation
import Observation
import SwiftUI

enum AppRoute: Hashable {
    case stacks
    case stackSettings(UUID)
    case stackRules(UUID)
    case settings
    case widgets
    case lockScreen(LockScreenPage)
    case reminders
    case voice
    /// The voices of one language, by its code.
    case voices(String)
    case importExport
    /// The same page with this stack chosen.
    case export(UUID)
    case library
    /// The collection opens when the language is chosen.
    case libraryLanguage(LibraryCollection?)
    case libraryCollection(LibraryCollection)
    case whatIsFree
    case ownAI
    case watch
    case statistics(UUID?, rangeDays: Int = 30)
    case newFromWords
    case games
    case gameResults
    case gameHelp
}

enum EditorTarget: Identifiable, Hashable {
    case new(stackID: UUID?)
    case edit(UUID)

    var id: String {
        switch self {
        case .new(let stackID): "new-\(stackID?.uuidString ?? "all")"
        case .edit(let id): "edit-\(id.uuidString)"
        }
    }

    var cardID: UUID? {
        if case .edit(let id) = self { return id }
        return nil
    }
}

struct ReviewLaunch: Identifiable, Hashable {
    let id: UUID
}

/// Opens Practice: the setup first, then the questions.
struct PracticeLaunch: Identifiable {
    let id = UUID()
    var scope = PracticeScope.all
    /// Set by a debug route; otherwise the learner chooses in the setup.
    var run: PracticeRun?
}

struct StackFillLaunch: Identifiable, Equatable {
    /// The stack.
    let id: UUID
}

struct DonationOffer: Identifiable {
    let id = UUID()
    /// Nil when the words on the Lock Screen are the reason.
    let learnedWords: Int?
}

struct ScopePickerState: Identifiable, Hashable {
    let id = UUID()
    var stacks: [StackDisplayModel]
}

struct ToastAction {
    let title: String
    let perform: @MainActor () -> Void
}

struct ToastMessage: Identifiable {
    let id = UUID()
    var text: String
    var secondText: String? = nil
    var action: ToastAction? = nil
    var secondAction: ToastAction? = nil

    var duration: TimeInterval { secondText != nil || secondAction != nil ? 8 : action != nil ? 5 : 3 }
}

@MainActor
@Observable
final class AppRouter {
    var path: [AppRoute] = []
    var editorTarget: EditorTarget?
    var supportVisible = false
    var topicSetVisible = false
    var aiHelperVisible = false
    /// The stack whose cards are being completed.
    var stackFill: StackFillLaunch?
    var whatsNewVisible = false
    /// A question of the word list itself is open.
    var listAsks = false
    var donationOffer: DonationOffer?
    /// What a closing sheet or review asked to open next: two covers cannot change places at once.
    var afterClosing: (@MainActor () -> Void)?
    var reviewLaunch: ReviewLaunch?
    var practice: PracticeLaunch?
    var game: GameLaunch?
    /// Words from the results that the games shall take.
    var gameWords: [UUID]?
    var scopePicker: ScopePickerState?
    var toast: ToastMessage?
    /// A file from another app, waiting for the import screen to read it.
    var fileToImport: URL?
    /// An open editor holds text that is not saved yet.
    var hasUnsavedText = false
    /// The same for the window with one line of a list that is not saved itself.
    var hasUnsavedLine = false
    /// Words of a collection were corrected by hand and are not saved yet.
    var hasUnsavedCorrections = false
    /// The settings sheet is open over a review, so its time does not run.
    var reviewIsCovered = false

    func push(_ route: AppRoute) {
        path.append(route)
    }

    func popToRoot() {
        path.removeAll()
    }

    func showToast(_ text: String, secondText: String? = nil, action: ToastAction? = nil, secondAction: ToastAction? = nil) {
        let message = ToastMessage(text: text, secondText: secondText, action: action, secondAction: secondAction)
        toast = message
        let spoken = [text, secondText].compactMap { $0 }.map(L10n.text).joined(separator: " ")
        AccessibilityNotification.Announcement(spoken).post()
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(message.duration))
            if toast?.id == message.id {
                toast = nil
            }
        }
    }

    /// Closes everything that covers the main screen. True when something was open.
    func closeCovers() -> Bool {
        let wasCovered = isCovered
        editorTarget = nil
        reviewLaunch = nil
        practice = nil
        game = nil
        scopePicker = nil
        supportVisible = false
        topicSetVisible = false
        aiHelperVisible = false
        stackFill = nil
        whatsNewVisible = false
        donationOffer = nil
        afterClosing = nil
        return wasCovered
    }

    var isCovered: Bool {
        editorTarget != nil || reviewLaunch != nil || practice != nil || scopePicker != nil || supportVisible || whatsNewVisible
            || donationOffer != nil || game != nil || topicSetVisible || aiHelperVisible || stackFill != nil
    }

    /// A link that came while text was typed opens when nothing of this is left.
    var keepsLinksWaiting: Bool { holdsText || isCovered }
    var holdsText: Bool { hasUnsavedText || hasUnsavedLine || hasUnsavedCorrections }

    func openNext() {
        let next = afterClosing
        afterClosing = nil
        next?()
    }

    func presentEditor(_ target: EditorTarget) {
        editorTarget = target
    }
}

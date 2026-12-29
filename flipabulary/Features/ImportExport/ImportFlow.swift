import SwiftUI
import UniformTypeIdentifiers

/// From a file or the clipboard over the preview into a stack: the same on every screen that offers it.
@MainActor
@Observable
final class ImportFlow {
    var isPickingFile = false
    private(set) var format = ImportFormat.csv
    var plan: ImportPlan?
    var errorMessage: String?
    /// A list of words alone is an import when something can translate it.
    @ObservationIgnored var isAIOffered = false
    /// Said on the page itself when it lies over other windows, where no toast is seen.
    var staysOnPage = false
    private(set) var result: String?
    private struct Undo {
        let id: UUID
        let perform: @MainActor () -> Void
    }

    /// Of the last import, on a page that says its result itself.
    private var last: Undo?
    /// Of imports whose words are not on the phone yet: another import does not take them away.
    private var unsaved: [Undo] = []

    /// For the page.
    var undo: (@MainActor () -> Void)? { staysOnPage ? (last ?? unsaved.last)?.perform : nil }
    /// For the warning above everything, unless the page offers the same.
    var undoOfUnsaved: (@MainActor () -> Void)? {
        guard let undo = unsaved.last, !staysOnPage || last.map({ $0.id != undo.id }) == true else { return nil }
        return undo.perform
    }
    private(set) var loading: Task<Void, Never>?
    /// Opens when the preview is closed.
    fileprivate var stackToFill: UUID?
    /// Known when the list comes from a request of ours.
    @ObservationIgnored var languages: (word: TopicLanguage?, translation: TopicLanguage?)?

    func pickFile(_ format: ImportFormat) {
        self.format = format
        isPickingFile = true
    }

    /// `name`: of the new stack.
    func paste(name: String = L10n.text("Imported words")) {
        errorMessage = nil
        result = nil
        last = nil
        guard let text = UIPasteboard.general.string.nonBlank else {
            errorMessage = L10n.text("There is no text to paste. Copy the list first.")
            return
        }
        read { try ImportExportService.parsePasted(text, name: name) }
    }

    func open(_ url: URL, format: ImportFormat) {
        errorMessage = nil
        result = nil
        last = nil
        read { try Self.plan(from: url, format: format) }
    }

    func cannotRead() { errorMessage = L10n.text("The file could not be read.") }

    /// In the background: a large deck takes seconds.
    private func read(_ work: @escaping @Sendable () throws -> ImportPlan) {
        loading?.cancel()
        plan = nil
        loading = Task {
            let result = await Task.detached(priority: .userInitiated) { Result(catching: work) }.value
            // Another file was opened meanwhile: that one counts.
            guard !Task.isCancelled else { return }
            switch result {
            case .success(var new):
                if new.totalCards == 0, !isAIOffered {
                    let isTranslatorThere = await PhoneTranslator.isThere
                    guard !Task.isCancelled else { return }
                    guard isTranslatorThere else {
                        errorMessage = Self.message(for: ImportExportError.noValidRows)
                        break
                    }
                }
                new.wordLanguageCode = languages?.word?.code
                new.translationLanguageCode = languages?.translation?.code
                plan = new
            case .failure(let error): errorMessage = Self.message(for: error)
            }
            loading = nil
        }
    }

    private nonisolated static func plan(from url: URL, format: ImportFormat) throws -> ImportPlan {
        let access = url.startAccessingSecurityScopedResource()
        defer {
            if access { url.stopAccessingSecurityScopedResource() }
            // Some apps hand over a copy in our own inbox instead of their file. Only that one is ours to remove.
            let inbox = URL.documentsDirectory.appending(path: "Inbox").resolvingSymlinksInPath()
            if url.deletingLastPathComponent().resolvingSymlinksInPath().path == inbox.path {
                try? FileManager.default.removeItem(at: url)
            }
        }
        // A deck with its pictures and sounds can be larger than the memory; only its words are read.
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        return switch format {
        case .csv: try ImportExportService.parseCSV(data: data, fileName: url.lastPathComponent)
        case .anki: try ImportExportService.parseAnki(data: data, fileName: url.lastPathComponent)
        }
    }

    static func message(for error: Error) -> String {
        guard let error = error as? ImportExportError else { return L10n.text("Import failed.") }
        return switch error {
        case .unreadableFile: L10n.text("The file could not be read.")
        case .invalidCSV, .noValidRows: L10n.text("No valid cards were found. Check the file and column layout.")
        case .modernAnki: L10n.text("This Anki file uses the modern compressed format. Re-export it with Support older Anki versions enabled.")
        case .invalidAnki, .unsupportedArchive: L10n.text("This file is not a supported Anki package.")
        }
    }

    // MARK: After the import

    func report(_ imported: ImportSummary, in app: AppEnvironment) {
        var summary = imported
        for (stackID, words) in imported.waiting {
            let new = app.services.stackFills.keep(words, for: stackID)
            summary.waiting[stackID] = new.isEmpty ? nil : new
            summary.skipped += words.count - new.count
        }
        if !summary.waiting.isEmpty, app.services.stackFills.isUnsaved { return warn(summary, in: app) }
        // Everything waits for the AI: straight to it. Otherwise the result comes first.
        if summary.waiting.count == 1, summary.imported == 0, !staysOnPage { return stackToFill = summary.waiting.keys.first }
        let waiting = summary.waiting.count == 1 ? summary.waiting.first : nil
        var message = L10n.format("Imported %lld words.", summary.imported)
        if let waiting {
            message += " " + L10n.format("%lld words wait for a translation.", waiting.value.count)
        } else if !summary.waiting.isEmpty { message += " " + L10n.text("Words without a translation wait in the settings of their stacks.") }
        if summary.skipped > 0 { message += " " + L10n.format("%lld rows were skipped.", summary.skipped) }
        if staysOnPage {
            result = message
            last = undo(of: summary, in: app)
            return AccessibilityNotification.Announcement(message).post()
        }
        let stackID = summary.stacks.count == 1 ? app.library.stack(named: summary.stacks[0])?.id : nil
        let show = ToastAction(title: "Show words") { [app] in app.showWords(stackID: stackID) }
        let fill = waiting.map { waiting in
            ToastAction(title: "Fill in with the AI") { [app] in app.router.stackFill = StackFillLaunch(id: waiting.key) }
        }
        app.router.showToast(message, action: fill ?? show, secondAction: ToastAction(title: "Undo") { self.takeBack(summary, in: app) })
    }

    /// The page says it above everything until the words that wait are on the phone, and offers the undo as long.
    private func warn(_ summary: ImportSummary, in app: AppEnvironment) {
        app.haptics.error()
        let undo = undo(of: summary, in: app)
        unsaved.append(undo)
        guard !staysOnPage else { return last = undo }
        app.router.showToast(summary.imported > 0 ? L10n.format("Imported %lld words.", summary.imported)
            : L10n.format("%lld words wait for a translation.", summary.waiting.values.joined().count))
    }

    private func undo(of summary: ImportSummary, in app: AppEnvironment) -> Undo {
        let id = UUID()
        return Undo(id: id) { [weak self] in
            guard let self, takeBack(summary, in: app) else { return }
            if last?.id == id { last = nil }
            unsaved.removeAll { $0.id == id }
        }
    }

    /// The words that waited could be saved after all.
    fileprivate func waitingWordsAreSaved() { unsaved = [] }

    /// False when nothing was taken back.
    @discardableResult
    private func takeBack(_ summary: ImportSummary, in app: AppEnvironment) -> Bool {
        errorMessage = nil
        let message: String
        let mine = summary.cardIDs.union(summary.waiting.values.joined().map(\.id)), fills = app.services.stackFills
        // Words that came into the new stack since then, and what the AI does with them.
        let inUse = summary.newStackIDs.filter { id in
            !mine.isSuperset(of: fills.words(of: id).map(\.id)) || !mine.isSuperset(of: fills.run(of: id)?.items.map(\.id) ?? [])
        }
        // The words that wait go first: with their stack gone they would come back at the next start.
        let restore = fills.wayBack(for: Array(summary.waiting.keys)), waited = Set(summary.waiting.values.joined().map(\.id))
        for (stackID, words) in summary.waiting { fills.forgetWords(Set(words.map(\.id)), of: stackID) }
        let done: Result<Int, LibraryWriteError> = fills.wouldComeBack(waited)
            ? .failure(.storage(L10n.text("The words could not be saved on this phone. Do not close the app, make some room and try again.")))
            : app.library.takeBack(summary, keeping: inUse)
        switch done {
        case .success(let stayed):
            for id in summary.newStackIDs.subtracting(inUse) where app.library.stack(id: id) == nil { fills.stackIsGone(id, movedTo: nil) }
            app.dropMissingStack()
            app.haptics.success()
            message = stayed == 0 ? L10n.text("Everything is as it was.")
                : L10n.format("%lld words stay: they were changed or learned meanwhile.", stayed)
        case .failure(let error):
            restore()
            app.haptics.error()
            if staysOnPage {
                (result, errorMessage) = (nil, error.localizedDescription)
            } else {
                app.router.showToast(error.localizedDescription, action: ToastAction(title: "Undo") { self.takeBack(summary, in: app) })
            }
            return false
        }
        if staysOnPage {
            result = message
            AccessibilityNotification.Announcement(message).post()
        } else {
            app.router.showToast(message)
        }
        return true
    }
}

extension View {
    func importsLists(_ flow: ImportFlow) -> some View { modifier(ImportWindows(flow: flow)) }
}

private struct ImportWindows: ViewModifier {
    @Bindable var flow: ImportFlow
    @Environment(AppEnvironment.self) private var app

    private static let textTypes: [UTType] = [.commaSeparatedText, .tabSeparatedText, .plainText, .text]
    private static let ankiTypes = ["apkg", "colpkg"].compactMap { UTType(filenameExtension: $0) } + [.zip, .data]

    func body(content: Content) -> some View {
        content
            .warnsOfUnsavedWords(undo: flow.undoOfUnsaved)
            .onChange(of: app.services.stackFills.isUnsaved) { _, isUnsaved in if !isUnsaved { flow.waitingWordsAreSaved() } }
            .overlay {
                if flow.loading != nil {
                    ProgressView()
                        .padding(20)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
            .fileImporter(isPresented: $flow.isPickingFile, allowedContentTypes: flow.format == .csv ? Self.textTypes : Self.ankiTypes) { result in
                if case .success(let url) = result { flow.open(url, format: flow.format) } else { flow.cannotRead() }
            }
            .onChange(of: app.services.topicSets.isOffered, initial: true) { _, isOffered in flow.isAIOffered = isOffered }
            .sheet(item: $flow.plan, onDismiss: {
                guard let stackID = flow.stackToFill else { return }
                flow.stackToFill = nil
                app.router.stackFill = StackFillLaunch(id: stackID)
            }) { plan in
                ImportPreviewView(plan: plan) { flow.report($0, in: app) }
                    .environment(app)
            }
    }
}

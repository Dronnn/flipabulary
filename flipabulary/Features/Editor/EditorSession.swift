import Foundation
import Observation
import SwiftData

/// The word in an open editor: what it shows, what was there when it opened, and the text that must not get lost.
@MainActor
@Observable
final class EditorSession {
    var draft = CardDraft()
    /// What the editor showed when it was opened or saved, to tell typed changes from the saved word.
    private(set) var opened = CardDraft()
    /// Nil for a new word.
    private(set) var card: VocabularyCard?
    /// A new word keeps it as its own number when it is saved: the AI counts a card by it.
    private(set) var draftID = UUID()
    private var isLoaded = false

    enum Start { case plain, textIsBack, wordIsGone }

    var hasTypedText: Bool { draft != opened }

    /// Nil when it was loaded before.
    func load(_ target: EditorTarget, selectedStackID: UUID?, library: LibraryService, drafts: DraftStore) -> Start? {
        guard !isLoaded else { return nil }
        isLoaded = true
        switch target {
        case .new(let stackID):
            opened.stackID = stackID ?? selectedStackID ?? library.defaultStack()?.id
        case .edit(let id):
            guard let card = library.card(id: id) else { return .wordIsGone }
            self.card = card
            opened = CardDraft(card: card)
        }
        draft = opened
        guard let unsaved = drafts.take(cardID: card?.id) else { return .plain }
        // The other half of the pair was changed since: the text comes back as a word of its own.
        if card != nil, unsaved.draft.mixesWords(with: opened, opened: unsaved.opened) {
            drafts.detach(unsaved.id)
            drafts.release(unsaved.id)
            return .plain
        }
        draftID = unsaved.id
        draft = unsaved.draft.rebased(from: unsaved.opened, onto: opened)
        if library.stack(id: draft.stackID) == nil { draft.stackID = opened.stackID }
        return hasTypedText ? .textIsBack : .plain
    }

    // MARK: Text that is not saved

    func keepText(in drafts: DraftStore) {
        guard isLoaded, hasTypedText else { return }
        drafts.save(UnsavedWord(id: draftID, cardID: card?.id, opened: openedForTyping, draft: draft, date: Date()))
    }

    /// The window was closed over typed text: it comes back with the next editor.
    func close(_ drafts: DraftStore) {
        guard hasTypedText else { return drafts.remove(draftID) }
        keepText(in: drafts)
        drafts.release(draftID)
    }

    func discard() { draft = opened }

    /// Without a saved word, new or deleted meanwhile, everything in the editor counts as typed.
    private var openedForTyping: CardDraft { card == nil ? CardDraft() : opened }

    // MARK: Saving

    /// The word may have been saved in another window meanwhile.
    /// - Parameter isWrittenByAI: written by hand over there counts more than a text of the AI nobody touched here.
    func takeChangesFromOtherWindows(isWrittenByAI: (CardText) -> Bool) {
        guard let card else { return }
        let saved = CardDraft(card: card)
        let written = CardText.allCases.filter(isWrittenByAI), before = draft
        for text in written where !saved.isBlank(text) { draft[keyPath: text.inDraft] = opened[keyPath: text.inDraft] }
        // Both stay: the word of the other window where it is, the one of this window as a new word.
        if draft.mixesWords(with: saved, opened: opened) { return self.card = nil }
        draft = draft.rebased(from: opened, onto: saved)
        // It has become another word over there: an example written for the old one does not belong to it.
        if draft.word != before.word || draft.translation != before.translation {
            for text in written { draft[keyPath: text.inDraft] = saved[keyPath: text.inDraft] }
        }
        opened = saved
    }

    func wasSaved(as card: VocabularyCard) {
        self.card = card
        opened = draft
    }

    /// Deleted in another window: the text stays here and can be saved as a new word.
    func forgetDeletedCard() {
        guard let card, card.modelContext == nil else { return }
        self.card = nil
    }

    /// Goes on with the word that is there already. Returns what was typed and has no place in it.
    func goOn(with other: VocabularyCard) -> [String] {
        let typed = draft.changes(since: openedForTyping)
        card = other
        opened = CardDraft(card: other)
        draft = opened.filled(from: typed)
        // The saved word keeps its own transcription, part of speech and voice.
        return [(typed.phonetic, draft.phonetic), (typed.partOfSpeech, draft.partOfSpeech)]
            .filter { !$0.0.isEmpty && $0.0 != $0.1 }
            .map(\.0)
            + (typed.recording != nil && typed.recording != draft.recording ? [L10n.text("Voice recording")] : [])
    }

    /// The next word goes into the same stack, with the same tags.
    func beginNext(_ drafts: DraftStore) {
        drafts.remove(draftID)
        draftID = UUID()
        opened = CardDraft()
        opened.stackID = draft.stackID
        opened.tagNames = draft.tagNames
        draft = opened
        card = nil
    }
}

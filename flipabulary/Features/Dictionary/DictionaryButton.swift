import SwiftUI
import UIKit

/// The dictionaries of the device. Apple shows an entry only in its own window; nothing can be read out of it.
@MainActor
enum SystemDictionary {
    /// Only what was found: a dictionary may be loaded meanwhile.
    private static var known: [String: String] = [:]

    /// The form of the word that has an entry, or nil. Asked once for a word.
    static func term(for text: String) async -> String? {
        let word = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !word.isEmpty, word.count <= 60 else { return nil }
        if let term = known[word] { return term }
        #if DEBUG
        if PreviewTranslation.current != nil { return word }
        if DebugLaunch.has("-UITestInMemory") { return nil }
        #endif
        // The first look into the dictionaries takes a moment; not at every letter, and not while a card comes in.
        do { try await Task.sleep(for: .milliseconds(300)) } catch { return nil }
        let term = [word, word.lowercased()].first(where: UIReferenceLibraryViewController.dictionaryHasDefinition)
        known[word] = term
        return term
    }
}

/// "Show the dictionary entry", only for a word that has one.
struct DictionaryButton: View {
    let word: String
    /// Only around the button: without an entry nothing is left.
    var insets = EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16)
    /// For a clock that must not run on under the window.
    var isOpenChanged: (Bool) -> Void = { _ in }

    @State private var term: String?
    /// While the next word is looked up, the button is still that of the word before.
    @State private var found: String?
    @State private var isOpen = false

    var body: some View {
        // Not a Group: without a child its task would never run.
        VStack(spacing: 0) {
            if term != nil {
                Button { isOpen = found == word } label: { label }
                    .buttonStyle(.plain)
                    .padding(insets)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel("Show the dictionary entry")
                    .accessibilityIdentifier("dictionary")
            }
        }
        .dictionaryWindow(term, isPresented: $isOpen)
        .task(id: word) {
            let entry = await SystemDictionary.term(for: word)
            guard !Task.isCancelled else { return }
            term = entry
            found = word
        }
        .onChange(of: isOpen) { _, isOpen in isOpenChanged(isOpen) }
    }

    private var label: some View {
        Label("Show the dictionary entry", systemImage: "book")
            .font(AppFont.font(14.5, .bold))
            .foregroundStyle(AppColor.accentStrong)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
    }
}

extension View {
    func dictionaryWindow(_ term: String?, isPresented: Binding<Bool>) -> some View {
        sheet(isPresented: isPresented) {
            if let term { DictionaryWindow(term: term).ignoresSafeArea() }
        }
    }
}

private struct DictionaryWindow: UIViewControllerRepresentable {
    let term: String

    func makeUIViewController(context: Context) -> UIReferenceLibraryViewController { UIReferenceLibraryViewController(term: term) }
    func updateUIViewController(_ controller: UIReferenceLibraryViewController, context: Context) {}
}

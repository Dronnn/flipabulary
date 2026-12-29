import SwiftUI

/// The words of a list before they are imported: a tap corrects one, takes it out or brings it back.
struct ImportWordList: View {
    @Binding var selection: ImportSelection
    let importedCount: Int
    let isTranslating: Bool
    let edit: (ImportSelection.Row) -> Void
    @Environment(AppEnvironment.self) private var app

    private var plan: ImportPlan { selection.plan }

    var body: some View {
        let counts = selection.counts
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                SectionHeader(title: "Preview")
                Text(L10n.format("%lld words", importedCount))
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
                    .fixedSize()
            }
            GroupedSurface {
                if plan.decks.isEmpty {
                    EmptyStateView(title: "No words here", message: "No valid cards were found. Check the file and column layout.")
                } else {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(plan.decks.indices, id: \.self) { index in
                            let deck = plan.decks[index]
                            header(deck, count: counts[index])
                            // One view for each word: only then the list makes them as they are needed. The ids differ from
                            // those of the decks, or word 0 is mixed up with deck 0.
                            ForEach(deck.untranslated.indices, id: \.self) { place in
                                VStack(spacing: 0) {
                                    row(deck.untranslated[place], .init(deck: index, card: place, isAlone: true))
                                    SettingsDivider(inset: 16)
                                }
                                .id(ImportSelection.Row(deck: index, card: place, isAlone: true))
                            }
                            ForEach(deck.cards.indices, id: \.self) { place in
                                VStack(spacing: 0) {
                                    pair(deck.cards[place], .init(deck: index, card: place))
                                    if place < deck.cards.count - 1 { SettingsDivider(inset: 16) }
                                }
                                .id(ImportSelection.Row(deck: index, card: place))
                            }
                            if index < plan.decks.count - 1 { SettingsDivider(inset: 0) }
                        }
                    }
                }
            }
        }
    }

    private func header(_ deck: ImportedDeck, count: Int) -> some View {
        let goesInto = plan.usesDeckNames ? app.library.stack(named: ImportedDeck.cleanName(deck.name)) : nil
        return HStack(spacing: 8) {
            Image(systemName: "square.stack.3d.up.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppColor.accentStrong)
            VStack(alignment: .leading, spacing: 1) {
                Text(deck.name)
                    .font(AppFont.font(13, .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                    .lineLimit(2)
                if let goesInto {
                    Text(L10n.format("Into your stack “%@”", goesInto.displayName))
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textSecondary)
                }
            }
            Spacer(minLength: 8)
            Text(L10n.format("%lld words", count))
                .font(AppFont.caption())
                .foregroundStyle(AppColor.textSecondary)
                .fixedSize()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(AppColor.accentSoft)
    }

    private func pair(_ card: ImportedCard, _ row: ImportSelection.Row) -> some View {
        editable(row, name: "import.row") {
            side(card.word, weight: .semibold, example: card.example)
            arrow
            side(card.translation, weight: .regular, example: card.translatedExample)
        }
    }

    /// A word that came without a translation.
    @ViewBuilder
    private func row(_ word: ImportedCard, _ row: ImportSelection.Row) -> some View {
        if let card = selection.card(for: row) {
            editable(row, name: "import.translated") {
                side(card.word, weight: .semibold, example: card.example)
                if selection.corrected.contains(row) {
                    arrow
                } else {
                    Image(systemName: "iphone")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(AppColor.accentStrong)
                        .padding(.top, 3)
                        .accessibilityLabel("Translated on the device")
                }
                side(card.translation, weight: .bold, example: card.translatedExample)
            }
        } else if selection.way == .ai, selection.left.contains(row) {
            // Taken out while the phone translated: also the AI is not asked for it.
            editable(row, name: "import.left") { alone(word) }
        } else {
            HStack(alignment: .top, spacing: 12) { alone(word) }
                .opacity(selection.way == .ai ? 1 : 0.6)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
        }
    }

    @ViewBuilder
    private func alone(_ word: ImportedCard) -> some View {
        side(word.word, weight: .semibold, example: word.example)
        arrow
        Group {
            if selection.way == .ai {
                Label("the AI finds it", systemImage: "sparkles")
                    .foregroundStyle(AppColor.accentStrong)
            } else {
                Text(selection.way == .phone && isTranslating ? "being translated" : "not imported")
                    .foregroundStyle(AppColor.textSecondary)
            }
        }
        .font(AppFont.font(14, .medium))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var arrow: some View {
        Image(systemName: "arrow.right")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(AppColor.textMuted)
            .padding(.top, 4)
    }

    /// A tap opens the word, or brings back one that was taken out.
    private func editable(_ row: ImportSelection.Row, name: String, @ViewBuilder content: () -> some View) -> some View {
        let isLeft = selection.left.contains(row)
        return Button {
            guard isLeft else { return edit(row) }
            app.haptics.selection()
            selection.putBack(row)
        } label: {
            HStack(alignment: .top, spacing: 12) {
                content()
                Image(systemName: isLeft ? "arrow.uturn.backward" : "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AppColor.textMuted)
                    .padding(.top, 5)
            }
            .strikethrough(isLeft)
            .opacity(isLeft ? 0.45 : 1)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // The editor covers the page, and without the page nothing is translated.
        .disabled(isTranslating)
        .accessibilityValue(isLeft ? Text("not imported") : Text(verbatim: ""))
        .accessibilityHint(isLeft ? "Put back" : "Edit")
        .accessibilityIdentifier(name)
    }

    private func side(_ text: String, weight: AppFont.Weight, example: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: text)
                .font(AppFont.font(15, weight))
                .foregroundStyle(AppColor.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            if let example = example.nonBlank {
                Text(verbatim: example)
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

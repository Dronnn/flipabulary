import SwiftUI

struct PracticeScopeRow: View {
    enum Accessory { case chevron, check, none }

    let scope: PracticeScope
    let library: PracticeLibrary
    var accessory: Accessory = .none

    var body: some View {
        let count = library.cards(in: scope).count
        HStack(spacing: 12) {
            Image(systemName: image)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(AppColor.accentInk)
                .frame(width: 40, height: 40)
                .background(accessory == .check ? AppColor.surface : AppColor.accentSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: Self.title(of: scope, in: library))
                    .font(AppFont.font(16, accessory == .check ? .bold : .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                    .multilineTextAlignment(.leading)
                Text("\(count) words")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
            }
            Spacer(minLength: 8)
            switch accessory {
            case .chevron:
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppColor.textMuted)
            case .check:
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(AppColor.accentStrong)
            case .none: EmptyView()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var image: String {
        switch scope {
        case .all: "square.grid.2x2"
        case .stack: "square.3.layers.3d"
        case .wordSet: "bookmark"
        case .difficult: "star"
        case .mistakes: "exclamationmark.circle"
        case .words: "clock.arrow.circlepath"
        }
    }

    static func title(of scope: PracticeScope, in library: PracticeLibrary) -> String {
        switch scope {
        case .all: L10n.text("All words")
        case .stack(let id): library.cards.first { $0.stackID == id }?.stackName ?? L10n.text("Stack")
        case .wordSet(let id): library.sets.first { $0.id == id }?.name ?? L10n.text("Word set")
        case .difficult: L10n.text("Difficult")
        case .mistakes: L10n.text("Recent mistakes")
        case .words: L10n.text("Words of the last review")
        }
    }
}

/// All words, a stack, an own set, difficult words or recent mistakes.
struct PracticeScopeView: View {
    @Environment(AppEnvironment.self) private var app
    let library: PracticeLibrary
    let scope: PracticeScope
    /// Where the setup was opened from: the words of a review stay in the list.
    let reviewed: PracticeScope
    let choose: (PracticeScope) -> Void
    @State private var newSet: WordSetEditing?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if case .words = reviewed { group(nil, [reviewed]) }
                group("All words", [.all])
                group("My stacks", stacks)
                HStack {
                    Text("My word sets").sectionLabelStyle()
                    Spacer()
                    Button("Create a set", systemImage: "plus") {
                        newSet = app.newWordSet()
                    }
                    .font(AppFont.font(12.5, .semibold))
                    .foregroundStyle(AppColor.accentStrong)
                    .buttonStyle(TapAreaStyle())
                    .accessibilityIdentifier("practice.newSet")
                }
                .padding(.top, 4)
                if library.sets.isEmpty {
                    Text("Your own selection of words, for Cram and for widgets.")
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textSecondary)
                } else {
                    group(nil, library.sets.map { .wordSet($0.id) })
                }
                group("Special", [.difficult, .mistakes])
            }
            .padding(20)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .pageBackground()
        .navigationTitle("Which words")
        .navigationBarTitleDisplayMode(.inline)
        .wordSetEditor($newSet, app: app)
    }

    private var stacks: [PracticeScope] {
        app.library.stacks().map { .stack($0.id) }.filter { !library.cards(in: $0).isEmpty }
    }

    @ViewBuilder
    private func group(_ title: String?, _ scopes: [PracticeScope]) -> some View {
        if !scopes.isEmpty {
            if let title { SectionHeader(title: title).padding(.top, 10) }
            GroupedSurface {
                ForEach(Array(scopes.enumerated()), id: \.element) { index, item in
                    if index > 0 { SettingsDivider(inset: 64) }
                    let isEmpty = library.cards(in: item).isEmpty
                    Button { choose(item) } label: {
                        PracticeScopeRow(scope: item, library: library, accessory: item == scope ? .check : .none)
                            .background {
                                if item == scope {
                                    RoundedRectangle(cornerRadius: 16, style: .continuous).fill(AppColor.accentSoft).padding(4)
                                }
                            }
                            .opacity(isEmpty ? 0.5 : 1)
                    }
                    .buttonStyle(.plain)
                    .disabled(isEmpty)
                    .accessibilityAddTraits(item == scope ? .isSelected : [])
                    .accessibilityIdentifier("practice.scope.row")
                }
            }
        }
    }
}

/// The words of the scope with check marks.
struct PracticeWordPickerView: View {
    @Environment(AppEnvironment.self) private var app
    let cards: [CardDisplayModel]
    let index: CardListIndex
    let modes: Set<PracticeMode>
    /// Another one when the words have changed.
    let revision: Int
    let done: ([UUID]) -> Void
    @State private var picked: Set<UUID>
    /// Words none of the chosen modes can ask, with the reason.
    @State private var unfit: [UUID: String] = [:]
    /// They belong to the words and modes of this moment.
    @State private var isKnown = false
    @State private var search = ""

    init(
        cards: [CardDisplayModel], index: CardListIndex, picked: [UUID], modes: Set<PracticeMode>, revision: Int, done: @escaping ([UUID]) -> Void
    ) {
        self.cards = cards
        self.index = index
        self.modes = modes
        self.revision = revision
        self.done = done
        _picked = State(initialValue: Set(picked))
    }

    var body: some View {
        let all = search.isEmpty ? cards : index.cards(ids: cards.map(\.id), search: search)
        let shown = all.filter { unfit[$0.id] == nil }
        let others = all.filter { unfit[$0.id] != nil }
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    SearchField(placeholder: "Find a word or translation", text: $search)
                    HStack {
                        Button("Select all") { picked.formUnion(shown.map(\.id)) }
                            .accessibilityIdentifier("practice.pick.all")
                        Spacer()
                        Button("Clear all") { picked.subtract(shown.map(\.id)) }
                            .foregroundStyle(AppColor.textSecondary)
                            .accessibilityIdentifier("practice.pick.none")
                    }
                    .buttonStyle(.borderless)
                    .font(AppFont.font(13.5, .semibold))
                    .foregroundStyle(AppColor.accentStrong)
                    .frame(minHeight: 44)
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            Section {
                ForEach(shown) { card in
                    let isPicked = picked.contains(card.id)
                    Button {
                        if isPicked { picked.remove(card.id) } else { picked.insert(card.id) }
                        app.haptics.selection()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: isPicked ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 21))
                                .foregroundStyle(isPicked ? AppColor.accentStrong : AppColor.textMuted.opacity(0.6))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: card.word)
                                    .font(AppFont.rowWord())
                                    .foregroundStyle(AppColor.textPrimary)
                                Text(verbatim: card.translation)
                                    .font(AppFont.rowTranslation())
                                    .foregroundStyle(AppColor.textSecondary)
                            }
                            Spacer(minLength: 8)
                            WordProgressBadge(count: card.repeatCount, threshold: card.threshold)
                        }
                        .contentShape(Rectangle())
                        .accessibilityElement(children: .combine)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isPicked ? .isSelected : [])
                    .accessibilityIdentifier("practice.pick.\(card.word)")
                    .listRowBackground(
                        ZStack {
                            AppColor.surface
                            if isPicked {
                                RoundedRectangle(cornerRadius: 16, style: .continuous).fill(AppColor.accentSoft).padding(4)
                            }
                        }
                    )
                    .listRowSeparatorTint(AppColor.divider)
                }
            }
            if !others.isEmpty {
                Section {
                    ForEach(others, content: unfitRow)
                } header: {
                    Text("Do not fit the chosen modes").sectionLabelStyle().textCase(nil)
                }
            }
        }
        .task(id: Asked(revision: revision, modes: modes, cardIDs: cards.map(\.id))) { await findUnfit() }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(AppColor.page)
        .navigationTitle("Pick by hand")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            PrimaryActionButton(title: L10n.format("Take %@", L10n.format("%lld words", picked.count)), isEnabled: !picked.isEmpty && isKnown, isQuietWhenDisabled: true) {
                // In the order of the list.
                done(cards.map(\.id).filter(picked.contains))
            }
            .accessibilityIdentifier("practice.pick.take")
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(AppColor.page)
        }
    }

    private func unfitRow(_ card: CardDisplayModel) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "slash.circle")
                .font(.system(size: 21))
                .foregroundStyle(AppColor.textMuted.opacity(0.6))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: card.word)
                    .font(AppFont.rowWord())
                    .foregroundStyle(AppColor.textSecondary)
                Text(verbatim: card.translation)
                    .font(AppFont.rowTranslation())
                    .foregroundStyle(AppColor.textSecondary)
                Text(verbatim: unfit[card.id] ?? "")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.accentStrong)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("practice.unfit.\(card.word)")
        .listRowBackground(AppColor.surface)
        .listRowSeparatorTint(AppColor.divider)
    }

    /// Another window can change any of them.
    private struct Asked: Equatable {
        let revision: Int
        let modes: Set<PracticeMode>
        let cardIDs: [UUID]
    }

    private func findUnfit() async {
        // Nothing is taken until it is known again. A word may be gone meanwhile.
        isKnown = false
        picked.formIntersection(cards.map(\.id))
        // Without a mode every word can still be picked.
        let pool = modes.isEmpty ? nil : await app.practice.loadPool(wordIDs: cards.map(\.id))
        guard !Task.isCancelled else { return }
        guard let pool else { return (unfit, isKnown) = ([:], true) }
        let modes = modes
        let fitting = await Task.detached(priority: .userInitiated) {
            Set(PracticePlan.fitting(in: pool, modes: modes).map(\.id))
        }.value
        guard !Task.isCancelled else { return }
        var needs: [String] = []
        for mode in PracticeMode.allCases where modes.contains(mode) && !needs.contains(mode.needs) { needs.append(mode.needs) }
        let reason = needs.map(L10n.text).joined(separator: " ")
        unfit = cards.reduce(into: [:]) { unfit, card in
            guard !fitting.contains(card.id) else { return }
            let isEmpty = [card.word, card.translation].contains { $0.allSatisfy(\.isWhitespace) }
            unfit[card.id] = isEmpty ? L10n.text("One side of the card is empty.") : reason
        }
        picked.formIntersection(fitting)
        isKnown = true
    }
}

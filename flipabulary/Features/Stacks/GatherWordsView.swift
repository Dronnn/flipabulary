import SwiftUI

/// Words out of any stacks, for a new one.
struct GatherWordsView: View {
    @Environment(AppEnvironment.self) private var app
    /// In the order they were chosen.
    @State private var picked: [UUID] = []
    @State private var search = ""
    @State private var stackID: UUID?
    @State private var index: CardListIndex?
    @State private var dataVersion = 0
    @State private var isNaming = false

    private var shown: [CardDisplayModel] {
        let query = SearchNormalizer.normalize(search), key = Data(query.utf8)
        return (index?.entries ?? []).filter { (stackID == nil || $0.card.stackID == stackID) && (query.isEmpty || $0.matches(key)) }.map(\.card)
    }

    /// How many words are chosen in each stack.
    private var counts: [UUID: Int] {
        let chosen = Set(picked)
        return (index?.entries ?? []).reduce(into: [:]) { if chosen.contains($1.card.id) { $0[$1.card.stackID, default: 0] += 1 } }
    }

    var body: some View {
        let shown = shown, chosen = Set(picked), counts = counts
        let stacks = app.library.stacks().filter { index?.byStack[$0.id] != nil }
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    SearchField(placeholder: "Word or translation", text: $search, accessibilityIdentifier: "gather.search")
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            FilterChip(title: "All", isSelected: stackID == nil, action: { stackID = nil }, accessibilityIdentifier: "gather.all")
                            ForEach(stacks, id: \.id) { stack in
                                FilterChip(title: stack.displayName, count: counts[stack.id], isSelected: stackID == stack.id, action: { stackID = stack.id }, accessibilityIdentifier: "gather.stack")
                            }
                        }
                    }
                    .scrollClipDisabled()
                    AdaptiveRow {
                        // Both are about the words that are shown.
                        let free = shown.count { !chosen.contains($0.id) }
                        Button(L10n.format("Select these %lld", free)) { picked += shown.map(\.id).filter { !chosen.contains($0) } }
                            .disabled(free == 0)
                            .opacity(free == 0 ? 0.4 : 1)
                            .accessibilityIdentifier("gather.selectAll")
                        Spacer(minLength: 0)
                        let taken = shown.count - free
                        if taken > 0 {
                            Button(L10n.format("Deselect %lld", taken)) {
                                let ids = Set(shown.map(\.id))
                                picked.removeAll { ids.contains($0) }
                            }
                            .accessibilityIdentifier("gather.clear")
                        }
                    }
                    .font(AppFont.font(14, .semibold))
                    .foregroundStyle(AppColor.accentStrong)
                    .buttonStyle(TapAreaStyle())
                }
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            Section {
                ForEach(shown) { card in
                    let isPicked = chosen.contains(card.id)
                    Button {
                        app.haptics.selection()
                        if isPicked { picked.removeAll { $0 == card.id } } else { picked.append(card.id) }
                    } label: {
                        WordSetRow(id: card.id, word: card.word, translation: card.translation, stackName: stackID == nil && stacks.count > 1 ? card.stackName : nil, isPicked: isPicked)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isPicked ? .isSelected : [])
                    .accessibilityIdentifier("gather.word")
                }
            }
            .listRowBackground(AppColor.surface)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(AppColor.page)
        .overlay {
            if index != nil, shown.isEmpty, !search.isEmpty { ContentUnavailableView("No matches", systemImage: "text.book.closed").allowsHitTesting(false) }
        }
        .safeAreaInset(edge: .bottom) {
            PrimaryActionButton(
                title: picked.isEmpty ? L10n.text("Choose words") : L10n.format("Next, %lld words", picked.count), isEnabled: !picked.isEmpty
            ) { isNaming = true }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
                .background(AppColor.page)
                .accessibilityIdentifier("gather.next")
        }
        .navigationTitle("From my words")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $isNaming) { GatherNameView(picked: picked, stacks: counts.count) }
        .task(id: dataVersion) {
            guard let new = await app.library.buildListIndex(rules: app.preferences.preferences.rules), !Task.isCancelled else { return }
            index = new
            let known = Set(new.entries.map(\.card.id))
            picked.removeAll { !known.contains($0) }
        }
        .onLibraryChange { dataVersion += 1 }
    }
}

/// The name, and whether the words are copied or moved.
private struct GatherNameView: View {
    @Environment(AppEnvironment.self) private var app
    let picked: [UUID]
    let stacks: Int
    @State private var name = ""
    @State private var moves = false
    @State private var repeats = 0
    @State private var error: String?
    @FocusState private var isTyping: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "Name")
                TextField("", text: $name, prompt: Text("Stack name").foregroundStyle(AppColor.textMuted))
                    .font(AppFont.font(16, .medium))
                    .foregroundStyle(AppColor.textPrimary)
                    .focused($isTyping)
                    .submitLabel(.done)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 54)
                    .background(AppColor.surface, in: RoundedRectangle(cornerRadius: AppMetrics.fieldRadius, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: AppMetrics.fieldRadius, style: .continuous).stroke(isTyping ? AppColor.accent : AppColor.divider, lineWidth: 1) }
                    .onChange(of: name) { error = nil }
                    .accessibilityIdentifier("gather.name")
                if let error { InlineMessage(text: error) }
                SectionHeader(title: L10n.format("%lld words", picked.count) + " · " + L10n.format("%lld stacks", stacks)).padding(.top, 12)
                GroupedSurface {
                    choice(false, "Copy the words", "The words stay in their old stacks too. In the new one they are learned from the beginning.")
                    SettingsDivider(inset: 54)
                    choice(true, "Move the words", "The words leave their old stacks and keep all their progress.")
                }
                if repeats > 0 {
                    Text(verbatim: L10n.format(moves ? "%lld repeated words stay in their old stacks." : "%lld repeated words are taken only once.", repeats))
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textPrimary)
                        .accessibilityIdentifier("gather.repeats")
                }
                Text("Only want to practise these words now? A word set does that without a new stack.")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
            }
            .padding(20)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .pageBackground()
        .safeAreaInset(edge: .bottom) {
            PrimaryActionButton(title: L10n.text("Create the stack"), isEnabled: name.nonBlank != nil, action: create)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
                .background(AppColor.page)
                .accessibilityIdentifier("gather.create")
        }
        .navigationTitle("New stack")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            isTyping = name.isEmpty
            guard let cards = try? app.library.cards(ids: picked) else { return }
            repeats = cards.count - app.library.withoutRepeats(cards).count
        }
        .task {
            // With reduced motion the page fades in, and a keyboard asked for before its end does not come.
            guard (try? await Task.sleep(for: .milliseconds(600))) != nil, name.isEmpty, !isTyping else { return }
            isTyping = true
        }
    }

    private func choice(_ value: Bool, _ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        Button {
            app.haptics.selection()
            moves = value
        } label: {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: moves == value ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(moves == value ? AppColor.accentStrong : AppColor.textMuted)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(AppFont.font(16, .semibold)).foregroundStyle(AppColor.textPrimary)
                    Text(detail).font(AppFont.font(13, .regular)).foregroundStyle(AppColor.textSecondary).fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(moves == value ? .isSelected : [])
        .accessibilityIdentifier(value ? "gather.move" : "gather.copy")
    }

    /// The sheet is closed by then.
    private static func offerUndo(of gathered: GatheredStack, comingFrom before: UUID?, in app: AppEnvironment, _ message: String) {
        app.router.showToast(message, action: ToastAction(title: "Undo") {
            let fills = app.services.stackFills, isInUse = !fills.words(of: gathered.stackID).isEmpty || fills.run(of: gathered.stackID) != nil
            switch app.library.takeBack(gathered, keepsStack: isInUse) {
            case .success(let stayed):
                app.haptics.success()
                if app.library.stack(id: gathered.stackID) == nil { app.selectedStackID = before }
                app.router.showToast(stayed == 0 ? L10n.text("Everything is as it was.") : L10n.format("%lld words stay: they were changed or learned meanwhile.", stayed))
            case .failure(let error):
                app.haptics.error()
                offerUndo(of: gathered, comingFrom: before, in: app, error.localizedDescription)
            }
        })
    }

    private func create() {
        isTyping = false
        switch app.library.gather(picked, named: name, moves: moves) {
        case .success(let gathered):
            app.haptics.success()
            let before = app.selectedStackID
            app.showWords(stackID: gathered.stackID)
            Self.offerUndo(
                of: gathered, comingFrom: before, in: app,
                L10n.format(moves ? "%lld words moved to the new stack." : "%lld words copied to the new stack.", gathered.count)
            )
        case .failure(let error):
            app.haptics.error()
            self.error = error.localizedDescription
        }
    }
}

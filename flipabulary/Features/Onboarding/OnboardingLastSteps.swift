import Charts
import SwiftUI
import WidgetKit

// MARK: - 4 Word sets and widgets

struct OnboardingWidgetsStep: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct DemoSet: Identifiable {
        let id: UUID
        let name: String
        var order: OnboardingSetOrderDemo
    }

    @State private var sets = [
        DemoSet(
            id: UUID(uuidString: "22222222-2222-2222-2222-222222222222")!, name: "Travel",
            order: OnboardingSetOrderDemo(words: ["ephemeral", "ambiguous", "resilient"])
        ),
        DemoSet(
            id: UUID(uuidString: "33333333-3333-3333-3333-333333333333")!, name: "Work",
            order: OnboardingSetOrderDemo(words: ["ubiquitous", "mitigate", "resilient"])
        )
    ]
    @State private var chosen = 0
    @Binding var showsHelp: Bool
    @State private var dragged: String?
    @State private var dragOffset: CGFloat = 0
    @State private var movedRows = 0
    @ScaledMetric(relativeTo: .body) private var rowHeight: CGFloat = 56

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 10) {
                OnboardingCaption(title: "Widgets", hint: "Tap a widget")
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 20) { widgets }
                    ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 20) { widgets }.padding(3) }
                }
            }
            if !showsHelp {
                VStack(spacing: 10) {
                    OnboardingCaption(title: "Words of the widget", hint: "Drag to reorder")
                    list
                }
            }
            help
        }
    }

    private var widgets: some View {
        ForEach(Array(sets.enumerated()), id: \.element.id) { index, set in
            Button {
                app.haptics.selection()
                withAnimation(animation) {
                    chosen = index
                    showsHelp = false
                }
            } label: {
                OnboardingWidgetPreview(entry: entry(set), isSelected: chosen == index)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: L10n.format("%@ widget", L10n.text(set.name))))
            .accessibilityAddTraits(chosen == index ? .isSelected : [])
            .accessibilityIdentifier("onboarding.widget.\(set.name)")
        }
    }

    private var list: some View {
        let words = sets[chosen].order.words
        return VStack(spacing: 0) {
            ForEach(Array(words.enumerated()), id: \.element) { index, word in
                row(word)
                    .frame(height: rowHeight)
                    .background(AppColor.surface)
                    .overlay(alignment: .top) { if index > 0 { SettingsDivider(inset: 84) } }
                    .shadow(color: AppColor.shadow.opacity(dragged == word ? 0.18 : 0), radius: 10, y: 4)
                    .offset(y: dragged == word ? dragOffset : 0)
                    .zIndex(dragged == word ? 1 : 0)
                    .accessibilityElement(children: .combine)
                    .accessibilityActions {
                        if index > 0 { Button("Move up") { move(word, by: -1) } }
                        if index < words.count - 1 { Button("Move down") { move(word, by: 1) } }
                    }
                    .accessibilityIdentifier("onboarding.set.row.\(index)")
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: AppMetrics.cardRadius, style: .continuous))
        .raisedSurface()
        .id(sets[chosen].id)
    }

    private func move(_ word: String, by step: Int) {
        guard let index = sets[chosen].order.words.firstIndex(of: word),
              sets[chosen].order.words.indices.contains(index + step) else { return }
        withAnimation(animation) {
            _ = sets[chosen].order.move(fromOffsets: [index], toOffset: step > 0 ? index + 2 : index - 1)
        }
    }

    private func reorder(_ word: String) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { value in
                if dragged != word {
                    dragged = word
                    movedRows = 0
                }
                let step = value.translation.height - CGFloat(movedRows) * rowHeight
                let index = sets[chosen].order.words.firstIndex(of: word) ?? 0
                if step > rowHeight / 2, index < sets[chosen].order.words.count - 1 {
                    movedRows += 1
                    app.haptics.selection()
                    move(word, by: 1)
                } else if step < -rowHeight / 2, index > 0 {
                    movedRows -= 1
                    app.haptics.selection()
                    move(word, by: -1)
                }
                dragOffset = value.translation.height - CGFloat(movedRows) * rowHeight
            }
            .onEnded { _ in
                withAnimation(animation) { dragOffset = 0 }
                dragged = nil
            }
    }

    private var help: some View {
        OnboardingHelp(
            title: "How to add a widget",
            steps: [
                "Touch and hold an empty area of the Home Screen.",
                "Tap Edit or Add Widget, search for Flipabulary, and choose Word list."
            ],
            isOpen: showsHelp
        ) {
            app.haptics.selection()
            withAnimation(animation) { showsHelp.toggle() }
        }
    }

    private var animation: Animation? { reduceMotion ? nil : .easeInOut(duration: 0.22) }

    // MARK: Samples

    private static let repeats = ["ephemeral": 3, "ambiguous": 4, "resilient": 1, "ubiquitous": 2, "mitigate": 1]

    private static func cardID(_ english: String) -> UUID {
        let index = OnboardingSample.cards.firstIndex { $0.english == english } ?? 0
        return UUID(uuidString: "AAAAAAAA-0000-0000-0000-00000000000\(index + 1)")!
    }

    private func sample(_ english: String) -> OnboardingSample {
        OnboardingSample.cards.first { $0.english == english } ?? OnboardingSample.cards[0]
    }

    private func row(_ english: String) -> some View {
        let sample = sample(english)
        return HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(AppColor.textMuted)
                .frame(width: 50)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .highPriorityGesture(reorder(english))
            InitialTile(word: sample.word, id: Self.cardID(english), size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: sample.word)
                    .font(AppFont.font(15, .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                Text(verbatim: sample.translation)
                    .font(AppFont.font(12, .regular))
                    .foregroundStyle(AppColor.textSecondary)
            }
            .lineLimit(1)
            Spacer(minLength: 4)
            Text(verbatim: "\(Self.repeats[english] ?? 1)/\(RepeatLadder().count)")
                .font(AppFont.font(10.5, .medium, upTo: 16))
                .foregroundStyle(AppColor.textSecondary)
        }
        .padding(.trailing, 16)
    }

    private func entry(_ set: DemoSet) -> FlipWidgetEntry {
        let now = Date()
        let cards = set.order.words.enumerated().map { index, english in
            let sample = sample(english)
            return WidgetCardSnapshot(
                id: Self.cardID(english), word: sample.word, translation: sample.translation, lifecycle: "learning",
                repeatCount: Self.repeats[english] ?? 1, threshold: RepeatLadder().count, dueAt: now,
                createdAt: now.addingTimeInterval(TimeInterval(index))
            )
        }
        let words = WidgetWordSetSnapshot(
            id: set.id, name: L10n.text(set.name), cards: cards, savedCount: cards.count, dueCount: cards.count,
            learnedCount: 0, learningCount: cards.count, newCount: 0
        )
        let snapshot = WidgetSnapshot(
            schemaVersion: WidgetSnapshot.currentSchemaVersion, generatedAt: now, stacks: [], defaultStackID: nil,
            defaultSort: .dueFirst, defaultShowTranslations: true, wordSets: [words], defaultWordSetID: set.id
        )
        return FlipWidgetEntry(
            date: now, snapshot: snapshot, stackID: nil, wordSetID: set.id, sort: .manual, showTranslations: true,
            missingConfiguredStack: false, missingConfiguredWordSet: false
        )
    }
}

private struct OnboardingWidgetPreview: View {
    let entry: FlipWidgetEntry
    var isSelected = false

    var body: some View {
        ListWidgetView(entry: entry, familyOverride: .systemSmall)
            .frame(width: 155, height: 155)
            .background(AppColor.surface)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(isSelected ? AppColor.accentStrong : AppColor.divider, lineWidth: isSelected ? 2.5 : 1)
            )
            .shadow(color: AppColor.shadow.opacity(0.08), radius: 14, y: 8)
            .contentShape(Rectangle())
            .accessibilityHidden(true)
    }
}

/// A row that opens numbered instructions.
struct OnboardingHelp: View {
    let title: LocalizedStringKey
    let steps: [String]
    let isOpen: Bool
    let toggle: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Button(action: toggle) {
                HStack(spacing: 12) {
                    OnboardingIcon(systemName: "plus")
                    Text(title)
                        .font(AppFont.font(15.5, .semibold))
                        .foregroundStyle(AppColor.textPrimary)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    Image(systemName: isOpen ? "chevron.up" : "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppColor.textMuted)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .raisedSurface()
            .accessibilityIdentifier("onboarding.widgets.help")
            if isOpen {
                VStack(spacing: 0) {
                    ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                        if index > 0 { SettingsDivider(inset: 52) }
                        instruction(index + 1, step)
                    }
                }
                .raisedSurface()
            }
        }
    }

    private func instruction(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(verbatim: "\(number)")
                .font(AppFont.font(12, .bold, upTo: 16))
                .foregroundStyle(AppColor.onAccent)
                .frame(width: 24, height: 24)
                .background(Circle().fill(AppColor.accentStrong))
            Text(LocalizedStringKey(text))
                .font(AppFont.body())
                .foregroundStyle(AppColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 6 Practice

struct OnboardingPracticeStep: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let practice: OnboardingPractice
    let isKeyboardUp: Bool
    @State private var showsGames = false

    var body: some View {
        VStack(spacing: 10) {
            ChoiceBar(
                choices: [false, true], selection: showsGames, title: { $0 ? "Games" : "Cram" },
                accessibilityIdentifier: { $0 ? "onboarding.practice.games" : "onboarding.practice.cram" }
            ) { choice in
                app.haptics.selection()
                withAnimation(.easeInOut(duration: 0.25)) { showsGames = choice }
            }
            .frame(maxWidth: 520)
            .padding(.horizontal, 20)
            .padding(.top, 8)
            if showsGames { games.transition(.opacity) } else {
                GeometryReader { proxy in content(height: proxy.size.height) }.transition(.opacity)
            }
        }
    }

    private var games: some View {
        ScrollView {
            VStack(spacing: 16) {
                GameTaste { practice.hasPlayed = true }
                OnboardingText(title: "Eight games with your words", text: "This is Memory. There are also word search, bingo, falling words and others.")
                Text(app.services.practiceAccess.isUnlocked ? "All games are open for you." : "Memory is always free. Cram and the other seven games share three free days.")
                    .font(AppFont.font(12.5, .semibold))
                    .foregroundStyle(AppColor.accentInk)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 20)
            .padding(.vertical, 6)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func content(height: CGFloat) -> some View {
        VStack(spacing: 10) {
            OnboardingCaption(title: "Modes", hint: "Try any of them, or all")
                .padding(.horizontal, 20)
            tiles
            if let run = practice.run {
                PracticeSessionView(run: run, isDemo: true) { [weak practice] in
                    withAnimation(.easeInOut(duration: 0.25)) { practice?.finished() }
                }
                .id(run.id)
                // The old question must not shine through the new one.
                .transition(.asymmetric(insertion: .opacity, removal: .identity))
            }
            // The exercise needs the room.
            if !isKeyboardUp, !dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 8) {
                    Text("Tried \(practice.tried.count) of \(PracticeMode.available.count)")
                        .font(AppFont.font(13, .semibold))
                        .foregroundStyle(AppColor.textSecondary)
                        .accessibilityIdentifier("onboarding.practice.tried")
                    if hasFreeDays {
                        Text("The first three days are on us")
                            .font(AppFont.font(12, .semibold))
                            .foregroundStyle(AppColor.accentInk)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 28)
                            .background(AppColor.accentSoft, in: Capsule())
                    }
                    if height > 520 {
                        OnboardingText(title: "Cram", text: "Cramming is more fun than it sounds. Try it right here.")
                    }
                }
                .padding(.horizontal, 20)
            }
        }
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .environment(\.isPracticeCompact, true)
    }

    private var hasFreeDays: Bool {
        app.services.practiceAccess.freeDays == .ready(left: PracticeFreeDays.limit) && !app.services.practiceAccess.isUnlocked
    }

    private var tiles: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(PracticeMode.available, id: \.self) { mode in
                        tile(mode).id(mode)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 2)
                .padding(.bottom, 8)
            }
            .onChange(of: practice.mode, initial: true) { _, mode in
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { reader.scrollTo(mode, anchor: .center) }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func tile(_ mode: PracticeMode) -> some View {
        let isChosen = mode == practice.mode
        return Button {
            app.haptics.selection()
            withAnimation(.easeInOut(duration: 0.2)) { practice.select(mode) }
        } label: {
            VStack(spacing: 5) {
                Image(systemName: mode.systemImage)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(isChosen ? AppColor.accentInk : AppColor.textSecondary)
                    .frame(height: 20)
                Text(LocalizedStringKey(mode.title))
                    .font(AppFont.font(10, .semibold, upTo: 14))
                    .foregroundStyle(isChosen ? AppColor.accentInk : AppColor.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .frame(maxHeight: .infinity)
            }
            .padding(.horizontal, 3)
            .padding(.vertical, 6)
            .frame(width: 66, height: 64)
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(isChosen ? AppColor.accentSoft : AppColor.surface)
                    .shadow(color: AppColor.shadow.opacity(0.06), radius: 6, y: 4)
            }
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(isChosen ? AppColor.accent : AppColor.divider, lineWidth: isChosen ? 1.5 : 1))
            .overlay(alignment: .topTrailing) {
                if practice.tried.contains(mode) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(AppColor.onAccent, AppColor.success)
                        .padding(4)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(LocalizedStringKey(mode.title)))
        .accessibilityValue(practice.tried.contains(mode) ? Text("Tried") : Text(verbatim: ""))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier("onboarding.mode.\(mode.rawValue)")
    }
}

// MARK: - 7 Reminders and progress

struct OnboardingProgressStep: View {
    @Environment(AppEnvironment.self) private var app
    @Binding var time: Date
    let isOn: Bool
    /// Of the page: a small phone gets a lower clock.
    @Environment(\.onboardingHeight) private var height
    @State private var choosesTime = false

    private static let learned = [1, 2, 4, 5, 8, 9, 12]

    private var days: [DayStatistics] {
        let today = Calendar.current.startOfDay(for: Date())
        return Self.learned.enumerated().compactMap { index, count in
            Calendar.current.date(byAdding: .day, value: index - Self.learned.count + 1, to: today).map {
                var day = DayStatistics(date: $0, dayKey: "\(index)")
                day.learned = count
                return day
            }
        }
    }

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 10) {
                OnboardingCaption(title: "Reminder time", hint: isOn ? nil : "Tap to change")
                clock
            }
            VStack(spacing: 10) {
                OnboardingCaption(title: "Notification", hint: "This is how it looks")
                notification
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Learned words")
                        .font(AppFont.font(14, .semibold))
                        .foregroundStyle(AppColor.textPrimary)
                    Spacer()
                    Text(verbatim: (Self.learned.last ?? 0).formatted(.number.locale(L10n.locale)))
                        .font(AppFont.font(21, .bold))
                        .foregroundStyle(AppColor.accentStrong)
                }
                LearnedWordsChart(days: days)
                    .chartYAxis(.hidden)
                    .chartXAxis {
                        AxisMarks(values: .stride(by: .day)) { _ in
                            AxisValueLabel(format: .dateTime.weekday(.abbreviated).locale(L10n.locale), centered: true)
                                .font(AppFont.font(10.5, .semibold, upTo: 13))
                                .foregroundStyle(AppColor.textSecondary)
                        }
                    }
                    .environment(\.locale, L10n.locale)
                    .frame(height: 100)
            }
            .padding(16)
            .raisedSurface()
            Text("The same chart is in Statistics.")
                .font(AppFont.caption())
                .foregroundStyle(AppColor.textSecondary)
            if !isOn {
                HStack(spacing: 12) {
                    Image(systemName: "bell")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(AppColor.accentInk)
                        .accessibilityHidden(true)
                    Text("Permission is asked for only after you tap “Turn on”.")
                        .font(AppFont.font(13, .medium))
                        .foregroundStyle(AppColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(minHeight: 52)
                .background(AppColor.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AppColor.divider, lineWidth: 1))
            }
        }
    }

    /// In a replay the learner may have chosen days already.
    private var weekdays: String {
        let chosen = app.preferences.preferences.reminders.weekdays
        guard chosen.count < 7 else { return L10n.text("Every day") }
        let names = L10n.calendar.shortStandaloneWeekdaySymbols
        return L10n.weekdays.filter(chosen.contains).map { names[$0 - 1] }.joined(separator: ", ")
    }

    private var clock: some View {
        VStack(spacing: 0) {
            Button {
                app.haptics.selection()
                withAnimation(.easeInOut(duration: 0.22)) { choosesTime.toggle() }
            } label: {
                HStack {
                    Image(systemName: "clock")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(AppColor.accentInk)
                        .frame(width: 44, height: 44)
                        .background(AppColor.accentSoft, in: Circle())
                    VStack(spacing: 2) {
                        Text(verbatim: L10n.time(time))
                            .font(AppFont.font(36, .bold, relativeTo: .largeTitle))
                            .foregroundStyle(AppColor.textPrimary)
                            .monospacedDigit()
                        Text(verbatim: L10n.inLine(weekdays))
                            .font(AppFont.font(12.5, .medium))
                            .foregroundStyle(AppColor.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    Image(systemName: choosesTime ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppColor.textMuted)
                        .frame(width: 40)
                        .opacity(isOn ? 0 : 1)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, height > 640 ? 24 : 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isOn)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("onboarding.time")
            if choosesTime, !isOn {
                DatePicker("Reminder time", selection: $time, displayedComponents: .hourAndMinute)
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                    .environment(\.locale, L10n.locale)
                    .frame(maxWidth: .infinity)
                    .frame(height: 150)
                    .clipped()
            }
        }
        .raisedSurface()
    }

    private var notification: some View {
        HStack(alignment: .top, spacing: 12) {
            OnboardingIcon(systemName: "square.stack.3d.up")
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(verbatim: "Flipabulary")
                    Spacer()
                    Text(verbatim: L10n.time(time))
                }
                .font(AppFont.caption())
                .foregroundStyle(AppColor.textSecondary)
                Text("Time to review")
                    .font(AppFont.font(14, .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                Text("Your words are ready for another look.")
                    .font(AppFont.font(13, .regular))
                    .foregroundStyle(AppColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .raisedSurface()
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 8 Ready

struct OnboardingReadyStep: View {
    let words: [OnboardingWord]
    let offersTopics: Bool
    let offersOwnAI: Bool
    @Binding var keepsWords: Bool
    let leave: (OnboardingExit) -> Void

    var body: some View {
        VStack(spacing: 14) {
            if !words.isEmpty {
                VStack(spacing: 10) {
                    OnboardingCaption(title: words.count == 1 ? "Your word" : "Your words")
                    VStack(spacing: 0) {
                        ForEach(words) { word in
                            Text(verbatim: "\(word.word) - \(word.translation)")
                                .font(AppFont.font(16, .medium))
                                .foregroundStyle(AppColor.textPrimary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                            SettingsDivider(inset: 16)
                        }
                        SettingsToggleRow(
                            title: "Add to My words",
                            isOn: $keepsWords, accessibilityIdentifier: "onboarding.keep"
                        )
                    }
                    .raisedSurface()
                }
            }
            VStack(spacing: 10) {
                OnboardingCaption(title: "Sample words")
                VStack(spacing: 0) {
                    ForEach(Array(Self.samples.enumerated()), id: \.element.0.english) { index, sample in
                        if index > 0 { SettingsDivider(inset: 66) }
                        sampleRow(sample.0, repeats: sample.1)
                    }
                }
                .raisedSurface()
            }
            if offersTopics {
                choice("sparkles", "Get 20 words on a topic", "Write a topic, AI chooses the words", .topicSet)
                    .accessibilityIdentifier("onboarding.topic")
            }
            if offersOwnAI {
                choice("bubble.left", "A stack from your own AI", "Copy our request, bring the answer back", .ownAI)
                    .accessibilityIdentifier("onboarding.ownAI")
            }
            choice("square.and.arrow.down", "Import a list", "Anki, Quizlet, CSV", .importList)
                .accessibilityIdentifier("onboarding.import")
            choice("eye", "Look around", "See what is in the app", .look)
                .accessibilityIdentifier("onboarding.look")
            Text("These are samples. They don't go into your stack.")
                .font(AppFont.caption())
                .foregroundStyle(AppColor.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private static let samples = [(OnboardingSample.cards[0], 3), (OnboardingSample.cards[1], 9), (OnboardingSample.cards[2], 1)]

    private func sampleRow(_ sample: OnboardingSample, repeats: Int) -> some View {
        HStack(spacing: 12) {
            Text(verbatim: String(sample.word.prefix(1)).uppercased())
                .font(AppFont.font(15, .bold, upTo: 18))
                .foregroundStyle(AppColor.accentInk)
                .frame(width: 38, height: 38)
                .background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: sample.word)
                    .font(AppFont.font(15.5, .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                Text(verbatim: sample.translation)
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
            }
            Spacer(minLength: 8)
            Text(verbatim: "\(repeats) / \(RepeatLadder().count)")
                .font(AppFont.font(10.5, .semibold, upTo: 16))
                .foregroundStyle(AppColor.textSecondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, words.isEmpty ? 14 : 9)
        .accessibilityElement(children: .combine)
    }

    private func choice(_ icon: String, _ title: String, _ text: String, _ exit: OnboardingExit) -> some View {
        Button { leave(exit) } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(AppColor.textSecondary)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(LocalizedStringKey(title))
                        .font(AppFont.font(15.5, .semibold))
                        .foregroundStyle(AppColor.textPrimary)
                    Text(LocalizedStringKey(text))
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textSecondary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppColor.textMuted)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .raisedSurface()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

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
    @State private var showsHelp = false
    @ScaledMetric(relativeTo: .body) private var rowHeight: CGFloat = 58

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 10) {
                OnboardingCaption(title: "Widgets", hint: "Tap a widget")
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 14) { widgets }
                    ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 14) { widgets }.padding(3) }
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
        List {
            ForEach(Array(sets[chosen].order.words.enumerated()), id: \.element) { index, word in
                row(word)
                    .frame(height: rowHeight)
                    .listRowInsets(EdgeInsets(top: 0, leading: 14, bottom: 0, trailing: 14))
                    .listRowBackground(AppColor.surface)
                    .accessibilityIdentifier("onboarding.set.row.\(index)")
            }
            .onMove { offsets, destination in
                withAnimation(animation) { _ = sets[chosen].order.move(fromOffsets: offsets, toOffset: destination) }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDisabled(true)
        .environment(\.editMode, .constant(.active))
        .environment(\.defaultMinListRowHeight, rowHeight)
        .frame(height: rowHeight * 3)
        .clipShape(RoundedRectangle(cornerRadius: AppMetrics.cardRadius, style: .continuous))
        .raisedSurface()
        .id(sets[chosen].id)
    }

    private var help: some View {
        VStack(spacing: 0) {
            Button {
                app.haptics.selection()
                withAnimation(animation) { showsHelp.toggle() }
            } label: {
                HStack(spacing: 12) {
                    OnboardingIcon(systemName: "plus")
                    Text("How to add a widget")
                        .font(AppFont.font(15, .semibold))
                        .foregroundStyle(AppColor.textPrimary)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    Image(systemName: showsHelp ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppColor.textMuted)
                }
                .padding(12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("onboarding.widgets.help")
            if showsHelp {
                SettingsDivider(inset: 16)
                instruction(1, "Touch and hold an empty area of the Home Screen.")
                SettingsDivider(inset: 52)
                instruction(2, "Tap Edit or Add Widget, search for Flipabulary, and choose Word list.")
                SettingsDivider(inset: 52)
                instruction(3, "Hold the widget and tap Edit Widget to choose its word set.")
            }
        }
        .raisedSurface()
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
        return HStack(spacing: 12) {
            InitialTile(word: sample.word, id: Self.cardID(english), size: 36)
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
        }
        .accessibilityElement(children: .combine)
    }

    private func entry(_ set: DemoSet) -> FlipWidgetEntry {
        let now = Date()
        let cards = set.order.words.enumerated().map { index, english in
            let sample = sample(english)
            return WidgetCardSnapshot(
                id: Self.cardID(english), word: sample.word, translation: sample.translation, lifecycle: "learning",
                repeatCount: Self.repeats[english] ?? 1, threshold: 9, dueAt: now,
                createdAt: now.addingTimeInterval(TimeInterval(index))
            )
        }
        let words = WidgetWordSetSnapshot(
            id: set.id, name: L10n.text(set.name), cards: cards, savedCount: cards.count, dueCount: cards.count,
            learnedCount: 0, learningCount: cards.count, newCount: 0, nextDueAt: now
        )
        let snapshot = WidgetSnapshot(
            schemaVersion: WidgetSnapshot.currentSchemaVersion, generatedAt: now, stacks: [], defaultStackID: nil,
            defaultSort: .dueFirst, defaultShowTranslations: true, wordSets: [words], defaultWordSetID: set.id
        )
        return FlipWidgetEntry(
            date: now, snapshot: snapshot, stackID: nil, wordSetID: set.id, sort: .manual, showTranslations: true,
            missingConfiguredStack: false, missingConfiguredWordSet: false, isPlaceholder: false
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

// MARK: - 5 Practice

struct OnboardingPracticeStep: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let practice: OnboardingPractice
    let isKeyboardUp: Bool

    var body: some View {
        GeometryReader { proxy in content(height: proxy.size.height) }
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
                    Text(verbatim: status)
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textSecondary)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("onboarding.practice.tried")
                    if height > 520 {
                        OnboardingText(title: "Cram", text: "Cramming is more fun than it sounds. Try it right here.")
                    }
                }
                .padding(.horizontal, 20)
            }
        }
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
        .environment(\.isPracticeCompact, true)
    }

    private var status: String {
        let tried = L10n.text("Tried") + ": " + L10n.format("%lld of %lld", practice.tried.count, PracticeMode.available.count)
        guard app.services.practiceAccess.freeDays == .ready(left: PracticeFreeDays.limit), !app.services.practiceAccess.isUnlocked else { return tried }
        return tried + " · " + L10n.text("The first three days are on us")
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
                .padding(.vertical, 2)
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
                    .font(AppFont.font(10, .medium, upTo: 14))
                    .foregroundStyle(AppColor.textPrimary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .frame(maxHeight: .infinity)
            }
            .padding(6)
            .frame(width: 76, height: 68)
            .background(isChosen ? AppColor.accentSoft : AppColor.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(isChosen ? AppColor.accent : AppColor.divider, lineWidth: isChosen ? 1.5 : 1))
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

// MARK: - 6 Reminders and progress

struct OnboardingProgressStep: View {
    @Environment(AppEnvironment.self) private var app
    @Binding var time: Date
    let isOn: Bool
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
                    .environment(\.locale, L10n.locale)
                    .frame(height: 110)
                Text("The same chart is in Statistics.")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
            }
            .padding(16)
            .raisedSurface()
            if !isOn {
                Label("Permission is asked for only after you tap “Turn on”.", systemImage: "bell")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
            }
        }
    }

    /// In a replay the learner may have chosen days already.
    private var weekdays: String {
        let chosen = app.preferences.preferences.reminders.weekdays
        guard chosen.count < 7 else { return L10n.text("Every day") }
        let formatter = DateFormatter()
        formatter.locale = L10n.locale
        let names = formatter.shortStandaloneWeekdaySymbols ?? []
        return [2, 3, 4, 5, 6, 7, 1].filter { chosen.contains($0) && $0 <= names.count }.map { names[$0 - 1] }.joined(separator: ", ")
    }

    private var clock: some View {
        VStack(spacing: 0) {
            Button {
                app.haptics.selection()
                withAnimation(.easeInOut(duration: 0.22)) { choosesTime.toggle() }
            } label: {
                HStack {
                    OnboardingIcon(systemName: "clock")
                    VStack(spacing: 0) {
                        Text(verbatim: L10n.time(time))
                            .font(AppFont.font(32, .bold, relativeTo: .largeTitle))
                            .foregroundStyle(AppColor.textPrimary)
                            .monospacedDigit()
                        Text(verbatim: weekdays)
                            .font(AppFont.caption())
                            .foregroundStyle(AppColor.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    Image(systemName: choosesTime ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppColor.textMuted)
                        .frame(width: 40)
                        .opacity(isOn ? 0 : 1)
                }
                .padding(14)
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

// MARK: - 7 Ready

struct OnboardingReadyStep: View {
    let words: [OnboardingWord]
    @Binding var keepsWords: Bool
    let leave: (OnboardingExit) -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "checkmark")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(AppColor.accentStrong)
                .frame(width: 88, height: 88)
                .background(AppColor.accentSoft, in: Circle())
                .padding(.vertical, 12)
                .accessibilityHidden(true)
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
                            title: "Add to My words", detail: "The samples are not added.",
                            isOn: $keepsWords, accessibilityIdentifier: "onboarding.keep"
                        )
                    }
                    .raisedSurface()
                }
            }
            choice("square.and.arrow.down", "Import a list", "Anki, Quizlet, CSV", .importList)
                .accessibilityIdentifier("onboarding.import")
            choice("eye", "Look around", "See what is in the app", .look)
                .accessibilityIdentifier("onboarding.look")
        }
    }

    private func choice(_ icon: String, _ title: String, _ text: String, _ exit: OnboardingExit) -> some View {
        Button { leave(exit) } label: {
            HStack(spacing: 12) {
                OnboardingIcon(systemName: icon)
                VStack(alignment: .leading, spacing: 2) {
                    Text(LocalizedStringKey(title))
                        .font(AppFont.font(16, .semibold))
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
            .padding(12)
            .raisedSurface()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

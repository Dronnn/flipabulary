import SwiftUI

struct LiveWordsSettingsView: View {
    @Environment(AppEnvironment.self) private var app

    private var settings: LiveWordsSettings { app.lockScreen.live }
    private var live: LiveWordsService { app.liveWords }

    var body: some View {
        LockScreenPageBody(title: "Live words") { snapshot in
            if app.isMissing(settings.source) {
                LockScreenProblem(
                    title: "These words were deleted", text: "Choose where the words come from.", button: "Choose source"
                ) { app.open(.source(.live)) }
            } else if snapshot.cards(of: settings.source)?.isEmpty == true {
                LockScreenProblem(
                    title: "No words here", text: "Choose where the words come from.", button: "Choose source"
                ) { app.open(.source(.live)) }
            } else {
                example(snapshot)
                LockScreenNote(text: L10n.text("Recall the translation, then tap the eye. “Next” shows the next word. This does not count as a review."))
                startOrEnd
                timing
                words(snapshot)
                look
                LockScreenNote(text: L10n.text("On a locked iPhone the buttons work after Face ID or the passcode."))
            }
        }
        .task(id: app.isActive) { await live.refresh() }
    }

    private func example(_ snapshot: WidgetSnapshot) -> some View {
        LiveWordsExample(snapshot: snapshot, settings: settings)
            .frame(maxWidth: 380)
            .frame(maxWidth: .infinity)
            .padding(12)
            .background(LockScreenWallpaper())
            .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
    }

    @ViewBuilder
    private var startOrEnd: some View {
        if !live.isAllowed {
            LockScreenProblem(
                title: "Live Activities are off",
                text: "Live words cannot appear while Live Activities are off for Flipabulary in Settings. The widgets work without them.",
                button: "Open Settings", action: app.openSystemSettings
            )
        } else if let end = live.runningUntil {
            VStack(spacing: 10) {
                SecondaryActionButton(title: "End") { Task { await live.end() } }
                    .accessibilityIdentifier("lock.live.end")
                caption(L10n.format("On the Lock Screen until %@. Changes appear at once.", L10n.time(end)))
            }
        } else {
            if live.problem == .refused {
                InlineMessage(text: "Live words could not start. There may be too many cards of this kind on your iPhone already. End one and try again.")
            }
            VStack(spacing: 10) {
                PrimaryActionButton(title: "Start", isWorking: live.isWorking) { Task { await live.start() } }
                    .accessibilityIdentifier("lock.live.start")
                caption(L10n.format("Until %@, if you start now", L10n.time(Date().addingTimeInterval(Double(settings.hours) * 3_600))))
            }
        }
    }

    private func caption(_ text: String) -> some View {
        Text(verbatim: text)
            .font(AppFont.caption())
            .foregroundStyle(AppColor.textSecondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }

    private var timing: some View {
        GroupedSurface {
            LiveWordsDurationRow()
            SettingsDivider()
            SettingsRow(title: "Schedule", detail: scheduleText) { app.open(.schedule) }
                .accessibilityIdentifier("lock.schedule")
        }
    }

    private var scheduleText: String {
        guard LiveWordsService.canPlan else { return L10n.text("With the Shortcuts app") }
        guard settings.schedule.isOn else { return L10n.text("Off") }
        return live.planned.first.map { L10n.format("Next: %@", L10n.dateTime($0)) } ?? L10n.text("On")
    }

    @ViewBuilder
    private func words(_ snapshot: WidgetSnapshot) -> some View {
        GroupedSurface {
            LockWordsRows(
                kind: .live, words: settings.words, order: settings.order, count: settings.count, maxCount: 4,
                setWords: { value in change { $0.words = value } },
                setOrder: { value in change { $0.order = value } },
                setCount: { value in change { $0.count = value } }
            )
        }
        LockWordsNote(snapshot: snapshot, source: settings.source, words: settings.words)
    }

    private var look: some View {
        GroupedSurface {
            LockDirectionRow(isTranslationFirst: settings.translationFirst) { value in change { $0.translationFirst = value } }
            SettingsDivider()
            ChoiceRow(
                title: settings.translationFirst ? "Show word" : "Show translation",
                choices: LiveWordsTranslation.allCases, selection: settings.translation,
                name: { L10n.text($0.title) }, identifier: "lock.live.translation"
            ) { value in change { $0.translation = value } }
            if settings.count == 1 {
                SettingsDivider()
                LockTranscriptionRow(isOn: Binding { settings.showsTranscription } set: { value in change { $0.showsTranscription = value } })
            }
            SettingsDivider()
            colors
        }
    }

    private var colors: some View {
        AdaptiveRow {
            VStack(alignment: .leading, spacing: 3) {
                Text("Color").font(AppFont.fieldValue()).foregroundStyle(AppColor.textPrimary)
                Text(verbatim: L10n.text(settings.color.title)).font(AppFont.caption()).foregroundStyle(AppColor.textSecondary)
            }
            .accessibilityHidden(true)
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                ForEach(LiveWordsColor.allCases, id: \.self) { color in
                    let isChosen = color == settings.color
                    Button { change { $0.color = color } } label: {
                        LiveWordsColorPair(color: color)
                            .frame(width: 30, height: 30)
                            .padding(4)
                            .overlay(Circle().stroke(isChosen ? AppColor.accentStrong : .clear, lineWidth: 2))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.text(color.title))
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func change(_ edit: (inout LiveWordsSettings) -> Void) {
        app.changeLockScreen { edit(&$0.live) }
    }
}

/// Both halves of a color: for the light and for the dark appearance.
private struct LiveWordsColorPair: View {
    let color: LiveWordsColor

    var body: some View {
        let light = Color(uiColor: UIColor(hex: LiveWordsPalette.light(color)[0])), dark = Color(uiColor: UIColor(hex: LiveWordsPalette.dark(color)[0]))
        Circle()
            .fill(LinearGradient(
                stops: [.init(color: light, location: 0.5), .init(color: dark, location: 0.5)], startPoint: .topLeading, endPoint: .bottomTrailing
            ))
            .overlay(Circle().stroke(AppColor.divider, lineWidth: 1))
    }
}

private struct LiveWordsDurationRow: View {
    @Environment(AppEnvironment.self) private var app

    var body: some View {
        ChoiceRow(
            title: "Duration", choices: Array(LiveWordsSettings.hourRange), selection: app.lockScreen.live.hours,
            name: { L10n.format("%lld h", $0) }, identifier: "lock.live.hours"
        ) { hours in app.changeLockScreen { $0.live.hours = hours } }
    }
}

// MARK: - Schedule

struct LiveWordsScheduleView: View {
    @Environment(AppEnvironment.self) private var app

    private var schedule: LiveWordsSchedule { app.lockScreen.live.schedule }
    private var live: LiveWordsService { app.liveWords }

    var body: some View {
        LockScreenPageBody(title: "Schedule") { _ in
            if LiveWordsService.canPlan { planned } else { shortcuts }
        }
    }

    @ViewBuilder
    private var planned: some View {
        GroupedSurface {
            SettingsToggleRow(
                title: "Start on schedule", isOn: Binding { schedule.isOn } set: { value in change { $0.isOn = value } },
                accessibilityIdentifier: "lock.schedule.on"
            )
        }
        Group {
            GroupedSurface {
                WeekdayPicker(weekdays: schedule.weekdays) { days in change { $0.weekdays = days } }
                SettingsDivider()
                time
                SettingsDivider()
                LiveWordsDurationRow()
            }
        }
        .disabled(!schedule.isOn)
        .opacity(schedule.isOn ? 1 : 0.62)
        LockScreenNote(text: L10n.text("Your iPhone tells you when the words appear. You can swipe them away at any time."))
        if schedule.isOn { days }
    }

    private var time: some View {
        AdaptiveRow {
            Text("Starts at").font(AppFont.fieldValue()).foregroundStyle(AppColor.textPrimary)
            Spacer()
            DatePicker("Starts at", selection: Binding {
                Calendar.current.date(bySettingHour: schedule.hour, minute: schedule.minute, second: 0, of: Date()) ?? Date()
            } set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                change {
                    $0.hour = parts.hour ?? 9
                    $0.minute = parts.minute ?? 0
                }
            }, displayedComponents: .hourAndMinute)
                .labelsHidden()
                .tint(AppColor.accent)
                .accessibilityIdentifier("lock.schedule.time")
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 56)
    }

    @ViewBuilder
    private var days: some View {
        if live.planWasRefused {
            LockScreenProblem(
                title: "iOS did not accept the schedule", text: "You can start Live words yourself on the page before.", button: "Try again"
            ) { Task { await live.refresh() } }
        } else if let last = live.planned.last {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "Planned")
                GroupedSurface {
                    ForEach(Array(live.planned.enumerated()), id: \.element) { index, start in
                        if index > 0 { SettingsDivider() }
                        SettingsRow(
                            title: L10n.day(start),
                            value: L10n.time(start) + "–" + L10n.time(start.addingTimeInterval(Double(app.lockScreen.live.hours) * 3_600)),
                            showsChevron: false
                        )
                    }
                }
                .accessibilityIdentifier("lock.schedule.days")
            }
            LockScreenNote(text: L10n.format("The plan goes on by itself whenever you open Flipabulary. Without that it ends on %@.", L10n.day(last)))
        }
    }

    // MARK: iOS 18

    @ViewBuilder
    private var shortcuts: some View {
        Text("On iOS 18 an app cannot start Live words by itself. The Shortcuts app from Apple does it.")
            .font(AppFont.body())
            .foregroundStyle(AppColor.textSecondary)
        LockScreenSteps(steps: [
            "Open Shortcuts, choose Automation and tap +.",
            "Choose Time of Day, the time and the days.",
            "Choose Run Immediately.",
            "Find Flipabulary and choose Start Live words."
        ])
        PrimaryActionButton(title: "Open Shortcuts") {
            if let url = URL(string: "shortcuts://") { UIApplication.shared.open(url) }
        }
    }

    private func change(_ edit: (inout LiveWordsSchedule) -> Void) {
        app.changeLockScreen { edit(&$0.live.schedule) }
    }
}

// MARK: - Help

struct LockScreenSteps: View {
    let steps: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .top, spacing: 12) {
                    Text(verbatim: (index + 1).formatted())
                        .font(AppFont.font(14, .bold, upTo: 18))
                        .foregroundStyle(AppColor.onAccent)
                        .frame(width: 28, height: 28)
                        .background(AppColor.accentStrong, in: Circle())
                    Text(LocalizedStringKey(step))
                        .font(AppFont.body())
                        .foregroundStyle(AppColor.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 4)
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

struct LockScreenHelpView: View {
    static var steps: [String] {
        [
            "Touch and hold the Lock Screen, then tap Customize.",
            UIDevice.current.userInterfaceIdiom == .pad
                ? "Tap Add Widgets. They stand left of the clock when the iPad lies on its side, and under it when it stands upright."
                : "Tap Add Widgets under the clock, or the date above it.",
            "Find Flipabulary and choose a widget.",
            "Close the list and tap Done."
        ]
    }

    var body: some View {
        LockScreenPageBody(title: "How to add it") { _ in
            LockScreenSteps(steps: Self.steps)
            TitledGroup(title: "Good to know") {
                note("No room left", "Remove a widget you do not need: tap the minus on it.")
                SettingsDivider()
                note("Another word set for one widget", "Tap the widget while you customize the screen and choose its source.")
                SettingsDivider()
                note("The words are hidden", "Unlock the device. Its settings decide what can be seen while it is locked.")
                SettingsDivider()
                note("Live words", "There is nothing to add: start them in the app. After the end the card can stay for a while; swipe it away.")
            }
        }
    }

    private func note(_ title: String, _ text: String) -> some View {
        SettingsRow(title: title, detail: text, showsChevron: false)
    }
}

import SwiftUI

struct RemindersView: View {
    @Environment(AppEnvironment.self) private var app

    @State private var isWorking = false
    @State private var testMessage: String?
    @State private var explainsPermission = false

    private var prefs: ReminderPreferences { app.preferences.preferences.reminders }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                GroupedSurface {
                    enabledRow
                    SettingsDivider(inset: 16)
                    permissionRow
                }
                Group {
                    GroupedSurface {
                        ForEach(prefs.allTimes) { time in
                            timeRow(time)
                            SettingsDivider(inset: 16)
                        }
                        ActionRow(title: "Add reminder time", systemImage: "plus") { change { $0.addTime() } }
                            .accessibilityIdentifier("reminders.addTime")
                        SettingsDivider(inset: 16)
                        days
                        SettingsDivider(inset: 16)
                        scopeRow
                        SettingsDivider(inset: 16)
                        SettingsToggleRow(
                            title: "Sound",
                            detail: "Play the default notification sound.",
                            isOn: Binding(get: { prefs.soundEnabled }, set: { value in change { $0.soundEnabled = value } }),
                            accessibilityIdentifier: "reminders.sound"
                        )
                    }
                    GroupedSurface { next }
                }
                .disabled(!prefs.enabled)
                .opacity(prefs.enabled ? 1 : 0.62)

                Text("Reminders are local notifications. The notification says only that words are ready; it never includes a word, translation, or due count. Flipabulary asks for permission when you turn reminders on.")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
            .padding(20)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .pageBackground()
        .navigationTitle("Reminders")
        .navigationBarTitleDisplayMode(.large)
        .task { await app.reminders.refreshAuthorization() }
        .sheet(isPresented: $explainsPermission) {
            // By the rules of Apple: one button, and it leads to the question of the system.
            PromptSheet(
                icon: "bell.fill",
                title: "Study reminders",
                text: "Flipabulary will send notifications to remind you to study at the time you choose."
            ) {
                PrimaryActionButton(title: "Continue") {
                    explainsPermission = false
                    setEnabled(true)
                }
                .accessibilityIdentifier("reminders.explain.continue")
            }
            .interactiveDismissDisabled()
        }
    }

    // MARK: Rows

    private var enabledRow: some View {
        SettingsToggleRow(
            title: "Enable reminders",
            detail: "A gentle local reminder on the days you choose.",
            isOn: Binding(
                get: { prefs.enabled },
                set: { isOn in
                    app.haptics.selection()
                    // iOS asks only once, so our own words come first.
                    if isOn, app.reminders.authorization == .notDetermined {
                        explainsPermission = true
                    } else {
                        setEnabled(isOn)
                    }
                }
            ),
            accessibilityIdentifier: "reminders.enabled"
        )
    }

    private var permissionRow: some View {
        let authorization = app.reminders.authorization
        return AdaptiveRow {
            label(
                "System permission", L10n.text(authorization.title),
                color: authorization.allowsScheduling ? AppColor.success : AppColor.textSecondary
            )
            Spacer()
            if authorization == .denied {
                Button("Open Settings", action: app.openSystemSettings)
                    .font(AppFont.font(13, .semibold))
                    .foregroundStyle(AppColor.accentStrong)
                    .buttonStyle(TapAreaStyle())
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 56)
    }

    private func timeRow(_ time: ReminderTime) -> some View {
        AdaptiveRow {
            label("Time", L10n.text("Local time"))
            Spacer()
            DatePicker("Reminder time", selection: date(of: time), displayedComponents: .hourAndMinute)
                .labelsHidden()
                .tint(AppColor.accent)
                .accessibilityIdentifier("reminders.time.\(time.id.uuidString)")
            if prefs.allTimes.count > 1 {
                Button(role: .destructive) { change { $0.removeTime(time.id) } } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AppColor.danger)
                        .frame(width: 40, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Delete reminder time")
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 56)
    }

    private var days: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Days")
                .font(AppFont.fieldValue())
                .foregroundStyle(AppColor.textPrimary)
            HStack(spacing: 6) {
                ForEach(L10n.weekdays, id: \.self) { weekday in
                    let isChosen = prefs.weekdays.contains(weekday)
                    Button {
                        // Without any day there would be no reminders, and that is what the switch above is for.
                        guard !isChosen || prefs.weekdays.count > 1 else { return app.haptics.selection() }
                        change { $0.weekdays.formSymmetricDifference([weekday]) }
                    } label: {
                        Text(verbatim: L10n.calendar.veryShortWeekdaySymbols[weekday - 1])
                            .font(AppFont.font(11, .semibold))
                            .foregroundStyle(isChosen ? AppColor.onAccent : AppColor.textSecondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background {
                                Circle()
                                    .fill(isChosen ? AppColor.accentStrong : AppColor.accentSoft)
                                    .frame(width: 36, height: 36)
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.calendar.weekdaySymbols[weekday - 1])
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
        }
        .padding(16)
    }

    private var scopeRow: some View {
        MenuRow(
            title: "Review scope",
            detail: "Only remind me when this scope has work.",
            value: app.library.stack(id: prefs.stackID)?.displayName ?? L10n.text("All stacks")
        ) {
            Button("All stacks") { change { $0.stackID = nil } }
            ForEach(app.library.stacks()) { stack in
                Button(stack.displayName) { change { $0.stackID = stack.id } }
            }
        }
        .accessibilityIdentifier("reminders.scope")
    }

    @ViewBuilder
    private var next: some View {
        label("Next reminder", app.reminders.nextScheduledText())
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        SettingsDivider(inset: 16)
        ActionRow(title: "Send test reminder", systemImage: "bell.badge") {
            Task {
                testMessage = await app.reminders.sendTestReminder() ? "Test reminder scheduled for 5 seconds from now." : nil
            }
        }
        .disabled(!app.reminders.isEnabled)
        .accessibilityIdentifier("reminders.test")
        if let error = app.reminders.lastError {
            InlineMessage(text: error).padding(16)
        }
        if let testMessage {
            InlineMessage(text: testMessage, kind: .success).padding(16)
        }
    }

    private func label(_ title: LocalizedStringKey, _ detail: String, color: Color = AppColor.textSecondary) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(AppFont.fieldValue())
                .foregroundStyle(AppColor.textPrimary)
            Text(verbatim: detail)
                .font(AppFont.caption())
                .foregroundStyle(color)
                .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.leading)
    }

    // MARK: Changes

    private func setEnabled(_ enabled: Bool) {
        guard !isWorking else { return }
        isWorking = true
        Task {
            await app.reminders.setEnabled(enabled)
            isWorking = false
        }
    }

    private func date(of time: ReminderTime) -> Binding<Date> {
        Binding(
            get: { time.date },
            set: { date in change(haptics: false) { $0.setTime(time.id, to: date) } }
        )
    }

    private func change(haptics: Bool = true, _ edit: (inout ReminderPreferences) -> Void) {
        if haptics { app.haptics.selection() }
        edit(&app.preferences.preferences.reminders)
        Task { await app.reminders.reconcile() }
    }
}

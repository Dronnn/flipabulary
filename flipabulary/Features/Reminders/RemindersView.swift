import SwiftUI
import UIKit

struct RemindersView: View {
    @Environment(AppEnvironment.self) private var app

    @State private var isWorking = false
    @State private var testMessage: String?
    @State private var explainsPermission = false

    private var prefs: ReminderPreferences { app.preferences.preferences.reminders }

    private func timeBinding(for time: ReminderTime) -> Binding<Date> {
        Binding(
            get: {
                var components = DateComponents()
                components.hour = time.hour
                components.minute = time.minute
                return Calendar.current.date(from: components) ?? Date()
            },
            set: { date in
                updateTime(id: time.id, date: date)
            }
        )
    }

    private var weekdayOrder: [Int] { [2, 3, 4, 5, 6, 7, 1] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                GroupedSurface {
                    VStack(spacing: 0) {
                        SettingsToggleRow(
                            title: "Enable reminders",
                            detail: "A gentle local reminder on the days you choose.",
                            isOn: Binding(
                                get: { prefs.enabled },
                                set: { newValue in
                                    app.haptics.selection()
                                    // iOS asks only once, so our own words come first.
                                    if newValue, app.reminders.authorization == .notDetermined {
                                        explainsPermission = true
                                    } else {
                                        setEnabled(newValue)
                                    }
                                }
                            ),
                            accessibilityIdentifier: "reminders.enabled"
                        )
                        SettingsDivider(inset: 16)
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("System permission")
                                    .font(AppFont.fieldValue())
                                    .foregroundStyle(AppColor.textPrimary)
                                Text(LocalizedStringKey(app.reminders.authorization.title))
                                    .font(AppFont.caption())
                                    .foregroundStyle(app.reminders.authorization.allowsScheduling ? AppColor.success : AppColor.textSecondary)
                            }
                            Spacer()
                            if app.reminders.authorization == .denied {
                                Button("Open Settings") { openSystemSettings() }
                                    .font(AppFont.font(13, .semibold))
                                    .foregroundStyle(AppColor.accentStrong)
                                    .frame(minHeight: 44)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .frame(minHeight: 56)
                    }
                }

                Group {
                    GroupedSurface {
                        VStack(spacing: 0) {
                            ForEach(Array(prefs.allTimes.enumerated()), id: \.element.id) { index, time in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Time")
                                            .font(AppFont.fieldValue())
                                            .foregroundStyle(AppColor.textPrimary)
                                        Text("Local time")
                                            .font(AppFont.caption())
                                            .foregroundStyle(AppColor.textSecondary)
                                    }
                                    Spacer()
                                    DatePicker(
                                        "Reminder time",
                                        selection: timeBinding(for: time),
                                        displayedComponents: .hourAndMinute
                                    )
                                    .labelsHidden()
                                    .tint(AppColor.accent)
                                    .accessibilityIdentifier("reminders.time.\(time.id.uuidString)")
                                    if prefs.allTimes.count > 1 {
                                        Button(role: .destructive) {
                                            removeTime(time.id)
                                        } label: {
                                            Image(systemName: "trash")
                                                .font(.system(size: 14, weight: .semibold))
                                                .foregroundStyle(AppColor.danger)
                                                .frame(width: 40, height: 44)
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("Delete reminder time")
                                    }
                                }
                                .padding(.horizontal, 16)
                                .frame(minHeight: 56)
                                if index < prefs.allTimes.count - 1 {
                                    SettingsDivider(inset: 16)
                                }
                            }
                            SettingsDivider(inset: 16)
                            Button {
                                addTime()
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "plus")
                                    Text("Add reminder time")
                                    Spacer()
                                }
                                .font(AppFont.font(14, .semibold))
                                .foregroundStyle(AppColor.accentStrong)
                                .padding(.horizontal, 16)
                                .frame(height: 48)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("reminders.addTime")
                        }

                        SettingsDivider(inset: 16)

                        VStack(alignment: .leading, spacing: 10) {
                            Text("Days")
                                .font(AppFont.fieldValue())
                                .foregroundStyle(AppColor.textPrimary)
                            HStack(spacing: 6) {
                                ForEach(weekdayOrder, id: \.self) { weekday in
                                    let selected = prefs.weekdays.contains(weekday)
                                    Button {
                                        toggleWeekday(weekday)
                                    } label: {
                                        Text(weekdayLabel(weekday))
                                            .font(AppFont.font(11, .semibold))
                                            .foregroundStyle(selected ? AppColor.onAccent : AppColor.textSecondary)
                                            .frame(maxWidth: .infinity)
                                            .frame(height: 44)
                                            .background(
                                                Circle()
                                                    .fill(selected ? AppColor.accentStrong : AppColor.accentSoft)
                                                    .frame(width: 36, height: 36)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(fullWeekdayLabel(weekday))
                                    .accessibilityAddTraits(selected ? .isSelected : [])
                                }
                            }
                        }
                        .padding(16)

                        SettingsDivider(inset: 16)

                        Menu {
                            Button("All stacks") { updateScope(nil) }
                            ForEach(app.library.stacks()) { stack in
                                Button(stack.displayName) { updateScope(stack.id) }
                            }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Review scope")
                                        .font(AppFont.fieldValue())
                                        .foregroundStyle(AppColor.textPrimary)
                                    Text("Only remind me when this scope has work.")
                                        .multilineTextAlignment(.leading)
                                        .font(AppFont.caption())
                                        .foregroundStyle(AppColor.textSecondary)
                                }
                                Spacer()
                                Text(scopeName)
                                    .font(AppFont.font(14, .regular))
                                    .foregroundStyle(AppColor.textSecondary)
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(AppColor.textMuted)
                            }
                            .padding(.horizontal, 16)
                            .frame(minHeight: 60)
                            .contentShape(Rectangle())
                        }
                        .accessibilityIdentifier("reminders.scope")

                        SettingsDivider(inset: 16)

                        SettingsToggleRow(
                            title: "Sound",
                            detail: "Play the default notification sound.",
                            isOn: Binding(
                                get: { prefs.soundEnabled },
                                set: { value in
                                    app.haptics.selection()
                                    var updated = prefs
                                    updated.soundEnabled = value
                                    update(updated)
                                }
                            ),
                            accessibilityIdentifier: "reminders.sound"
                        )
                    }

                    GroupedSurface {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Next reminder")
                                    .font(AppFont.fieldValue())
                                    .foregroundStyle(AppColor.textPrimary)
                                Text(app.reminders.nextScheduledText())
                                    .font(AppFont.caption())
                                    .foregroundStyle(AppColor.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer()
                        }
                        .padding(16)
                        SettingsDivider(inset: 16)
                        Button {
                            Task {
                                testMessage = await app.reminders.sendTestReminder()
                                    ? "Test reminder scheduled for 5 seconds from now."
                                    : nil
                            }
                        } label: {
                            HStack {
                                Image(systemName: "bell.badge")
                                Text("Send test reminder")
                                Spacer()
                            }
                            .font(AppFont.font(14, .semibold))
                            .foregroundStyle(AppColor.accentStrong)
                            .padding(.horizontal, 16)
                            .frame(height: 52)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!app.reminders.isEnabled)
                        .accessibilityIdentifier("reminders.test")
                        if let error = app.reminders.lastError {
                            InlineMessage(text: error)
                                .padding(16)
                        }
                        if let testMessage {
                            InlineMessage(text: testMessage, kind: .success)
                                .padding(16)
                        }
                    }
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
        .task {
            await app.reminders.refreshAuthorization()
        }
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

    private func setEnabled(_ enabled: Bool) {
        guard !isWorking else { return }
        isWorking = true
        Task {
            await app.reminders.setEnabled(enabled)
            isWorking = false
        }
    }

    private var scopeName: String {
        guard let id = prefs.stackID else { return L10n.text("All stacks") }
        return app.library.stack(id: id)?.displayName ?? L10n.text("All stacks")
    }

    private func toggleWeekday(_ weekday: Int) {
        app.haptics.selection()
        var updated = prefs
        if updated.weekdays.contains(weekday) {
            // Without any day there would be no reminders, and that is what the switch above is for.
            guard updated.weekdays.count > 1 else { return }
            updated.weekdays.remove(weekday)
        } else {
            updated.weekdays.insert(weekday)
        }
        update(updated)
    }

    private func updateTime(id: UUID, date: Date) {
        var updated = prefs
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        updated.setTime(id, hour: components.hour ?? 20, minute: components.minute ?? 0)
        update(updated)
    }

    private func addTime() {
        app.haptics.selection()
        var updated = prefs
        var times = updated.allTimes
        let last = times.last ?? ReminderTime(hour: 20, minute: 0)
        let taken = Set(times.map { $0.hour * 60 + $0.minute })
        var totalMinutes = last.hour * 60 + last.minute
        repeat { totalMinutes = (totalMinutes + 30) % (24 * 60) } while taken.contains(totalMinutes) && taken.count < 48
        times.append(ReminderTime(hour: totalMinutes / 60, minute: totalMinutes % 60))
        updated.times = times
        updated.hour = times[0].hour
        updated.minute = times[0].minute
        update(updated)
    }

    private func removeTime(_ id: UUID) {
        app.haptics.selection()
        var updated = prefs
        var times = updated.allTimes
        guard times.count > 1 else { return }
        times.removeAll { $0.id == id }
        updated.times = times
        updated.hour = times[0].hour
        updated.minute = times[0].minute
        update(updated)
    }

    private func updateScope(_ id: UUID?) {
        app.haptics.selection()
        var updated = prefs
        updated.stackID = id
        update(updated)
    }

    private func update(_ updated: ReminderPreferences) {
        app.preferences.preferences.reminders = updated
        Task { await app.reminders.reconcile() }
    }

    private func weekdayLabel(_ weekday: Int) -> String {
        let formatter = DateFormatter()
        formatter.locale = app.preferences.preferences.language?.locale ?? Locale.current
        let symbols = formatter.veryShortWeekdaySymbols ?? ["S", "M", "T", "W", "T", "F", "S"]
        return symbols[max(0, min(6, weekday - 1))]
    }

    private func fullWeekdayLabel(_ weekday: Int) -> String {
        let formatter = DateFormatter()
        formatter.locale = app.preferences.preferences.language?.locale ?? Locale.current
        let symbols = formatter.weekdaySymbols ?? []
        guard weekday >= 1, weekday <= symbols.count else { return "" }
        return symbols[weekday - 1]
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}

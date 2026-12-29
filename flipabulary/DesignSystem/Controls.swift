import SwiftUI

struct SearchField: View {
    let placeholder: String
    @Binding var text: String
    var accessibilityIdentifier: String = "words.search"

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(AppColor.textSecondary)
                .frame(width: 16, height: 16)
                .accessibilityHidden(true)
            TextField("", text: $text, prompt: Text(LocalizedStringKey(placeholder)).foregroundStyle(AppColor.textMuted))
                .font(AppFont.font(15, .regular))
                .foregroundStyle(AppColor.textPrimary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier(accessibilityIdentifier)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(AppColor.textMuted)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.leading, 14)
        .frame(height: 44)
        .background(
            RoundedRectangle(cornerRadius: AppMetrics.fieldRadius, style: .continuous)
                .fill(AppColor.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppMetrics.fieldRadius, style: .continuous)
                .stroke(AppColor.divider, lineWidth: 1)
        )
    }
}

struct FilterChip: View {
    let title: String
    var count: Int?
    let isSelected: Bool
    let action: () -> Void
    var accessibilityIdentifier: String?

    var body: some View {
        Button(action: action) {
            (Text(LocalizedStringKey(title)) + (count.map { Text(verbatim: " \($0)") } ?? Text(verbatim: "")))
                .font(AppFont.font(13, .medium))
                .foregroundStyle(isSelected ? AppColor.onAccent : AppColor.textPrimary)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .frame(minHeight: 32)
            .background(
                Capsule()
                    .fill(isSelected ? AppColor.accentInk : AppColor.surface)
            )
            .overlay(
                Capsule().stroke(isSelected ? .clear : AppColor.divider, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(accessibilityIdentifier ?? "words.filter.\(title.lowercased())")
    }
}

struct CompactToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            ZStack {
                Capsule()
                    .fill(configuration.isOn ? AppColor.accent : AppColor.divider)
                    .frame(width: 51, height: 31)
                Circle()
                    .fill(configuration.isOn ? AppColor.surface : AppColor.knobOff)
                    .frame(width: 27, height: 27)
                    .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
                    .offset(x: configuration.isOn ? 10 : -10)
            }
            .frame(width: 51, height: 44, alignment: .trailing)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(
                isOn: Binding(
                    get: { configuration.isOn },
                    set: { configuration.isOn = $0 }
                )
            ) {
                configuration.label
            }
        }
    }
}

struct StepperCapsule: View {
    let label: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var accessibilityIdentifier: String?

    var body: some View {
        HStack(spacing: 0) {
            Button {
                value = max(range.lowerBound, value - 1)
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .disabled(value <= range.lowerBound)
            .accessibilityLabel(Text(verbatim: L10n.format("Decrease %@", L10n.text(label))))

            Text("\(value)")
                .font(AppFont.font(15, .semibold, upTo: 20))
                .monospacedDigit()
                .foregroundStyle(AppColor.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(minWidth: 24)
                .accessibilityHidden(true)

            Button {
                value = min(range.upperBound, value + 1)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .disabled(value >= range.upperBound)
            .accessibilityLabel(Text(verbatim: L10n.format("Increase %@", L10n.text(label))))
        }
        .foregroundStyle(AppColor.textPrimary)
        .background(
            Capsule()
                .fill(AppColor.accentSoft)
                .frame(height: 31)
        )
        .overlay(
            Capsule().stroke(AppColor.divider, lineWidth: 1).frame(height: 31)
        )
        .frame(width: 112, height: 44)
        .accessibilityElement(children: .contain)
        .accessibilityValue("\(value)")
        .accessibilityIdentifier(accessibilityIdentifier ?? "")
    }
}

/// One of a few choices, all of them in sight.
struct ChoiceBar<Choice: Hashable>: View {
    let choices: [Choice]
    let selection: Choice
    let title: (Choice) -> String
    let accessibilityIdentifier: (Choice) -> String
    /// Smaller for long names.
    var fontSize: CGFloat = 13
    let select: (Choice) -> Void

    var body: some View {
        AdaptiveRow(spacing: 4) {
            ForEach(choices, id: \.self) { choice in
                let isSelected = choice == selection
                Button { select(choice) } label: {
                    Text(LocalizedStringKey(title(choice)))
                        .font(AppFont.font(fontSize, .semibold))
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 6)
                        .foregroundStyle(isSelected ? AppColor.onAccent : AppColor.textSecondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(isSelected ? AppColor.accentStrong : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier(accessibilityIdentifier(choice))
            }
        }
        .padding(4)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(AppColor.surface)
                .stroke(AppColor.divider, lineWidth: 1)
        }
    }
}

extension Binding {
    /// For alerts and dialogs about something: open while it is there, closing takes it away.
    func isPresent<Item>() -> Binding<Bool> where Value == Item? {
        Binding<Bool>(get: { wrappedValue != nil }, set: { if !$0 { wrappedValue = nil } })
    }
}

/// Seven round days. One always stays: switching everything off has a switch of its own.
struct WeekdayPicker: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiates
    let weekdays: Set<Int>
    let choose: (Set<Int>) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Days")
                .font(AppFont.fieldValue())
                .foregroundStyle(AppColor.textPrimary)
            HStack(spacing: 0) {
                ForEach(L10n.weekdays, id: \.self) { weekday in
                    let isChosen = weekdays.contains(weekday)
                    Button {
                        guard !isChosen || weekdays.count > 1 else { return app.haptics.selection() }
                        choose(weekdays.symmetricDifference([weekday]))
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
                            // Not by the colour alone.
                            .overlay(alignment: .bottom) {
                                if isChosen, differentiates { Capsule().fill(AppColor.accentStrong).frame(width: 14, height: 3) }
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
}

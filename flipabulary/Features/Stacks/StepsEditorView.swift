import SwiftUI

struct StepsEditorView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss
    let stack: VocabularyStack

    enum Unit: String, CaseIterable, Identifiable {
        case minutes, hours, days, weeks
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
        var seconds: TimeInterval {
            switch self {
            case .minutes: 60
            case .hours: 3_600
            case .days: 86_400
            case .weeks: 604_800
            }
        }
    }

    struct StepDraft: Identifiable {
        let id = UUID()
        var value: Int
        var unit: Unit

        var seconds: TimeInterval { TimeInterval(value) * unit.seconds }

        init(interval: TimeInterval) {
            // The largest unit that divides the interval exactly.
            unit = Unit.allCases.last { interval >= $0.seconds && interval.truncatingRemainder(dividingBy: $0.seconds) == 0 } ?? .minutes
            value = max(1, Int(interval / unit.seconds))
        }
    }

    private static let maximumValue = 999

    @State private var steps: [StepDraft] = []
    @State private var error: String?

    private var isValid: Bool {
        let seconds = steps.map(\.seconds)
        return seconds.first.map { $0 > 0 } ?? false && zip(seconds, seconds.dropFirst()).allSatisfy(<)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Short steps bring new and relearning cards back quickly. Each step must be positive, unique, and longer than the one before it.")
                        .font(AppFont.body())
                        .foregroundStyle(AppColor.textSecondary)

                    GroupedSurface {
                        ForEach($steps) { $step in
                            let index = steps.firstIndex { $0.id == step.id } ?? 0
                            HStack(spacing: 10) {
                                Text("Step \(index + 1)")
                                    .font(AppFont.font(13, .semibold))
                                    .foregroundStyle(AppColor.textSecondary)
                                Spacer()
                                StepperCapsule(
                                    label: L10n.format("Step %lld", index + 1),
                                    value: $step.value,
                                    range: 1...Self.maximumValue
                                )
                                Picker("Unit", selection: $step.unit) {
                                    ForEach(Unit.allCases) { unit in
                                        Text(LocalizedStringKey(unit.title)).tag(unit)
                                    }
                                }
                                .pickerStyle(.menu)
                                .tint(AppColor.accent)
                                .frame(minWidth: 84)
                                Button(role: .destructive) {
                                    steps.removeAll { $0.id == step.id }
                                } label: {
                                    Image(systemName: "trash")
                                        .foregroundStyle(AppColor.danger)
                                        .frame(width: 40, height: 44)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Remove step \(index + 1)")
                            }
                            .padding(.horizontal, 16)
                            .frame(minHeight: 56)
                            if index < steps.count - 1 { SettingsDivider(inset: 16) }
                        }
                        SettingsDivider(inset: 16)
                        Button {
                            if let nextStep { steps.append(nextStep) }
                        } label: {
                            HStack {
                                Image(systemName: "plus")
                                Text("Add step")
                            }
                            .font(AppFont.font(14, .semibold))
                            .foregroundStyle(AppColor.accentStrong)
                            .padding(.horizontal, 16)
                            .frame(height: 48)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .disabled(nextStep == nil)
                    }

                    if !isValid, !steps.isEmpty {
                        InlineMessage(text: "Steps must be positive, unique, and increasing.")
                    }
                    if let error { InlineMessage(text: error) }
                }
                .padding(20)
            }
            .pageBackground()
            .navigationTitle("Learning steps")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") { save() }
                        .fontWeight(.semibold)
                        .disabled(!isValid)
                }
            }
            .onAppear {
                guard steps.isEmpty else { return }
                steps = stack.steps.map(StepDraft.init(interval:))
            }
        }
    }

    /// Twice the last step, or nil when that is more than the steppers allow.
    private var nextStep: StepDraft? {
        let next = StepDraft(interval: (steps.last?.seconds ?? 60) * 2)
        return next.value <= Self.maximumValue ? next : nil
    }

    private func save() {
        let intervals = steps.map(\.seconds)
        switch app.library.saveSteps(intervals, for: stack) {
        case .success:
            app.haptics.success()
            dismiss()
        case .failure(let error):
            self.error = error.localizedDescription
        }
    }
}

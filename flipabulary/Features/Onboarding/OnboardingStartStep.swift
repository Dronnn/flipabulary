import SwiftUI

/// A new learner has no words yet: where shall they come from?
struct OnboardingStartStep: View {
    let topic: () -> Void
    let ownWords: () -> Void
    let importList: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                VStack(spacing: 6) {
                    Text("Where do we start?")
                        .font(AppFont.font(28, .bold, relativeTo: .title))
                        .foregroundStyle(AppColor.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("onboarding.title")
                    Text("You need words that you want to learn.")
                        .font(AppFont.body())
                        .foregroundStyle(AppColor.textSecondary)
                }
                .padding(.top, 36)
                .padding(.bottom, 24)
                choice("sparkles", "Get 20 words on a topic", "Write a topic, AI chooses the words", isMain: true, topic)
                    .accessibilityIdentifier("onboarding.topic")
                choice("pencil", "Your own words", "Type the first words yourself", ownWords)
                    .accessibilityIdentifier("onboarding.ownWords")
                choice("square.and.arrow.down", "Import a list", "A ready deck or a file", importList)
                    .accessibilityIdentifier("onboarding.importList")
                Text("The first three sets are free.")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
                    .padding(.top, 8)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 520)
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
    }

    private func choice(
        _ icon: String, _ title: String, _ text: String, isMain: Bool = false, _ action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(AppColor.accentInk)
                    .frame(width: 48, height: 48)
                    .background(isMain ? AppColor.surface : AppColor.accentSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(LocalizedStringKey(title))
                        .font(AppFont.font(17, .bold))
                        .foregroundStyle(AppColor.textPrimary)
                    Text(LocalizedStringKey(text))
                        .font(AppFont.font(13, .regular))
                        .foregroundStyle(AppColor.textSecondary)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppColor.textMuted)
                    .accessibilityHidden(true)
            }
            .padding(16)
            .frame(minHeight: 92)
            .background {
                RoundedRectangle(cornerRadius: AppMetrics.cardRadius, style: .continuous)
                    .fill(isMain ? AppColor.accentSoft : AppColor.surface)
                    .stroke(isMain ? AppColor.accent : AppColor.divider, lineWidth: isMain ? 1.5 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

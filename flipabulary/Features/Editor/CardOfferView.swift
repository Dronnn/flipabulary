import SwiftUI

/// Under an empty field of a card: the translation of the phone, or the way to it.
struct CardOfferView: View {
    let offer: CardTranslation.Offer
    /// Whose words these are. Once on a card is enough.
    let explains: Bool
    let isLoading: Bool
    let take: (String) -> Void
    let start: () -> Void
    let load: (TranslationPair) -> Void
    let notNow: (TranslationPair) -> Void
    let retry: () -> Void

    @Environment(AppEnvironment.self) private var app

    var body: some View {
        switch offer {
        case .start:
            chip("Translate", systemImage: "character.bubble", action: start)
                .accessibilityIdentifier("card.translate")
        case .text(let text):
            VStack(alignment: .leading, spacing: 6) {
                chip(text, isText: true, systemImage: "plus") { take(text) }
                    .accessibilityLabel(Text(verbatim: L10n.format("Take %@", text)))
                    .accessibilityIdentifier("card.offer")
                if explains {
                    Text(verbatim: PhoneTranslator.note(app.services.topicSets.isOffered))
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("card.offer.note")
                }
            }
        case .load(let pair):
            loading(pair)
        case .failed:
            VStack(alignment: .leading, spacing: 6) {
                chip("Translate again", systemImage: "arrow.clockwise", action: retry)
                    .accessibilityIdentifier("card.translate.again")
                Text("The translation did not work this time.")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func chip(_ title: String, isText: Bool = false, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: .bold))
                    .accessibilityHidden(true)
                (isText ? Text(verbatim: title) : Text(LocalizedStringKey(title)))
                    .font(AppFont.font(15.5, .bold))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(AppColor.accentInk)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background {
                RoundedRectangle(cornerRadius: 19, style: .continuous)
                    .fill(AppColor.accentSoft)
                    .stroke(AppColor.accent, lineWidth: 1)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func loading(_ pair: TranslationPair) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "arrow.down.to.line")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(AppColor.accentInk)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("Load the languages for translating")
                    .font(AppFont.font(15.5, .bold))
                    .foregroundStyle(AppColor.textPrimary)
                Text(verbatim: L10n.format(
                    "%1$@ and %2$@. After that it works without internet.",
                    TopicLanguage(code: pair.source).name(), TopicLanguage(code: pair.target).nameInLine()
                ))
                .font(AppFont.caption())
                .foregroundStyle(AppColor.textSecondary)
                AdaptiveRow(spacing: 20) {
                    button("Load", AppColor.accentStrong, "card.translate.load") { load(pair) }
                    button("Not now", AppColor.textSecondary, "card.translate.later") { notNow(pair) }
                    if isLoading { ProgressView() }
                }
                .disabled(isLoading)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func button(_ title: String, _ color: Color, _ identifier: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(LocalizedStringKey(title))
                .font(AppFont.font(15, .bold))
                .foregroundStyle(color)
                .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }
}

extension PhoneTranslator {
    /// Said wherever its words are offered.
    static func note(_ isAIOffered: Bool) -> String {
        L10n.text(isAIOffered ? "Translated by Apple, not always exact. The AI limit is not used." : "Translated by Apple, not always exact.")
    }
}

import SwiftUI

/// Shown once in the life of the app, see `DonationOfferRule`.
struct DonationOfferView: View {
    @Environment(\.dismiss) private var dismiss
    let learnedWords: Int?
    let support: () -> Void

    var body: some View {
        PromptSheet(
            icon: "heart.fill",
            title: learnedWords.map { L10n.format("Words learned: %lld", $0) } ?? "Do the words on the Lock Screen help?",
            text: "Flipabulary is made by one person. A small tip helps it stay independent, offline, and focused on learning. Thank you for helping the words keep coming.",
            note: "This question comes only once."
        ) {
            PrimaryActionButton(title: "Support Flipabulary", systemImage: "heart") {
                support()
                dismiss()
            }
            .accessibilityIdentifier("donation.support")
            TextLinkButton(title: "Not now") { dismiss() }
                .accessibilityIdentifier("donation.close")
        }
    }
}

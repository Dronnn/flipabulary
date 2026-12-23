import SwiftUI

/// The word as it will look, beside the form on wide screens.
struct CardPreview: View {
    let draft: CardDraft
    let id: UUID
    let stackName: String
    let ladder: RepeatLadder

    private var isEmpty: Bool { draft.trimmedWord.isEmpty && draft.trimmedTranslation.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Preview")
            GroupedSurface {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        if isEmpty {
                            RoundedRectangle(cornerRadius: 12).fill(AppColor.accentSoft).frame(width: 40, height: 40)
                        } else {
                            InitialTile(word: draft.trimmedWord, id: id, size: 40)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: draft.trimmedWord.nonBlank ?? L10n.text("Your word"))
                                .font(AppFont.font(22, .semibold))
                                .foregroundStyle(AppColor.textPrimary)
                                .keepingWhole(draft.trimmedWord)
                            if let phonetic = draft.phonetic.nonBlank {
                                Text(verbatim: phonetic)
                                    .font(AppFont.font(12, .regular))
                                    .foregroundStyle(AppColor.textSecondary)
                            }
                        }
                        Spacer()
                        if let partOfSpeech = draft.partOfSpeech.nonBlank {
                            Text(verbatim: partOfSpeech)
                                .font(AppFont.font(10, .semibold))
                                .foregroundStyle(AppColor.accentInk)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(AppColor.accentSoft, in: Capsule())
                        }
                    }
                    Divider().overlay(AppColor.divider)
                    Text(verbatim: draft.trimmedTranslation.nonBlank ?? L10n.text("Translation"))
                        .font(AppFont.font(24, .semibold))
                        .foregroundStyle(AppColor.textPrimary)
                        .keepingWhole(draft.trimmedTranslation)
                    if let example = draft.trimmedSourceExample.nonBlank {
                        Text(verbatim: example)
                            .font(AppFont.body())
                            .foregroundStyle(AppColor.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !isEmpty {
                        HStack {
                            Text(verbatim: stackName)
                                .font(AppFont.caption())
                                .foregroundStyle(AppColor.textSecondary)
                            Spacer()
                            RepeatBars(count: ladder.reached, threshold: ladder.count)
                        }
                    }
                }
                .padding(18)
            }
        }
    }
}

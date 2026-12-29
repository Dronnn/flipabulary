import SwiftUI

/// How many cards lack what the AI can fill in.
struct StackFillMissing: Equatable {
    private(set) var total = 0
    private(set) var counts: [StackFillPart: Int] = [:]
    /// Cards by what they lack together.
    private var groups: [Set<StackFillPart>: Int] = [:]

    init() {}

    init(_ cards: [VocabularyCard]) {
        total = cards.count
        for card in cards {
            var lacks: Set<StackFillPart> = []
            if card.sourceExample.nonBlank == nil || card.translatedExample.nonBlank == nil { lacks.insert(.example) }
            if card.phonetic.nonBlank == nil { lacks.insert(.phonetic) }
            if card.partOfSpeech.nonBlank == nil { lacks.insert(.partOfSpeech) }
            guard !lacks.isEmpty else { continue }
            groups[lacks, default: 0] += 1
            lacks.forEach { counts[$0, default: 0] += 1 }
        }
    }

    /// Each card once.
    func count(lacking parts: Set<StackFillPart>) -> Int {
        groups.reduce(0) { $1.key.isDisjoint(with: parts) ? $0 : $0 + $1.value }
    }
}

/// The way from the settings of a stack to completing its cards; also to work that waits.
struct StackFillEntry: View {
    let stackID: UUID
    let missing: StackFillMissing

    @Environment(AppEnvironment.self) private var app
    private var fills: StackFills { app.services.stackFills }

    var body: some View {
        if app.services.topicSets.isOffered || fills.run(of: stackID) != nil || !fills.words(of: stackID).isEmpty, let texts {
            Button { app.router.stackFill = StackFillLaunch(id: stackID) } label: {
                HStack(spacing: 14) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 20, weight: .medium))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(LocalizedStringKey(texts.title))
                            .font(AppFont.font(17, .bold))
                        Text(verbatim: texts.detail)
                            .font(AppFont.font(13, .regular))
                            .foregroundStyle(AppColor.textSecondary)
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .bold))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(AppColor.accentStrong)
                .padding(16)
                .frame(minHeight: 72)
                .background {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(AppColor.accentSoft)
                        .stroke(AppColor.accent, lineWidth: 1)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("stack.fill")
        }
    }

    private var texts: (title: String, detail: String)? {
        if let run = fills.run(of: stackID) {
            let done = L10n.format("%1$lld of %2$lld are done", run.doneCount, run.items.count)
            if fills.isWorking(stackID) { return ("Completing the cards", done) }
            if !run.waiting.isEmpty { return ("Go on completing", done + ", " + L10n.text("the rest is waiting")) }
            return ("Check the texts", L10n.format("%lld cards are waiting for you", run.items.count))
        }
        let words = fills.words(of: stackID).count
        if words > 0 { return ("Complete the cards", L10n.format("%lld words without a translation", words)) }
        guard let part = StackFillPart.allCases.first(where: { missing.counts[$0, default: 0] > 0 }) else { return nil }
        let format = switch part {
        case .phonetic: "No transcription: %1$lld of %2$lld"
        case .partOfSpeech: "No part of speech: %1$lld of %2$lld"
        default: "No example: %1$lld of %2$lld"
        }
        return ("Complete the cards", L10n.format(format, missing.counts[part, default: 0], missing.total))
    }
}

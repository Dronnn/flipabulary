import NaturalLanguage
import SwiftUI

/// The words of a sentence, one or a run of them marked.
struct SentenceWords {
    /// More would fill the screen.
    private static let limit = 40

    private let sentence: String
    private let ranges: [Range<String.Index>]
    private(set) var run: ClosedRange<Int>?

    init(_ sentence: String) {
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = sentence
        self.sentence = sentence
        ranges = Array(tokenizer.tokens(for: sentence.startIndex..<sentence.endIndex).prefix(Self.limit))
    }

    var words: [String] { ranges.map { String(sentence[$0]) } }
    var marked: String? { run.map { String(sentence[ranges[$0.lowerBound].lowerBound..<ranges[$0.upperBound].upperBound]) } }

    /// The first tap marks a word, the next one everything up to it.
    mutating func tap(_ index: Int) {
        guard let old = run else { return run = index...index }
        run = old.contains(index) ? nil : min(old.lowerBound, index)...max(old.upperBound, index)
    }
}

/// Which word of the example is learned? Tapped, not selected: the menu of the system would lie over the button.
struct WordFromSentence: View {
    let take: (String) -> Void
    @Environment(AppEnvironment.self) private var app
    @State private var sentence: SentenceWords

    init(sentence: String, take: @escaping (String) -> Void) {
        self.take = take
        _sentence = State(initialValue: SentenceWords(sentence))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Mark the word you are learning in the example.")
                .font(AppFont.caption())
                .foregroundStyle(AppColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            FlowLayout(spacing: 6, lineSpacing: 0) {
                ForEach(Array(sentence.words.enumerated()), id: \.offset) { index, word in
                    let isMarked = sentence.run?.contains(index) ?? false
                    Button {
                        app.haptics.selection()
                        sentence.tap(index)
                    } label: {
                        Text(verbatim: word)
                            .font(AppFont.font(15, isMarked ? .bold : .medium))
                            .foregroundStyle(isMarked ? AppColor.accentInk : AppColor.textPrimary)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 32)
                            .background {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(isMarked ? AppColor.accentSoft : AppColor.page)
                                    .stroke(isMarked ? AppColor.accent : AppColor.divider, lineWidth: 1)
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isMarked ? .isSelected : [])
                    .accessibilityIdentifier("card.sentenceWord")
                }
            }
            if let marked = sentence.marked {
                Button { take(marked) } label: {
                    Text(verbatim: L10n.format("Take the word “%@”", marked))
                        .font(AppFont.font(15, .bold))
                        .foregroundStyle(AppColor.onAccent)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 8)
                        .frame(minHeight: 44)
                        .background(AppColor.accentStrong, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("card.takeWord")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

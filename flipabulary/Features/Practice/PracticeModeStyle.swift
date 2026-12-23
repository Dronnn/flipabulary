import SwiftUI

extension PracticeMode {
    /// Modes that can be chosen so far.
    static let available: [PracticeMode] = [
        .quiz, .reverseQuiz, .pairs, .trueFalse, .letters, .missingLetters, .mixedLetters, .typing, .gap, .sentence
    ]

    var title: String {
        switch self {
        case .quiz: "Quiz"
        case .reverseQuiz: "Reverse quiz"
        case .pairs: "Pairs"
        case .trueFalse: "True or false"
        case .letters: "Letters"
        case .missingLetters: "Missing letters"
        case .mixedLetters: "Scrambled letters"
        case .typing: "Typing"
        case .gap: "Fill the gap"
        case .sentence: "Build the sentence"
        case .listening: "By ear"
        case .dictation: "Dictation"
        case .pronunciation: "Pronunciation"
        }
    }

    var systemImage: String {
        switch self {
        case .quiz: "square.grid.2x2"
        case .reverseQuiz: "arrow.left.arrow.right"
        case .pairs: "link"
        case .trueFalse: "checkmark.circle"
        case .letters: "character.textbox"
        case .missingLetters: "rectangle.split.3x1"
        case .mixedLetters: "shuffle"
        case .typing: "keyboard"
        case .gap: "text.insert"
        case .sentence: "rectangle.3.group"
        case .listening: "speaker.wave.2"
        case .dictation: "pencil"
        case .pronunciation: "mic"
        }
    }

    /// Why a mode cannot be chosen.
    var needs: String {
        switch self {
        case .quiz, .reverseQuiz, .trueFalse: "Needs at least 2 different words in the stack."
        case .pairs: "Needs at least 2 words."
        case .letters, .typing: "One side of the card is empty."
        case .missingLetters: "Needs at least 2 letters or signs."
        case .mixedLetters: "Needs at least 2 different letters or signs."
        case .gap, .sentence: "Needs an example sentence with the word."
        case .listening, .dictation: "There is no voice for these words."
        case .pronunciation: "Speech recognition does not know this language."
        }
    }

    /// One line over the question.
    func task(_ side: PracticeSide) -> String {
        switch self {
        case .quiz, .listening: "Choose the translation"
        case .reverseQuiz: "Choose the word"
        case .pairs: "Match each word with its translation"
        case .trueFalse: "Is this the right translation?"
        case .letters: "Build the word from letters"
        case .missingLetters: "Type the missing letters"
        case .mixedLetters: "Put the letters in order"
        case .typing: side == .word ? "Type the word" : "Type the translation"
        case .gap: "Choose the word for the gap"
        case .sentence: "Put the sentence together"
        case .dictation: "Type what you hear"
        case .pronunciation: "Say the word"
        }
    }
}

/// The chosen modes as a circle: the one on the screen is highlighted.
struct PracticeModeRing: View {
    let modes: [PracticeMode]
    let current: PracticeMode?

    var body: some View {
        let gap = modes.count > 1 ? 0.035 : 0
        ZStack {
            ForEach(Array(modes.enumerated()), id: \.element) { index, mode in
                Circle()
                    .trim(from: Double(index) / Double(modes.count) + gap, to: Double(index + 1) / Double(modes.count) - gap)
                    .stroke(
                        mode == current ? AppColor.accentStrong : AppColor.textMuted.opacity(0.45),
                        style: StrokeStyle(lineWidth: mode == current ? 3.5 : 2, lineCap: .round)
                    )
            }
        }
        .rotationEffect(.degrees(-90))
        .frame(width: 24, height: 24)
        .accessibilityHidden(true)
    }
}

/// How the modes are arranged in the setup.
enum PracticeModeGroup: String, CaseIterable, Identifiable {
    case recognise, recall, sentence, sound

    var id: String { rawValue }

    var title: String {
        switch self {
        case .recognise: "Recognise"
        case .recall: "Recall"
        case .sentence: "In a sentence"
        case .sound: "By sound"
        }
    }

    var modes: [PracticeMode] {
        let all: [PracticeMode] = switch self {
        case .recognise: [.quiz, .reverseQuiz, .pairs, .trueFalse]
        case .recall: [.letters, .missingLetters, .mixedLetters, .typing]
        case .sentence: [.gap, .sentence]
        case .sound: [.listening, .dictation, .pronunciation]
        }
        return all.filter(PracticeMode.available.contains)
    }
}

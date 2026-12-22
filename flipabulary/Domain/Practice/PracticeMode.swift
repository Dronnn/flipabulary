import Foundation

/// The ways to practise a word. The raw values are stored with every answer and must not change.
enum PracticeMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case quiz
    case reverseQuiz
    case pairs
    case letters
    case typing
    case missingLetters
    case mixedLetters
    case trueFalse
    case gap
    case sentence
    case listening
    case dictation
    case pronunciation

    var id: String { rawValue }

    /// Recognising is easier than recalling, so new words go here first.
    var isRecognition: Bool {
        switch self {
        case .quiz, .reverseQuiz, .pairs, .trueFalse, .listening: true
        case .letters, .typing, .missingLetters, .mixedLetters, .gap, .sentence, .dictation, .pronunciation: false
        }
    }
}

/// How a question was answered. The raw values are stored and must not change.
enum PracticeResult: String, Codable, Sendable {
    case right
    /// A typo or a missing accent.
    case almost
    /// The learner said "Count as right".
    case helped
    case wrong

    var countsAsRight: Bool { self != .wrong }
}

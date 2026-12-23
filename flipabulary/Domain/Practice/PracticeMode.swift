import Foundation

/// The ways to practise a word. The raw values are stored with every answer and must not change.
/// They are asked in this order: recognising before recalling.
enum PracticeMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case quiz
    case reverseQuiz
    case pairs
    case trueFalse
    case letters
    case missingLetters
    case mixedLetters
    case typing
    case gap
    case sentence
    case listening
    case dictation
    case pronunciation

    var id: String { rawValue }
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

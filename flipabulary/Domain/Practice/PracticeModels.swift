import Foundation
import SwiftData

/// One practice. It has no stack: its words can come from several.
@Model
final class PracticeSession {
    @Attribute(.unique) var id: UUID
    var startedAt: Date
    var endedAt: Date?
    /// Raw values of the chosen modes, separated by commas.
    var modesRaw: String
    var plannedWords: Int

    init(id: UUID = UUID(), startedAt: Date, modes: [PracticeMode], plannedWords: Int) {
        self.id = id
        self.startedAt = startedAt
        self.modesRaw = modes.map(\.rawValue).joined(separator: ",")
        self.plannedWords = plannedWords
    }

    var modes: [PracticeMode] {
        modesRaw.split(separator: ",").compactMap { PracticeMode(rawValue: String($0)) }
    }
}

/// One answer in a practice. It never touches the schedule of the word.
@Model
final class PracticeAnswer {
    #Index<PracticeAnswer>([\.cardID, \.timestamp], [\.timestamp])

    /// The id of the question: a second tap on it saves nothing new.
    @Attribute(.unique) var id: UUID
    var sessionID: UUID
    var cardID: UUID
    var modeRaw: String
    var resultRaw: String
    /// Asked again after a mistake. Only the first answer counts for the accuracy.
    var isRepeat: Bool
    var seconds: Double
    var timestamp: Date

    var card: VocabularyCard?

    init(
        id: UUID,
        sessionID: UUID,
        mode: PracticeMode,
        result: PracticeResult,
        isRepeat: Bool,
        seconds: Double,
        timestamp: Date,
        card: VocabularyCard
    ) {
        self.id = id
        self.sessionID = sessionID
        self.cardID = card.id
        self.modeRaw = mode.rawValue
        self.resultRaw = result.rawValue
        self.isRepeat = isRepeat
        self.seconds = seconds
        self.timestamp = timestamp
        self.card = card
    }

    /// Nil for a mode of a newer version of the app.
    var mode: PracticeMode? { PracticeMode(rawValue: modeRaw) }

    var result: PracticeResult {
        get { PracticeResult(rawValue: resultRaw) ?? .wrong }
        set { resultRaw = newValue.rawValue }
    }
}

import AVFoundation

/// Short tones of wood and paper. They follow the silent switch and never stop the learner's music.
@MainActor
final class GameSounds {
    enum Tone: String, CaseIterable {
        case flip = "game-flip", go = "game-go", stamp = "game-stamp", tick = "game-tick", win = "game-win", wrong = "game-wrong"
        case right1 = "game-right-1", right2 = "game-right-2", right3 = "game-right-3", right4 = "game-right-4", right5 = "game-right-5"

        /// Climbs with every right answer in a row.
        static func right(_ inARow: Int) -> Tone { [.right1, .right2, .right3, .right4, .right5][min(4, max(0, inARow - 1))] }
    }

    private var players: [Tone: AVAudioPlayer] = [:]
    private static let queue = DispatchQueue(label: "flipabulary.games.sound", qos: .userInteractive)

    /// Read before the game: the first tone must not make it stutter. Only with sound, and never while a word is recorded or heard: the session is theirs then.
    func prepare() {
        guard players.isEmpty, !DebugLaunch.hostsUnitTests else { return }
        for tone in Tone.allCases {
            guard let url = Bundle.main.url(forResource: tone.rawValue, withExtension: "caf"), let player = try? AVAudioPlayer(contentsOf: url) else { continue }
            player.volume = 0.7
            players[tone] = player
        }
        let ready = Array(players.values)
        Self.queue.async {
            let session = AVAudioSession.sharedInstance()
            if session.category != .ambient { try? session.setCategory(.ambient) }
            ready.forEach { $0.prepareToPlay() }
        }
    }

    func play(_ tone: Tone) {
        guard let player = players[tone] else { return }
        Self.queue.async {
            player.currentTime = 0
            player.play()
        }
    }
}

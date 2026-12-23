import Foundation

/// The letters of a word being put in order. A tile lies in the tray or in one of the places.
struct LetterBoard: Equatable {
    let answer: [Character]
    let tiles: [Character]
    /// Index of the tile in each place. Places may stay empty in between.
    private(set) var places: [Int?]

    /// - Parameter isFilled: the tiles already stand in the places and only change them.
    init(_ letters: PracticeLetters, isFilled: Bool = false) {
        answer = letters.answer
        tiles = letters.tiles
        places = isFilled ? Array(letters.tiles.indices) : Array(repeating: nil, count: letters.answer.count)
    }

    var isFull: Bool { places.allSatisfy { $0 != nil } }
    var filledCount: Int { places.filter { $0 != nil }.count }
    var text: String { String(places.compactMap { $0.map { tiles[$0] } }) }

    func place(of tile: Int) -> Int? { places.firstIndex(of: tile) }

    /// Equal letters are interchangeable.
    func isRight(at place: Int) -> Bool { places[place].map { tiles[$0] == answer[place] } ?? false }

    var isRight: Bool { answer.indices.allSatisfy(isRight(at:)) }

    /// A tap: into the first free place, or back into the tray.
    mutating func tap(_ tile: Int) {
        if let place = place(of: tile) {
            places[place] = nil
        } else if let free = places.firstIndex(of: nil) {
            places[free] = tile
        }
    }

    /// A drop on a place, or outside of all places (nil): back into the tray. On a taken place two letters change
    /// places; a letter that came from the tray sends the old one there.
    mutating func move(_ tile: Int, to place: Int?) {
        let old = self.place(of: tile)
        guard let place else {
            if let old { places[old] = nil }
            return
        }
        guard old != place else { return }
        if let old { places[old] = places[place] }
        places[place] = tile
    }

    /// Places of brackets, dots, spaces: everything that is no letter and no number.
    private var openSigns: [Int] {
        answer.indices.filter { !answer[$0].isLetter && !answer[$0].isNumber && !isRight(at: $0) }
    }
    var hasOpenSigns: Bool { !openSigns.isEmpty }

    /// Puts all of them in their places; the letters are left to the learner.
    mutating func placeSigns() {
        for place in openSigns { fill(place) }
    }

    /// Puts one more right letter in its place.
    mutating func hint() {
        // Wrong letters first: filling the last gap beside one would end the word as a mistake.
        let open = answer.indices.filter { !isRight(at: $0) }
        guard let place = open.first(where: { places[$0] != nil }) ?? open.first else { return }
        fill(place)
    }

    private mutating func fill(_ place: Int) {
        let fitting = tiles.indices.filter { tile in
            tiles[tile] == answer[place] && !(self.place(of: tile).map(isRight(at:)) ?? false)
        }
        // A letter of the tray first: the ones already placed stay.
        guard let tile = fitting.first(where: { self.place(of: $0) == nil }) ?? fitting.first else { return }
        move(tile, to: place)
    }
}

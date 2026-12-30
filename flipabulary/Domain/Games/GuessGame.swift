import Foundation

/// The keys for one language, and which key opens which letter.
struct GuessAlphabet: Equatable, Sendable {
    let keys: [Character]
    /// Whole signs instead of letters: the keys are only some of them.
    let isBank: Bool
    private let locale: Locale

    /// Marks that make a letter of its own; other accents are opened by the plain letter.
    private static let own: [String: String] = [
        "de": "äöüß", "es": "ñ", "pl": "ąćęłńóśźż", "tr": "çğıöşü", "sv": "åäö", "fi": "åäö", "da": "æøå", "nb": "æøå", "no": "æøå",
        "cs": "áčďéěíňóřšťúůýž", "sk": "áäčďéíĺľňóôŕšťúýž", "hu": "áéíóöőúüű", "ro": "ăâîșț", "hr": "čćđšž", "sl": "čšž",
        "lt": "ąčęėįšųūž", "lv": "āčēģīķļņšūž", "et": "äöõüšž", "sq": "çë", "az": "çəğıöşü", "is": "áðéíóúýþæö", "vi": "ăâđêôơư",
        "ru": "абвгдеёжзийклмнопрстуфхцчшщъыьэюя", "uk": "абвгґдеєжзиіїйклмнопрстуфхцчшщьюя", "be": "абвгдеёжзійклмнопрстуўфхцчшыьэюя",
        "bg": "абвгдежзийклмнопрстуфхцчшщъьюя", "sr": "абвгдђежзијклљмнњопрстћуфхцчџш", "mk": "абвгдѓежзѕијклљмнњопрстќуфхцчџш",
        "kk": "аәбвгғдеёжзийкқлмнңоөпрстуұүфхһцчшщъыіьэюя", "el": "αβγδεζηθικλμνξοπρστυφχψω",
        "hy": "աբգդեզէըթժիլխծկհձղճմյնշոչպջռսվտրց\u{588}փքևօֆ", "ka": "აბგდევზთიკლმნოპჟრსტუფქღყშჩცძწჭხჯჰ",
    ]
    private static let latin = "abcdefghijklmnopqrstuvwxyz"

    /// "ու" is one letter of the Armenian alphabet, written with two characters. Here a rare character of the same writing stands for it.
    private static let armenianU: Character = "\u{588}", armenianUHalves: (Character, Character) = ("ո", "ւ")

    static func letters(of text: String) -> [Character] {
        text.reduce(into: []) { letters, letter in
            if letter.lowercased() == "ւ", letters.last?.lowercased() == "ո" { letters[letters.count - 1] = armenianU } else { letters.append(letter) }
        }
    }

    /// As it stands in a word.
    static func written(_ letter: Character) -> String { letter == armenianU ? "ու" : String(letter) }

    /// The first character of a letter that is typed with two.
    func isHalf(_ letter: Character) -> Bool { letter.lowercased() == String(Self.armenianUHalves.0) && keys.contains(Self.armenianU) }

    /// Both typed one after the other.
    func whole(_ first: Character, _ second: Character) -> Character? {
        isHalf(first) && second.lowercased() == String(Self.armenianUHalves.1) ? Self.armenianU : nil
    }

    /// - Parameter words: all letters of the game's words, so that the keys do not tell which word has a rare one.
    init(language: String?, words: [String]) {
        let code = language.map { Locale(identifier: $0).language.languageCode?.identifier ?? $0 } ?? ""
        locale = Locale(identifier: language ?? "en_US_POSIX")
        let locale = locale
        let letters = words.flatMap { Self.letters(of: $0.lowercased(with: locale).precomposedStringWithCanonicalMapping) }.filter(\.isLetter)
        let script = letters.first.flatMap(WordSearchGrid.Script.init)
        var keys: [Character]
        switch script {
        case .latin:
            keys = Array(Self.latin)
            // Next to the letter it comes from.
            for letter in (Self.own[code] ?? "") where !keys.contains(letter) && WordSearchGrid.Script(letter) == .latin {
                let base = Self.plain(letter)
                keys.insert(letter, at: (keys.lastIndex { Self.plain($0) == base } ?? keys.count - 1) + 1)
            }
        case .cyrillic: keys = Array(Self.own[code].flatMap { $0.first == "а" ? $0 : nil } ?? Self.own["ru"]!)
        case .greek: keys = Array(Self.own["el"]!)
        case .armenian: keys = Array(Self.own["hy"]!)
        case .georgian: keys = Array(Self.own["ka"]!)
        default: keys = []
        }
        guard !keys.isEmpty else {
            self.keys = []
            isBank = true
            return
        }
        // Of this writing only: a word in another one gets an alphabet of its own.
        for letter in letters where Self.key(for: letter, among: keys) == nil && WordSearchGrid.Script(letter) == script { keys.append(letter) }
        self.keys = keys
        isBank = false
    }

    private static func plain(_ letter: Character) -> Character {
        switch letter {
        case "ß": "s"
        case "ı": "i"
        case "ł": "l"
        case "đ": "d"
        case "ø": "o"
        case "æ": "a"
        case "ς": "σ"
        default: String(letter).folding(options: .diacriticInsensitive, locale: nil).first ?? letter
        }
    }

    private static let tones: Set<UInt32> = [0x300, 0x301, 0x303, 0x309, 0x323]

    private static func key(for letter: Character, among keys: [Character]) -> Character? {
        if keys.contains(letter) { return letter }
        // Vietnamese "ấ" is the letter "â" with a tone.
        let toneless = String(String.UnicodeScalarView(String(letter).decomposedStringWithCanonicalMapping.unicodeScalars.filter { !tones.contains($0.value) }))
            .precomposedStringWithCanonicalMapping.first
        if let toneless, keys.contains(toneless) { return toneless }
        let base = plain(letter)
        return keys.contains(base) ? base : nil
    }

    /// On the phone's keyboard the next tap can change this sign: ㄱ and ㅏ, a Hindi or Thai letter and its vowel, "dd" for "đ" in Vietnamese.
    func canGrow(_ letter: Character) -> Bool {
        guard isBank else { return locale.language.languageCode == "vi" && keys.contains { $0 != letter && Self.plain($0) == letter } }
        guard let value = letter.unicodeScalars.first?.value else { return false }
        if (0x3130...0x318F).contains(value) || WordSearchGrid.Script(letter) == .hangul { return true }
        return letter.isLetter && WordSearchGrid.Script(letter) == nil && !Self.isSemitic(value)
    }

    private static func isSemitic(_ value: UInt32) -> Bool { (0x590...0x6FF).contains(value) }

    /// Arabic and Hebrew vowel marks are not typed: the letter alone opens "كِ".
    private static func withoutVowels(_ letter: Character) -> Character {
        guard letter.unicodeScalars.count > 1, let first = letter.unicodeScalars.first, isSemitic(first.value) else { return letter }
        return Character(first)
    }

    /// The key that opens this letter; the sign itself where there is no alphabet.
    func key(for letter: Character) -> Character? {
        guard letter.isLetter || isBank && !letter.isWhitespace && !letter.isPunctuation else { return nil }
        // A letter of an alphabet is no sign: it came from the keyboard of another language.
        if isBank, WordSearchGrid.Script(letter)?.isAlphabet == true { return nil }
        let small = String(letter).lowercased(with: locale).precomposedStringWithCanonicalMapping.first ?? letter
        if isBank { return Self.withoutVowels(small) }
        // Alone it is no letter today: the second half of "ու", whose first half has counted already.
        if small == Self.armenianUHalves.1, !keys.contains(small), keys.contains(Self.armenianU) { return Self.armenianU }
        return Self.key(for: small, among: keys)
    }

    func shown(_ key: Character) -> String {
        if key == Self.armenianU { return "Ու" }
        guard !isBank, WordSearchGrid.Script(key)?.hasCapitals != false else { return String(key) }
        let capital = String(key).uppercased(with: locale)
        // "ß" has no capital that is used.
        return capital.count == 1 ? capital : String(key)
    }
}

struct GuessGame: Sendable {
    struct Puzzle: Sendable {
        let word: PracticeWord
        /// As it is written, without the article.
        let letters: [Character]
        /// What the learner can tap: the alphabet, or a bank of signs with those of the word among them.
        let keys: [Character]
        let alphabet: GuessAlphabet
        /// Open from the start where several words have this translation.
        var given: Character?

        /// Spaces, hyphens and apostrophes are there from the start.
        func isOpen(_ place: Int, _ tried: Set<Character>) -> Bool {
            guard let key = alphabet.key(for: letters[place]) else { return true }
            return tried.contains(key)
        }

        var needed: Set<Character> { Set(letters.compactMap(alphabet.key)) }
    }

    enum Event: Equatable { case none, right, wrong, solved, lost }

    private struct Writing: Hashable {
        let language: String?
        let script: WordSearchGrid.Script?

        init(_ word: PracticeWord) {
            language = word.wordLanguage
            script = WordSearchGrid.withoutArticle(word).first(where: \.isLetter).flatMap(WordSearchGrid.Script.init)
        }
    }

    static let petals = 6
    static let bank = 14

    let puzzles: [Puzzle]
    private(set) var number = 0
    private(set) var tried: Set<Character> = []
    private(set) var petals = Self.petals
    /// Petals kept, for each word that is over.
    private(set) var log: [Int] = []
    private(set) var helped: Set<UUID> = []
    /// Typed, but perhaps only the first half of a letter: it counts with the next one or after a moment.
    private(set) var held: Character?

    static func letters(of word: PracticeWord) -> [Character]? {
        let letters = GuessAlphabet.letters(of: WordSearchGrid.withoutArticle(word)), signs = letters.filter(\.isLetter)
        guard letters.count <= 14, let first = signs.first else { return nil }
        // "WiFi-сеть": the keys are of one alphabet, the other letters could not be guessed.
        let scripts = Set(signs.map(WordSearchGrid.Script.init))
        guard scripts.count == 1 || !scripts.contains(where: { $0?.isAlphabet == true }) else { return nil }
        let isDense = WordSearchGrid.Script(first).map(\.isDense) ?? false
        return (isDense ? 2...8 : 3...12).contains(signs.count) && Set(signs).count > 1 && !letters.contains(where: \.isNumber) ? letters : nil
    }

    init?(
        words: GameWords, after seen: Set<UUID> = [], where fits: (PracticeWord) -> Bool = { _ in true },
        using generator: inout some RandomNumberGenerator
    ) {
        var picked = words.pick(5, after: seen, where: { Self.letters(of: $0) != nil && !words.isAmbiguous($0.id) && fits($0) }, using: &generator)
        // Two words with one translation: the first letter tells which is meant.
        if picked.count < 5 {
            let shared = words.pick(5, after: seen, where: { word in
                Self.letters(of: word).map { Set($0.filter(\.isLetter)).count > 2 } == true && words.isAmbiguous(word.id) && fits(word)
            }, using: &generator)
            picked += shared.filter { word in !picked.contains { words.collide($0.id, word.id) } }.prefix(5 - picked.count)
        }
        guard picked.count >= GameKind.guess.leastWords else { return nil }
        // One alphabet for all words of a language in one writing: a stack can hold two, whatever its language says.
        // A part of a big library shows its letters as well.
        let known = picked + words.words.prefix(400)
        let alphabets = Dictionary(grouping: known, by: Writing.init).mapValues { group in
            GuessAlphabet(language: group[0].wordLanguage, words: group.filter { Self.letters(of: $0) != nil }.map(WordSearchGrid.withoutArticle))
        }
        puzzles = picked.compactMap { word -> Puzzle? in
            guard let letters = Self.letters(of: word), let alphabet = alphabets[Writing(word)] else { return nil }
            let given = words.isAmbiguous(word.id) ? letters.lazy.compactMap(alphabet.key).first : nil
            guard alphabet.isBank else { return Puzzle(word: word, letters: letters, keys: alphabet.keys, alphabet: alphabet, given: given) }
            let own = Set(letters.compactMap(alphabet.key)), kind = letters.first(where: \.isLetter).flatMap(WordSearchGrid.Script.init)
            let others = Set(known.flatMap { Array(WordSearchGrid.withoutArticle($0)) }.filter {
                $0.isLetter && WordSearchGrid.Script($0) == kind
            }.compactMap(alphabet.key)).subtracting(own).sorted().shuffled(using: &generator)
            let keys = (own.sorted() + others.prefix(max(0, Self.bank - own.count))).shuffled(using: &generator)
            return Puzzle(word: word, letters: letters, keys: keys, alphabet: alphabet, given: given)
        }
        tried = given
    }

    private var given: Set<Character> { puzzle.given.map { [$0] } ?? [] }
    var puzzle: Puzzle { puzzles[min(number, puzzles.count - 1)] }
    var isWordOver: Bool { log.count > number }
    var isOver: Bool { log.count == puzzles.count }
    var isSolved: Bool { puzzle.needed.isSubset(of: tried) }

    func isOpen(_ place: Int) -> Bool { isWordOver || puzzle.isOpen(place, tried) }

    /// A tap on a key or a letter from the keyboard of the phone. One that was tried before costs nothing.
    mutating func guess(_ letter: Character) -> Event {
        guard !isWordOver, let key = puzzle.alphabet.key(for: letter), tried.insert(key).inserted else { return .none }
        if puzzle.needed.contains(key) {
            guard isSolved else { return .right }
            log.append(petals)
            return .solved
        }
        petals -= 1
        guard petals == 0 else { return .wrong }
        log.append(0)
        return .lost
    }

    /// From a keyboard, where a letter can need two characters. Returns what counts now.
    mutating func type(_ letter: Character) -> [Character] {
        let alphabet = puzzle.alphabet, first = release()
        if let first, let whole = alphabet.whole(first, letter) { return [whole] }
        let before = first.map { [$0] } ?? []
        // A right letter, or one tried before, costs nothing and need not wait.
        guard alphabet.isHalf(letter), let key = alphabet.key(for: letter), !puzzle.needed.contains(key), !tried.contains(key), first == nil else {
            return before + [letter]
        }
        held = letter
        return before
    }

    mutating func release() -> Character? {
        defer { held = nil }
        return held
    }

    var canOpen: Bool { !isWordOver && petals > 1 }

    /// All places of one letter, for a petal. The first one that is still closed.
    mutating func openLetter() -> (key: Character, event: Event)? {
        guard canOpen, let key = puzzle.letters.lazy.compactMap(puzzle.alphabet.key).first(where: { !tried.contains($0) }) else { return nil }
        petals -= 1
        helped.insert(puzzle.word.id)
        return (key, guess(key))
    }

    mutating func next() {
        guard isWordOver, number + 1 < puzzles.count else { return }
        number += 1
        held = nil
        tried = given
        petals = Self.petals
    }

    var kept: Int { log.reduce(0, +) }
    var most: Int { puzzles.count * Self.petals }
    var stars: Int { kept * 4 >= most * 3 ? 3 : kept * 2 >= most ? 2 : 1 }
    var answers: [GameAnswer] {
        zip(puzzles, log).map { GameAnswer(wordID: $0.word.id, helped.contains($0.word.id) ? .helped : $1 >= 4 ? .known : .retried) }
    }
}

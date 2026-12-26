import XCTest
@testable import flipabulary

final class PracticePlanTests: XCTestCase {
    private let stack = UUID()

    private func word(
        _ word: String, _ translation: String, stack: UUID? = nil,
        example: String? = nil, translated: String? = nil, pos: String? = nil
    ) -> PracticeWord {
        PracticeWord(
            id: UUID(), stackID: stack ?? self.stack, word: word, translation: translation,
            sourceExample: example, translatedExample: translated, partOfSpeech: pos
        )
    }

    func testBracketsTellTwoQuestionsApart() {
        let money = word("bank (financial institution)", "банк"), river = word("bank (river)", "берег"), any = word("bank", "отмель")
        let pool = PracticePool(words: [money, river, any])
        XCTAssertEqual(Set(pool.rightAnswers(for: river, side: .translation)), ["берег", "отмель"])
        XCTAssertEqual(Set(pool.rightAnswers(for: any, side: .translation)), ["банк", "берег", "отмель"])
    }

    func testAnAnswerOnSeveralLinesIsNoWrongOptionForItself() {
        let lines = word("Eis", "ice\ncream")
        XCTAssertFalse(PracticePool(words: [lines], others: [word("Rahmeis", "ice cream")]).fits(lines, .quiz))
    }

    /// Different words without spaces: "waaa", "waab", ...
    private func words(_ count: Int) -> [PracticeWord] {
        let letters = Array("abcdefghij")
        return (0..<count).map { index in
            let name = String([letters[index / 100 % 10], letters[index / 10 % 10], letters[index % 10]])
            return word("w" + name, "t" + name)
        }
    }

    private func plan(_ pool: PracticePool, _ modes: Set<PracticeMode>, _ count: Int, seed: UInt64 = 1) -> [PracticeQuestion] {
        var generator = SeededGenerator(seed: seed)
        return PracticePlan.questions(pool: pool, modes: modes, count: count, using: &generator)
    }

    // MARK: Fits

    func testWhichWordsFitWhichMode() {
        let others = [word("one", "один"), word("two", "два"), word("three", "три")]
        func modes(_ word: PracticeWord) -> Set<PracticeMode> {
            let pool = PracticePool(words: [word], others: others)
            return Set(PracticeMode.allCases.filter { pool.fits(word, $0) })
        }
        // Whatever the learner wrote can be learned: phrases, brackets, numbers, any length.
        let always: Set<PracticeMode> = [.quiz, .reverseQuiz, .trueFalse, .letters, .missingLetters, .mixedLetters, .typing]
        for text in ["ephemeral", "dog", "ox", "1000", "a+b=c", "дядя/тётя", "դզե՛ց (դզել)", "der Hund", "wrist (doll)", "Guten Tag!"] {
            XCTAssertEqual(modes(word(text, "x")), always, text)
        }
        XCTAssertEqual(modes(word(String(repeating: "ab ", count: 100) + "c", "x")), always)
        XCTAssertEqual(modes(word("о", "x")), always.subtracting([.missingLetters, .mixedLetters]))
        XCTAssertEqual(modes(word("aaaa", "а")), always.subtracting([.mixedLetters]), "all letters the same")
        var turkish = word("IIIIı", "x")
        XCTAssertTrue(modes(turkish).contains(.mixedLetters))
        turkish.wordLanguage = "tr"
        XCTAssertFalse(modes(turkish).contains(.mixedLetters), "the tiles are lower case, all of them ı")
        XCTAssertEqual(modes(word(" ", "собака")), [])
        XCTAssertEqual(
            modes(word("fame", "слава", example: "His fame can be great.", translated: "Его слава может быть большой.")),
            always.union([.gap, .sentence])
        )
        var heard = word("ox", "бык")
        heard.canBeHeard = true
        XCTAssertEqual(modes(heard), always.union([.listening, .dictation]))
    }

    func testGap() {
        func gap(_ saved: String, _ example: String) -> String? {
            guard let (line, ranges) = PracticePool.gap(in: word(saved, "x", example: example)) else { return nil }
            return ranges.reversed().reduce(into: line) { $0.replaceSubrange($1, with: "_") }
        }
        XCTAssertEqual(gap("cat", "A cat is not a category."), "A _ is not a category.")
        XCTAssertEqual(gap("cat", "A cat sees a cat."), "A _ sees a _.")
        XCTAssertEqual(gap("cat", "No match.\nMy cat sleeps."), "My _ sleeps.")
        XCTAssertNil(gap("cat", "Categories"))
        XCTAssertNil(gap("cat", "cat."))
        XCTAssertNil(gap("cat", "Cats run."))
        XCTAssertEqual(gap("犬", "私は犬が好き"), "私は_が好き")
        XCTAssertEqual(gap("cat", "私はcatが好き"), "私は_が好き")
        XCTAssertNil(gap("cat", "A category is 分類."))
        XCTAssertEqual(gap("cat", "Cat after cat walked in."), "_ after _ walked in.")
        XCTAssertNil(gap("人", "我喜欢人民币"))
    }

    func testGapTranslation() {
        let two = word("cat", "кот", example: "No match.\nMy cat sleeps.", translated: "Мимо.\nМой кот спит.")
        XCTAssertEqual(PracticePool.gapTranslation(of: two, line: "My cat sleeps."), "Мой кот спит.")
        let uneven = word("cat", "кот", example: "No match.\nMy cat sleeps.", translated: "Мой кот спит.")
        XCTAssertEqual(PracticePool.gapTranslation(of: uneven, line: "My cat sleeps."), "Мой кот спит.")
        XCTAssertNil(PracticePool.gapTranslation(of: word("cat", "кот", example: "My cat sleeps."), line: "My cat sleeps."))
    }

    func testMissingLetters() throws {
        for seed in 1...30 {
            var generator = SeededGenerator(seed: UInt64(seed))
            let letters = try XCTUnwrap(PracticePool.missingLetters(of: word("ice-cream", "x"), using: &generator))
            XCTAssertEqual(letters.hidden.count, 2)
            XCTAssertFalse(letters.hidden.contains(0))
            XCTAssertFalse(letters.hidden.contains(3), "the hyphen stays")
        }
        // Spaces are never hidden, and the whole phrase may be typed with or without them.
        for seed in 1...30 {
            var generator = SeededGenerator(seed: UInt64(seed))
            let phrase = try XCTUnwrap(PracticePool.missingLetters(of: word("Guten Tag!", "x"), using: &generator))
            XCTAssertTrue(phrase.hidden.allSatisfy { phrase.letters[$0].isLetter })
            for typed in ["Guten Tag!", "gutentag!"] { XCTAssertEqual(phrase.verdict(typed: typed, language: nil), .right) }
            for place in phrase.hidden { XCTAssertEqual(phrase.letter(at: place, typed: "Guten Tag!"), phrase.letters[place]) }
        }
        // é p _ e m _ r e
        let letters = MissingLetters(letters: Array("éphémère"), hidden: [2, 5])
        XCTAssertNil(letters.letter(at: 5, typed: "h"))
        XCTAssertEqual(letters.letter(at: 5, typed: "h è"), "è")
        XCTAssertFalse(letters.canBeChecked("h"))
        XCTAssertEqual(letters.verdict(typed: "HÈ", language: nil), .right)
        XCTAssertEqual(letters.verdict(typed: "he", language: nil), .almost)
        XCTAssertEqual(letters.verdict(typed: "ha", language: nil), .wrong, "no typo with so few letters")
        XCTAssertEqual(letters.verdict(typed: "éphémère", language: nil), .right, "the whole word")
        XCTAssertEqual(letters.verdict(typed: "hèè", language: nil), .wrong)
        XCTAssertEqual(letters.letter(at: 2, typed: "éphémère"), "h", "the places show what was meant")
        XCTAssertEqual(letters.hint(typed: "x", language: nil), "h")
        XCTAssertEqual(letters.hint(typed: "ho", language: nil), "hè")
    }

    func testMixedLettersAndSentencesAreNeverInOrder() throws {
        let asked = word("Anna", "x", example: "He is what he is", translated: "x")
        let pool = PracticePool(words: [asked])
        for seed in 1...30 {
            var generator = SeededGenerator(seed: UInt64(seed))
            let letters = try XCTUnwrap(pool.mixedLetters(for: asked, using: &generator))
            XCTAssertNotEqual(letters.tiles, letters.answer)
            XCTAssertEqual(letters.tiles.sorted(), letters.answer.sorted())
            let sentence = try XCTUnwrap(PracticePool.sentenceTiles(of: asked, using: &generator))
            XCTAssertNotEqual(sentence.tiles, sentence.answer)
            XCTAssertEqual(sentence.tiles.sorted(), sentence.answer.sorted())
        }
    }

    func testSentence() {
        func tiles(_ example: String?, _ translated: String?) -> [String]? {
            PracticePool.sentence(of: word("a", "b", example: example, translated: translated))?.tiles
        }
        XCTAssertEqual(tiles("I see you", "Я вижу тебя"), ["I", "see", "you"])
        XCTAssertEqual(tiles("I see", "Я вижу"), ["I", "see"])
        XCTAssertNil(tiles("See", "Вижу"))
        XCTAssertEqual(tiles("I see you", nil), ["I", "see", "you"])
        XCTAssertEqual(PracticePool.sentence(of: word("a", "b", example: "I see you"))?.translation, "b")
        XCTAssertNil(PracticePool.sentence(of: word("Sehr geehrte Damen", "Уважаемые дамы")), "without an example there is no sentence")
        XCTAssertEqual(tiles("A category is 分類.", "x")?.count, 4)
        XCTAssertNil(tiles("私は 犬が とても好き", "x"))
        XCTAssertEqual(PracticePool.sentence(of: word("a", "b", example: "One.\nI see you", translated: "Я вижу тебя"))?.translation, "b", "which translation belongs to which line is not known")
        XCTAssertEqual(tiles("One.\nI see you", "Раз.\nЯ вижу тебя"), ["I", "see", "you"])
    }

    // MARK: Wrong options

    func testWrongOptionsNeverHoldARightAnswerOrAnotherStack() {
        let asked = word("dog", "собака, пёс")
        let pool = PracticePool(words: [asked], others: [
            word("hound", "пес"),
            word("Dog", "кобель"),
            word("doggy", "собака"),
            word("cat", "кошка"),
            word("kitty", "Кошка"),
            word("cow", "корова"),
            word("Hund", "лошадь", stack: UUID()),
            word("x", " ")
        ])
        for seed in 1...50 {
            var generator = SeededGenerator(seed: UInt64(seed))
            let meanings = pool.wrongOptions(for: asked, side: .translation, count: 3, using: &generator).map { $0.translation.lowercased() }
            // "Dog" is the same word: its other meaning is right too.
            XCTAssertEqual(Set(meanings), ["кошка", "корова"], "seed \(seed)")
            XCTAssertEqual(meanings.count, 2)
            let answers = pool.wrongOptions(for: asked, side: .word, count: 9, using: &generator).map(\.word)
            XCTAssertTrue(Set(answers).isDisjoint(with: ["hound", "Dog", "doggy", "Hund"]), "\(answers)")
        }
        XCTAssertTrue(pool.fits(asked, .quiz), "two wrong options are enough")
        XCTAssertFalse(PracticePool(words: [asked], others: [word("hound", "пес")]).fits(asked, .quiz))
        XCTAssertTrue(pool.fits(asked, .trueFalse))
        XCTAssertEqual(Set(pool.rightAnswers(for: asked, side: .word)), ["dog", "hound", "doggy"])
        XCTAssertEqual(pool.rightAnswers(for: asked, side: .word).first, "dog")
    }

    func testAListOfMeaningsDoesNotTakeThePlaceOfTwoOptions() {
        let asked = word("собака", "dog", pos: "noun")
        let others = [word("a", "cat, cow", pos: "noun"), word("b", "cat"), word("c", "cow"), word("d", "hen")]
        for order in [others, others.reversed()] {
            let pool = PracticePool(words: [asked], others: order)
            XCTAssertTrue(pool.fits(asked, .quiz))
            for seed in 1...20 {
                var generator = SeededGenerator(seed: UInt64(seed))
                XCTAssertEqual(pool.wrongOptions(for: asked, side: .translation, count: 3, using: &generator).count, 3)
            }
        }
    }

    func testArticlesKeepWordsApart() {
        var lake = word("der See", "lake"), sea = word("die See", "sea")
        lake.wordLanguage = "de"
        sea.wordLanguage = "de"
        XCTAssertEqual(PracticePool(words: [lake, sea]).rightAnswers(for: lake, side: .translation), ["lake"])
    }

    func testPlausibleOptionsComeFirst() {
        let asked = word("run", "бегать", pos: "verb")
        let pool = PracticePool(
            words: [asked, word("table", "стол из дерева", pos: "noun")],
            others: [word("swim", "плавать", pos: "Verb"), word("red", "красный", pos: "adj"), word("long", "очень длинный", pos: "adj")]
        )
        var generator = SeededGenerator(seed: 3)
        XCTAssertEqual(
            pool.wrongOptions(for: asked, side: .translation, count: 3, using: &generator).map(\.word),
            ["table", "swim", "red"], "words of the practice, then the same part of speech, then a similar length"
        )
    }

    // MARK: Plan

    func testEveryWordIsAskedOnceInEveryMode() {
        let pool = PracticePool(words: words(30))
        for seed in 1...30 {
            let questions = plan(pool, [.quiz, .letters, .typing], 10, seed: UInt64(seed))
            // One mode after the other, and the same ten words in each.
            XCTAssertEqual(questions.map(\.mode), [.quiz, .letters, .typing].flatMap { Array(repeating: $0, count: 10) })
            let turns = [0, 10, 20].map { questions[$0..<$0 + 10].flatMap(\.wordIDs) }
            XCTAssertEqual(Set(turns.map(Set.init)).count, 1)
            XCTAssertEqual(Set(turns[0]).count, 10)
            XCTAssertNotEqual(turns[0], turns[1], "in another order")
            XCTAssertEqual(questions.suffix(3).map(\.side), [.translation, .word, .translation])
        }
        XCTAssertEqual(plan(pool, [.quiz], 10), plan(pool, [.quiz], 10), "the same seed gives the same practice")
        XCTAssertNotEqual(plan(pool, [.quiz], 10), plan(pool, [.quiz], 10, seed: 2))
        XCTAssertEqual(plan(pool, [.quiz], 100).count, 30)
        XCTAssertEqual(plan(pool, [], 10), [])
        XCTAssertEqual(plan(PracticePool(words: []), [.quiz, .pairs], 10), [])
    }

    /// Every word in every mode: three words in eight modes are 24 tasks.
    func testThreeWordsInEightModesAreTwentyFourTasks() {
        let pool = PracticePool(words: [word("Հրաշալի", "прекрасно"), word("Գերազանց", "отлично"), word("դզե՛ց (դզել)", "круто!")])
        let modes = Set(PracticeMode.available).subtracting([.gap, .sentence])
        XCTAssertEqual(modes.count, 8)
        let asked = plan(pool, modes, 3).flatMap { question in question.wordIDs.map { "\($0) \(question.mode)" } }
        XCTAssertEqual(asked.count, 24)
        XCTAssertEqual(Set(asked).count, 24)
        XCTAssertEqual(PracticePlan.tasksPerWord(in: pool, modes: modes), [8, 8, 8])
    }

    func testWordsAreTakenAtRandom() {
        let all = words(40)
        let ids = Set(all.prefix(20).map(\.id))
        let share = (1...200).map { seed in
            plan(PracticePool(words: all), [.typing], 10, seed: UInt64(seed)).flatMap(\.wordIDs).filter(ids.contains).count
        }.reduce(0, +)
        XCTAssertEqual(Double(share) / 2_000, 0.5, accuracy: 0.06)
    }

    func testAModeThatFitsOneWordAlwaysHasIt() {
        let sentence = word("ox", "бык", example: "An ox is big", translated: "Бык - большой")
        let short = ["ab", "cd", "ef", "gh", "ij", "kl", "mn", "op"].map { word($0, "т" + $0) }
        let pool = PracticePool(words: short + [sentence])
        for seed in 1...60 {
            let questions = plan(pool, [.pairs, .quiz, .sentence], 6, seed: UInt64(seed))
            XCTAssertEqual(questions.filter { $0.mode == .sentence }.flatMap(\.wordIDs), [sentence.id], "seed \(seed)")
            for mode in [PracticeMode.pairs, .quiz] {
                let ids = questions.filter { $0.mode == mode }.flatMap(\.wordIDs)
                XCTAssertEqual(ids.count, 6)
                XCTAssertEqual(Set(ids).count, 6)
            }
        }
    }

    func testRoundsOfPairs() {
        let sizes = [3: [3], 4: [4], 5: [5], 6: [3, 3], 7: [4, 3], 9: [5, 4], 11: [4, 4, 3], 12: [4, 4, 4]]
        for (count, expected) in sizes {
            let questions = plan(PracticePool(words: words(20)), [.pairs], count)
            XCTAssertEqual(questions.map(\.wordIDs.count).sorted(by: >), expected, "\(count) words")
            XCTAssertEqual(Set(questions.flatMap(\.wordIDs)).count, count)
        }
        XCTAssertEqual(plan(PracticePool(words: words(2)), [.pairs], 10).map(\.wordIDs.count), [2])
        XCTAssertEqual(plan(PracticePool(words: words(20)), [.pairs], 2).map(\.wordIDs.count), [2])
        XCTAssertEqual(plan(PracticePool(words: words(1)), [.pairs], 10), [])
    }

    func testWordsWithTheSameTranslationAreKeptApartInPairsWherePossible() {
        let twins = [word("dog", "собака"), word("hound", "Собака, гончая"), word("dog", "псина")]
        func collisions(_ pool: PracticePool, _ question: PracticeQuestion) -> Bool {
            let round = question.wordIDs.compactMap(pool.word)
            return round.enumerated().contains { index, first in round.dropFirst(index + 1).contains { pool.collide(first, $0) } }
        }
        let pool = PracticePool(words: twins + words(6))
        let only = PracticePool(words: twins)
        for seed in 1...60 {
            let questions = plan(pool, [.pairs], 9, seed: UInt64(seed))
            XCTAssertEqual(questions.map(\.wordIDs.count), [3, 3, 3])
            XCTAssertFalse(questions.contains { collisions(pool, $0) })
            // Nothing but twins: they are asked all the same.
            XCTAssertEqual(plan(only, [.pairs], 3, seed: UInt64(seed)).map(\.wordIDs.count), [3])
            XCTAssertEqual(plan(only, [.pairs, .typing], 3, seed: UInt64(seed)).flatMap(\.wordIDs).count, 6)
        }
    }

    /// A stack of three: brackets and a stress mark, two words with a common translation.
    func testASmallStackFitsEveryMode() {
        let words = [
            word("Հրաշալի", "прекрасно, замечательно"), word("Գերազանց", "отлично, превосходно"),
            word("դզե՛ց (դզել)", "круто!, супер!, отлично!")
        ]
        let pool = PracticePool(words: words)
        XCTAssertEqual(String(PracticePool.letters(of: words[2])), "դզե՛ց (դզել)", "as it was written")
        for mode in [PracticeMode.quiz, .reverseQuiz, .pairs, .trueFalse, .letters, .missingLetters, .mixedLetters, .typing] {
            XCTAssertEqual(Set(plan(pool, [mode], 3).flatMap(\.wordIDs)), Set(words.map(\.id)), "\(mode)")
        }
    }

    /// Every combination of modes, any number of words: each word once in each mode that can ask it.
    func testEveryCombinationOfModesAsksEveryWordInEveryMode() {
        func sentence(_ text: String, _ meaning: String) -> PracticeWord {
            word(text, meaning, example: "Here is \(text) again", translated: "Вот \(meaning)")
        }
        let three = [
            word("Հրաշալի", "прекрасно, замечательно"), word("Գերազանց", "отлично, превосходно"),
            word("դզե՛ց (դզել)", "круто!, супер!, отлично!")
        ]
        let libraries: [(name: String, words: [PracticeWord], unavailable: Set<PracticeMode>)] = [
            ("three words without examples", three, [.gap, .sentence]),
            ("three words with examples", [sentence("cat", "кот"), sentence("river", "река"), sentence("go home", "идти домой")], []),
            ("only one has an example", words(6) + [sentence("cat", "кот")], []),
            ("one word", [sentence("cat", "кот")], [.quiz, .reverseQuiz, .trueFalse, .pairs, .gap]),
            ("two words", [sentence("cat", "кот"), word("a", "б")], []),
            ("equal translations", [word("a b", "x"), word("cd", "x"), word("ef", "x")], [.quiz, .trueFalse, .reverseQuiz, .gap, .sentence]),
            ("many words", words(14) + [sentence("cat", "кот"), word("7", "семь")], [])
        ]
        for library in libraries {
            let pool = PracticePool(words: library.words)
            for choice in 1..<(1 << PracticeMode.available.count) {
                let chosen = Set(PracticeMode.available.indices.filter { choice & 1 << $0 != 0 }.map { PracticeMode.available[$0] })
                let possible = chosen.subtracting(library.unavailable)
                let fitting = PracticePlan.fitting(in: pool, modes: chosen).count
                let minimum = PracticePlan.minimumCount(in: pool, modes: chosen)
                for count in Set([1, minimum, 5, fitting]) where count > 0 {
                    let questions = plan(pool, chosen, count, seed: UInt64(choice))
                    let place = "\(library.name), \(count) words, \(chosen.map(\.rawValue).sorted())"
                    guard Set(questions.map(\.mode)) == possible else { return XCTFail("modes: " + place) }
                    guard Set(questions.flatMap(\.wordIDs)).count == min(max(count, minimum), fitting) else { return XCTFail("words: " + place) }
                    for question in questions {
                        guard question.wordIDs.compactMap(pool.word).allSatisfy({ pool.fits($0, question.mode) }),
                              (question.mode == .pairs) == (question.wordIDs.count > 1) else { return XCTFail("question: " + place) }
                    }
                    let asked = questions.flatMap { question in question.wordIDs.map { "\($0) \(question.mode)" } }
                    let words = Set(questions.flatMap(\.wordIDs)).compactMap(pool.word)
                    var expected = Set(possible.flatMap { mode in words.filter { pool.fits($0, mode) }.map { "\($0.id) \(mode)" } })
                    // One word alone makes no pair.
                    if words.count == 1 { expected = expected.filter { !$0.hasSuffix(" pairs") } }
                    guard asked.count == expected.count, Set(asked) == expected else { return XCTFail("every word in every mode: " + place) }
                    if count == fitting {
                        guard PracticePlan.tasksPerWord(in: pool, modes: chosen).reduce(0, +) == asked.count else { return XCTFail("number of tasks: " + place) }
                    }
                    // The modes come one after the other.
                    let turns = questions.map(\.mode).reduce(into: [PracticeMode]()) { if $0.last != $1 { $0.append($1) } }
                    guard turns.count == possible.count else { return XCTFail("turns: " + place) }
                }
            }
        }
    }

    func testAThirdWordCanMakeTwoWordsCollide() {
        let dog = word("dog", "собака"), hound = word("hound", "гончая")
        XCTAssertFalse(PracticePool(words: [dog, hound]).collide(dog, hound))
        let pool = PracticePool(words: [dog, hound], others: [word("dog", "гончая")])
        XCTAssertTrue(pool.collide(dog, hound))
        XCTAssertTrue(pool.collide(hound, dog))
        XCTAssertTrue(pool.accepts(dog, translationOf: hound))
        XCTAssertFalse(pool.accepts(hound, translationOf: dog), "nobody saved it like this")
    }

    func testFittingCountIsWhatAFullPracticeAsks() {
        let mixed = words(6) + [
            word("der Hund", "собака"), word("die Katze", "кошка"), word("die Kuh", "корова"), word("das Huhn", "курица"),
            word("das Pferd", "лошадь"), word("die Ente", "утка"), word("die Gans", "гусь"), word("der Hund", "пёс")
        ]
        let pool = PracticePool(words: mixed)
        XCTAssertEqual(PracticePlan.fitting(in: pool, modes: [.sentence]).count, 0)
        for modes in [[.letters], [.pairs], [.letters, .pairs], [.quiz, .pairs], [.typing, .letters]] as [Set<PracticeMode>] {
            let count = PracticePlan.fitting(in: pool, modes: modes).count
            for seed in 1...20 {
                let asked = plan(pool, modes, 100, seed: UInt64(seed)).flatMap(\.wordIDs)
                XCTAssertEqual(Set(asked).count, count, "\(modes)")
                XCTAssertEqual(asked.count, PracticePlan.tasksPerWord(in: pool, modes: modes).reduce(0, +), "\(modes)")
            }
        }
    }

    func testALargeSetIsCountedQuickly() {
        let start = Date()
        let pool = PracticePool(words: (0..<10_000).map { word("word\($0)", "слово\($0)") })
        XCTAssertEqual(PracticePlan.fitting(in: pool, modes: [.quiz, .pairs, .typing]).count, 10_000)
        XCTAssertEqual(PracticePlan.fitting(in: pool, modes: [.pairs]).count, 10_000)
        XCTAssertEqual(plan(pool, [.quiz, .pairs, .typing], 10_000).flatMap(\.wordIDs).count, 30_000)
        XCTAssertEqual(PracticePlan.tasksPerWord(in: pool, modes: [.quiz, .pairs, .typing]).reduce(0, +), 30_000)
        XCTAssertLessThan(Date().timeIntervalSince(start), 15, "a debug build; far more than any real set")
    }

    // MARK: Repeats

    func testAWrongWordComesBackInItsModeUntilItIsRight() {
        let pool = PracticePool(words: words(6))
        var generator = SeededGenerator(seed: 5)
        var queue = PracticeQueue(plan(pool, [.quiz, .typing], 3))
        let missed = queue.questions[1]
        var tries = 0
        while queue.current?.mode == .quiz {
            let isMissed = queue.current?.wordIDs == missed.wordIDs
            if isMissed { tries += 1 }
            queue.advance(wrong: isMissed && tries <= 100 ? Set(missed.wordIDs) : [], using: &generator)
        }
        XCTAssertEqual(tries, 101, "a hundred times wrong, then right")
        XCTAssertEqual(queue.questions.count, 106)
        XCTAssertEqual(queue.questions[3..<103].map(\.repeatNumber), Array(1...100))
        XCTAssertTrue(queue.questions[3..<103].allSatisfy { $0.wordIDs == missed.wordIDs && $0.mode == .quiz && $0.side == missed.side })
        XCTAssertEqual(Set(queue.questions.map(\.id)).count, 106)
        XCTAssertEqual(queue.openAnswers, 3, "the next mode begins with all words")
        XCTAssertFalse(queue.hasNextMode)
    }

    func testTheSameWordIsNotAskedTwiceInARowWhereTheModesChange() {
        let pool = PracticePool(words: words(3))
        for seed in 1...60 {
            var generator = SeededGenerator(seed: UInt64(seed))
            var queue = PracticeQueue(plan(pool, [.letters, .mixedLetters, .typing], 3, seed: UInt64(seed)))
            // The first word is missed once in every mode and comes back at its end.
            var last: PracticeQuestion?
            var asked = Set<String>()
            while let question = queue.current {
                if let last, last.mode != question.mode { XCTAssertNotEqual(last.wordIDs, question.wordIDs, "seed \(seed)") }
                let isFirst = !asked.contains { $0.hasSuffix(question.mode.rawValue) }
                if question.repeatNumber == 0 { asked.insert("\(question.wordIDs[0]) \(question.mode.rawValue)") }
                last = question
                queue.advance(wrong: isFirst ? Set(question.wordIDs) : [], using: &generator)
            }
            XCTAssertEqual(asked.count, 9)
            XCTAssertEqual(queue.questions.count, 12)
        }
    }

    func testARoundOfPairsDoesNotComeBack() {
        let pool = PracticePool(words: words(3))
        var generator = SeededGenerator(seed: 5)
        var queue = PracticeQueue(plan(pool, [.pairs], 3))
        queue.advance(wrong: Set(pool.words.map(\.id)), using: &generator)
        XCTAssertNil(queue.current, "every word stayed until its pair was found")
    }

    func testAModeIsSkippedWithItsRepeats() {
        let pool = PracticePool(words: words(6))
        var generator = SeededGenerator(seed: 5)
        var queue = PracticeQueue(plan(pool, [.quiz, .letters, .typing], 4))
        XCTAssertTrue(queue.hasNextMode)
        queue.advance(wrong: Set(queue.questions[0].wordIDs), using: &generator)
        XCTAssertEqual(queue.openAnswers, 11)
        queue.skipMode()
        XCTAssertEqual(queue.current?.mode, .letters)
        XCTAssertEqual(queue.openAnswers, 8)
        queue.skipMode()
        XCTAssertEqual(queue.current?.mode, .typing)
        XCTAssertFalse(queue.hasNextMode)
        queue.skipMode()
        XCTAssertNil(queue.current)
    }

    func testADeletedWordIsSkipped() {
        let pool = PracticePool(words: words(6))
        var queue = PracticeQueue(plan(pool, [.pairs, .typing], 6))
        let gone = queue.questions[0].wordIDs[0]
        queue.remove(gone)
        XCTAssertEqual(queue.questions.flatMap(\.wordIDs).count, 10)
        XCTAssertFalse(queue.questions.flatMap(\.wordIDs).contains(gone))
    }
}

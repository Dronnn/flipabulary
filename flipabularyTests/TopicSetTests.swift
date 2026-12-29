import XCTest
@testable import flipabulary

/// Words by topic: the answer of the service, the rules for asking, the way into the library.
@MainActor
final class TopicSetTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "TopicSetTests"
    private let store = PreviewTopicStore()
    private let service = PreviewTopicSetService()
    private let parent = PreviewParent()

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() async throws { defaults.removePersistentDomain(forName: suite) }

    private func sets(open: Bool = true) -> TopicSets {
        // Somebody who already uses it: the App Store has told the country.
        if open { defaults.set(true, forKey: "flipabulary.sets.offered.v1") }
        let sets = TopicSets(store: store, service: service, parent: parent, defaults: defaults)
        if open {
            sets.answer(.adult)
            sets.agree()
            sets.request.topic = "holiday"
            sets.request.learned = TopicLanguage(code: "en")
            sets.request.translation = TopicLanguage(code: "ru")
        }
        return sets
    }

    private func failure(_ work: () async throws -> Void) async -> TopicSetError? {
        do { try await work() } catch { return error as? TopicSetError }
        return nil
    }

    private func wait(_ what: String, until isTrue: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(10)
        while !isTrue() {
            guard ContinuousClock.now < end else { return XCTFail(what) }
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    // MARK: The answer

    func testLinesThatCannotBeSavedAndDoublesAreDropped() {
        let long = String(repeating: "a", count: 201)
        let lines = ["tip", " Tip ", "", long, "bill"].map { TopicSetLine(word: $0, translation: "x") }
            + [TopicSetLine(word: "map", translation: " ")]
        let set = TopicSet(request: TopicSetRequest(), title: "  ", lines: lines)
        XCTAssertEqual(set.items.map(\.line.word), ["tip", "bill"])
        let many = (0..<30).map { TopicSetLine(word: "word \($0)", translation: "x") }
        XCTAssertEqual(TopicSet(request: TopicSetRequest(), title: "T", lines: many).items.count, 20)
    }

    func testSavedWordsAreNotTickedAndAnotherMeaningIsTold() {
        var set = TopicSet(request: TopicSetRequest(), title: "T", lines: [
            TopicSetLine(word: "Tip", translation: "чаевые"), TopicSetLine(word: "bill", translation: "счёт"),
            TopicSetLine(word: "map", translation: "карта")
        ])
        let library = [CardDraft.Pair("tip", "Чаевые"), CardDraft.Pair("bill", "законопроект")]
        set.compare(with: library)
        XCTAssertEqual(set.items.map(\.state), [.saved, .otherMeaning, .new])
        XCTAssertEqual(set.items.map(\.isChosen), [false, true, true])
        // The learner ticks it all the same; looking again must not take the tick away.
        set.items[0].isChosen = true
        set.compare(with: library)
        XCTAssertTrue(set.items[0].isChosen)
        set.compare(with: [])
        XCTAssertEqual(set.savedCount, 0)
    }

    func testAnyLanguage() {
        let english = Locale(identifier: "en")
        let all = TopicLanguage.all(in: english)
        XCTAssertGreaterThan(all.count, 100)
        for name in ["English", "Icelandic", "Ukrainian", "Chinese, Simplified"] {
            XCTAssertTrue(all.contains { $0.name(in: english) == name }, name)
        }
        XCTAssertEqual(TopicLanguage(code: "de").name(in: Locale(identifier: "ru")), "Немецкий")
        XCTAssertEqual(TopicLanguage(typed: "  dothraki ")?.englishName, "Dothraki")
        XCTAssertNil(TopicLanguage(typed: "  "))
    }

    func testWhatKeepsARequestFromBeingSent() {
        var request = TopicSetRequest()
        XCTAssertEqual(request.problem, .noTopic)
        request.topic = String(repeating: "a", count: 201)
        XCTAssertEqual(request.problem, .tooLong)
        request.topic = "food"
        XCTAssertEqual(request.problem, .noLanguage)
        request.learned = TopicLanguage(code: "en")
        request.translation = TopicLanguage(code: "en")
        XCTAssertEqual(request.problem, .sameLanguage)
        request.translation = TopicLanguage(code: "ru")
        XCTAssertNil(request.problem)
    }

    // MARK: Who may ask

    func testAgeAndConsent() {
        let sets = sets(open: false)
        XCTAssertEqual(sets.gate, .age)
        sets.answer(.child)
        sets.agree()
        XCTAssertEqual(sets.gate, .tooYoung, "no consent opens it for a child")
        sets.withdrawConsent()
        sets.answer(.teen)
        sets.agree()
        XCTAssertEqual(sets.gate, .parent, "a teen cannot agree alone")
        sets.withdrawConsent()
        sets.answer(.adult)
        XCTAssertEqual(sets.gate, .consent)
        sets.agree()
        XCTAssertEqual(self.sets(open: false).gate, .open, "kept after a restart")
        sets.withdrawConsent()
        XCTAssertEqual(self.sets(open: false).gate, .age)
    }

    func testTheParentAnswersLaterOrInPerson() async {
        let sets = sets(open: false)
        sets.answer(.teen)
        parent.result = .impossible
        var answer = await sets.askParent(inPerson: false)
        XCTAssertEqual(answer, .impossible)
        XCTAssertFalse(sets.asksParent)
        parent.result = .sent
        answer = await sets.askParent(inPerson: false)
        XCTAssertEqual(answer, .sent)
        XCTAssertTrue(sets.asksParent)
        XCTAssertEqual(sets.gate, .parent)
        parent.answer(true)
        XCTAssertEqual(sets.gate, .open)
        XCTAssertFalse(sets.asksParent)
        parent.answer(false)
        XCTAssertEqual(sets.gate, .parent, "taken back")
        parent.result = .approved
        _ = await sets.askParent(inPerson: true)
        XCTAssertEqual(sets.gate, .open)
    }

    func testTheAgeOfTheSystemCountsMore() {
        let sets = sets()
        XCTAssertEqual(sets.gate, .open)
        sets.systemTold(from: nil, to: nil)
        XCTAssertEqual(sets.gate, .open, "nothing was shared")
        sets.systemTold(from: 13, to: 15)
        XCTAssertEqual(sets.gate, .parent)
        sets.systemTold(from: nil, to: 12)
        XCTAssertEqual(sets.gate, .tooYoung)
        sets.withdrawConsent()
        sets.answer(.adult)
        XCTAssertEqual(self.sets(open: false).gate, .tooYoung, "another answer does not help")
        sets.systemTold(from: 18, to: nil)
        XCTAssertEqual(sets.gate, .consent)
    }

    func testNothingIsSentWithoutConsent() async {
        let sets = sets()
        sets.withdrawConsent()
        let error = await failure { try await sets.make { [] } }
        XCTAssertEqual(error, .unavailable)
        await sets.readLeft()
        XCTAssertTrue(service.asked.isEmpty)
        XCTAssertEqual(service.leftCalls, 0)
        XCTAssertNil(sets.left)
    }

    func testAConsentTakenBackWhileTheAppStoreIsAskedStopsTheQuestion() async {
        let sets = sets()
        store.onProof = { sets.withdrawConsent() }
        let error = await failure { try await sets.make { [] } }
        XCTAssertEqual(error, .unavailable)
        XCTAssertTrue(service.asked.isEmpty)
        XCTAssertFalse(service.maySend(), "asked once more right before it is sent")
    }

    func testTheServiceAsksAgainBeforeWordsLeaveThePhone() async {
        var isAllowed = true
        let remote = RemoteTopicSetService(address: URL(string: "http://127.0.0.1:9/")!) {
            isAllowed = false
            return "proof"
        }
        remote.maySend = { isAllowed }
        var request = TopicSetRequest()
        request.topic = "sea"
        let error = await failure { _ = try await remote.make(request, known: [], subscription: nil) }
        XCTAssertEqual(error, .unavailable, "not offline: nothing was sent")
    }

    func testNotOfferedWhereTheModelIsNotAndWhileTheCountryIsUnknown() async {
        for (country, isOffered) in [(nil, false), ("CHN", false), ("DEU", true), ("RUS", false), ("BLR", false), ("HKG", false)] as [(String?, Bool)] {
            store.country = country
            let sets = sets(open: false)
            await sets.refresh()
            XCTAssertEqual(sets.isOffered, isOffered, country ?? "unknown")
        }
        store.country = "DEU"
        await sets(open: false).refresh()
        store.country = nil
        XCTAssertTrue(sets(open: false).isOffered, "remembered without internet")
    }

    // MARK: Free and paid

    /// On a day when the service has nothing more to give nobody pays.
    func testNobodyPaysWhileTheServiceIsUsedUp() async throws {
        let sets = sets()
        service.isBusy = true
        let error = await failure { _ = try await sets.purchase() }
        XCTAssertEqual(error, .unavailable)
        XCTAssertFalse(store.isOwned)
        service.isBusy = false
        let outcome = try await sets.purchase()
        XCTAssertEqual(outcome, .bought)
    }

    func testAccentsMakeTwoWords() {
        let lines = ["ano", "año", "Año"].map { TopicSetLine(word: $0, translation: "x") }
        XCTAssertEqual(TopicSet(request: TopicSetRequest(), title: "T", lines: lines).items.map(\.line.word), ["ano", "año"])
    }

    func testThreeFreeSetsThenTheSubscription() async throws {
        let sets = sets()
        for left in [2, 1, 0] {
            try await sets.make { [] }
            XCTAssertEqual(sets.left, left)
        }
        XCTAssertTrue(sets.isUsedUp)
        let error = await failure { try await sets.make { [] } }
        XCTAssertEqual(error, .freeSetsOver)
        let outcome = try await sets.purchase()
        XCTAssertEqual(outcome, .bought)
        XCTAssertTrue(sets.isSubscribed)
        XCTAssertFalse(sets.isUsedUp, "the free number does not count any more")
        try await sets.make { [] }
        XCTAssertEqual(sets.left, 99)
    }

    func testALostAnswerIsFetchedAgainWithoutBeingCounted() async throws {
        let sets = sets()
        let number = sets.request.id
        service.error = .offline
        let error = await failure { try await sets.make { [] } }
        XCTAssertEqual(error, .offline)
        XCTAssertEqual(sets.request.id, number)
        XCTAssertEqual(self.sets(open: false).request, sets.request, "what was typed outlives a restart")
        service.error = nil
        try await sets.make { [] }
        XCTAssertNotEqual(sets.request.id, number, "the next set is another one")
        XCTAssertEqual(service.used, 1)
    }

    /// The last free set is made and counted, but the answer gets lost: it is fetched, not sold again.
    func testTheLastSetLostOnTheWayIsNotSoldAgain() async throws {
        service.used = TopicSets.freeSets - 1
        service.losesAnswer = true
        let sets = sets()
        let error = await failure { try await sets.make { [] } }
        XCTAssertEqual(error, .offline)
        await sets.readLeft()
        XCTAssertEqual(sets.left, 0)
        XCTAssertFalse(sets.isUsedUp)

        // Also after a restart.
        service.losesAnswer = false
        let restarted = TopicSets(store: store, service: service, parent: parent, defaults: defaults)
        XCTAssertFalse(restarted.isUsedUp)
        try await restarted.make { [] }
        XCTAssertNotNil(restarted.unsaved)
        XCTAssertEqual(service.used, TopicSets.freeSets)
        XCTAssertTrue(restarted.isUsedUp)
    }

    /// Opened again from a stack of other languages: the question stays, or its set would be lost.
    func testALostSetIsNotForgottenInAnotherStack() async throws {
        service.losesAnswer = true
        let sets = sets()
        _ = await failure { try await sets.make { [] } }
        let asked = sets.request
        sets.prepareRequest(wordLanguage: "de", translationLanguage: "fr", interface: "en", place: .open(UUID()))
        XCTAssertEqual(sets.request, asked)
        service.losesAnswer = false
        try await sets.make { [] }
        XCTAssertEqual(service.used, 1)
        sets.prepareRequest(wordLanguage: "de", translationLanguage: "fr", interface: "en")
        XCTAssertEqual(sets.request.learned, TopicLanguage(code: "de"))
    }

    func testTheStackItWasOpenedFromGetsTheWords() async throws {
        let sets = sets(), stack = UUID()
        sets.prepareRequest(wordLanguage: "en", translationLanguage: "ru", interface: "ru", place: .open(stack))
        try await sets.make { [] }
        XCTAssertEqual(sets.unsaved?.stackID, stack)
        sets.prepareRequest(wordLanguage: nil, translationLanguage: nil, interface: "ru")
        try await sets.make { [] }
        XCTAssertNil(sets.unsaved?.stackID)
    }

    /// The month may be a new one: only the service knows.
    func testASubscriberIsNeverStoppedByAnOldNumber() async throws {
        store.isOwned = true
        service.paid = TopicSets.setsAMonth
        let sets = sets()
        await sets.refresh()
        await sets.readLeft()
        XCTAssertEqual(sets.left, 0)
        XCTAssertFalse(sets.isUsedUp)
        let error = await failure { try await sets.make { [] } }
        XCTAssertEqual(error, .monthOver)
        service.paid = 0
        try await sets.make { [] }
        XCTAssertEqual(sets.left, 99)
    }

    func testNobodyPaysWhereTheServiceRefuses() async {
        service.error = .notOffered
        let sets = sets()
        let error = await failure { _ = try await sets.purchase() }
        XCTAssertEqual(error, .notOffered)
        XCTAssertFalse(store.isOwned)
        XCTAssertFalse(sets.isOffered)
    }

    func testNobodyPaysWithoutConsentOrAnAnswer() async {
        let closed = sets(open: false)
        closed.answer(.child)
        var error = await failure { _ = try await closed.purchase() }
        XCTAssertEqual(error, .unavailable)
        service.error = .offline
        let sets = sets()
        error = await failure { _ = try await sets.purchase() }
        XCTAssertEqual(error, .offline)
        XCTAssertFalse(store.isOwned)
        XCTAssertFalse(sets.isPurchasing)
    }

    func testALateYesDoesNotUndoTheWithdrawal() async {
        let sets = sets(open: false)
        sets.systemTold(from: 13, to: 17)
        _ = await sets.askParent(inPerson: false)
        sets.withdrawConsent()
        parent.answer(true)
        XCTAssertEqual(sets.gate, .parent)
        XCTAssertNil(sets.consent)
    }

    func testALostSetKeepsItsStackOverARestart() async throws {
        service.losesAnswer = true
        let stack = UUID(), before = sets()
        before.prepareRequest(wordLanguage: "en", translationLanguage: "ru", interface: "ru", place: .open(stack))
        _ = await failure { try await before.make { [] } }
        service.losesAnswer = false
        let sets = sets(open: false)
        sets.prepareRequest(wordLanguage: "de", translationLanguage: "fr", interface: "en", place: .open(UUID()))
        try await sets.make { [] }
        XCTAssertEqual(sets.unsaved?.stackID, stack)
        XCTAssertEqual(service.used, 1)
    }

    func testTwoWindowsMakeOneSet() async throws {
        service.holds = true
        let sets = sets()
        async let first: Void = sets.make { [] }
        try await wait("the first has asked") { !service.asked.isEmpty }
        let second = await failure { try await sets.make { [] } }
        XCTAssertEqual(second, .unavailable)
        service.holds = false
        try await first
        XCTAssertEqual(service.used, 1)
        XCTAssertFalse(sets.isMaking)
    }

    func testAnotherQuestionAfterALostLastSetNeedsThePurchase() async throws {
        service.used = TopicSets.freeSets - 1
        service.losesAnswer = true
        let sets = sets()
        _ = await failure { try await sets.make { [] } }
        await sets.readLeft()
        sets.request.topic = "kitchen"
        XCTAssertTrue(sets.isUsedUp)
    }

    /// It was counted already: another one is made only when the learner asks for it.
    func testASetNoLongerKeptByTheServiceIsNotMadeAnewByItself() async throws {
        let sets = sets()
        let old = sets.request.id
        service.forgotten = [old]
        let error = await failure { try await sets.make { [] } }
        XCTAssertEqual(error, .gone)
        XCTAssertNil(sets.unsaved)
        XCTAssertEqual(service.asked.count, 1)
        try await sets.make { [] }
        XCTAssertNotNil(sets.unsaved)
        XCTAssertEqual(service.asked.count, 2)
        XCTAssertNotEqual(service.asked.last?.id, old)
    }

    /// The set of the first question may be ready: another topic of a stack must not push it away.
    func testMoreWordsDoNotReplaceALostSet() async throws {
        let sets = sets(), stackID = UUID()
        var fishing = sets.request
        fishing.topic = "fishing"
        sets.remember(fishing, for: stackID)
        service.losesAnswer = true
        _ = await failure { try await sets.make { [] } }
        let lost = sets.request.id
        sets.prepareMore(for: stackID)
        XCTAssertEqual(sets.request.id, lost)
        XCTAssertEqual(sets.request.topic, "holiday")
        service.losesAnswer = false
        try await sets.make { [] }
        XCTAssertEqual(service.used, 1)
        sets.prepareMore(for: stackID)
        XCTAssertEqual(sets.request.topic, "fishing")
    }

    /// A stack that waits stays readable, but nothing goes out and nothing is sold.
    func testNothingIsAskedOrSoldInAClosedCountry() async throws {
        store.country = "RUS"
        let sets = sets()
        await sets.refresh()
        let made = await failure { try await sets.make { [] } }
        let bought = await failure { _ = try await sets.purchase() }
        XCTAssertEqual(made, .notOffered)
        XCTAssertEqual(bought, .notOffered)
        XCTAssertTrue(service.asked.isEmpty)
        XCTAssertFalse(store.isOwned)
    }

    func testGivingUpTellsTheService() async throws {
        service.holds = true
        let sets = sets()
        let id = sets.request.id
        let work = Task { try await sets.make { [] } }
        try await wait("asked") { !service.asked.isEmpty }
        work.cancel()
        _ = await work.result
        try await wait("told") { !service.dropped.isEmpty }
        XCTAssertEqual(service.dropped, [id])
        XCTAssertNil(sets.unsaved)
    }

    func testAnotherQuestionHasAnotherNumber() {
        let sets = sets()
        let number = sets.request.id
        sets.request.topic = "food"
        XCTAssertNotEqual(sets.request.id, number)
        let next = sets.request.id
        sets.request.topic = "food"
        XCTAssertEqual(sets.request.id, next)
    }

    func testTheUnsavedSetOutlivesARestart() async throws {
        let sets = sets()
        try await sets.make { [CardDraft.Pair("tip", "чаевые")] }
        let set = try XCTUnwrap(sets.unsaved)
        XCTAssertEqual(set.items.count, 20)
        XCTAssertEqual(set.chosen.count, 19)
        XCTAssertEqual(self.sets(open: false).unsaved, set)
        sets.unsaved = nil
        XCTAssertNil(self.sets(open: false).unsaved)
    }

    func testAnEmptyAnswerIsNotASet() async {
        let sets = sets()
        service.lines = [TopicSetLine(word: "", translation: "")]
        let error = await failure { try await sets.make { [] } }
        XCTAssertEqual(error, .notUnderstood)
        XCTAssertNil(sets.unsaved)
    }

    // MARK: The library

    func testSavingMakesAStackWithItsLanguages() throws {
        let harness = try TestHarness()
        defer { harness.finish() }
        harness.makeStack(name: "On holiday", isDefault: true)
        try harness.save()
        var request = TopicSetRequest()
        request.learned = TopicLanguage(code: "en")
        request.translation = TopicLanguage(code: "ru")
        var set = TopicSet(request: request, title: "On holiday", lines: PreviewTopicSetService.sample(.words))
        set.items[3].isChosen = false
        let saved = try harness.library.save(set).get()
        XCTAssertEqual(saved.stackName, "On holiday 2", "never into a stack that only has the same name")
        XCTAssertEqual(saved.count, 19)
        XCTAssertEqual(saved.today, 10)
        let stack = try XCTUnwrap(harness.library.stack(id: saved.stackID))
        XCTAssertEqual([stack.wordLanguageCode, stack.translationLanguageCode], ["en", "ru"])
        XCTAssertFalse(stack.cards.contains { $0.word == "receipt" })
        XCTAssertEqual(stack.cards.first { $0.word == "tip" }?.sourceExample, "We left a tip for the waiter.")
        XCTAssertTrue(stack.cards.allSatisfy { $0.snapshot.lifecycle == .new })

        // Into the same stack again: today's new words are the same ten, not ten more.
        var more = TopicSet(request: request, title: "More", lines: (0..<5).map { TopicSetLine(word: "more \($0)", translation: "x") })
        more.stackID = stack.id
        XCTAssertEqual(try harness.library.save(more).get().today, 10)
    }

    func testMoreWordsAskForTheSameTopicWithoutTheKnownWords() async throws {
        let sets = sets(), stack = UUID()
        sets.request.level = .hard
        sets.remember(sets.request, for: stack)
        sets.request.topic = "something else"
        sets.request.level = .easy
        XCTAssertNil(sets.topic(of: UUID()))
        sets.prepareMore(for: stack)
        XCTAssertEqual(sets.request.topic, "holiday")
        XCTAssertEqual(sets.request.level, .hard)
        try await sets.make(known: ["luggage"]) { [] }
        XCTAssertEqual(service.known, ["luggage"])
        XCTAssertEqual(sets.unsaved?.stackID, stack)
        XCTAssertEqual(sets.unsaved?.isPlaceFixed, true)
        let restarted = TopicSets(store: store, service: service, parent: parent, defaults: defaults)
        XCTAssertEqual(restarted.topic(of: stack)?.topic, "holiday")
        XCTAssertEqual(restarted.place, .sameStack(stack))
    }

    func testANewStackStaysNewAlsoAfterALostAnswer() async throws {
        let sets = sets()
        sets.prepareRequest(wordLanguage: nil, translationLanguage: nil, interface: "ru", place: .open(UUID()))
        service.losesAnswer = true
        _ = await failure { try await sets.make { [] } }
        service.losesAnswer = false
        sets.prepareRequest(wordLanguage: nil, translationLanguage: nil, interface: "ru", place: .newStack)
        try await sets.make { [] }
        XCTAssertNil(sets.unsaved?.stackID)
        XCTAssertEqual(sets.unsaved?.isPlaceFixed, true)
        XCTAssertEqual(service.used, 1, "the lost set came, not a second one")
    }

    func testSavingIntoAStackLeavesItsWordsAlone() throws {
        let harness = try TestHarness()
        defer { harness.finish() }
        let stack = harness.makeStack(name: "Mine", isDefault: true)
        harness.makeCard(word: "tip", translation: "чаевые", stack: stack, lifecycle: .learning, repeatCount: 3)
        try harness.save()
        var set = TopicSet(request: TopicSetRequest(), title: "T", lines: [
            TopicSetLine(word: "Tip", translation: "чаевые"), TopicSetLine(word: "map", translation: "карта")
        ])
        set.stackID = stack.id
        XCTAssertEqual(try harness.library.save(set).get().count, 1)
        XCTAssertEqual(stack.cards.count, 2)
        XCTAssertEqual(stack.cards.first { $0.word == "tip" }?.snapshot.repeatCount, 3)
        guard case .failure(.storage) = harness.library.save(set) else { return XCTFail("nothing was left to save") }
        XCTAssertEqual(harness.library.stacks().count, 1)
        set.stackID = UUID()
        guard case .failure(.missingStack) = harness.library.save(set) else { return XCTFail("the stack is gone") }
    }

    func testNothingChosenLeavesNoEmptyStack() throws {
        let harness = try TestHarness()
        defer { harness.finish() }
        harness.makeStack(name: "Mine", isDefault: true)
        try harness.save()
        var set = TopicSet(request: TopicSetRequest(), title: "T", lines: [TopicSetLine(word: "map", translation: "карта")])
        set.items[0].isChosen = false
        guard case .failure = harness.library.save(set) else { return XCTFail("saved nothing") }
        XCTAssertEqual(harness.library.stacks().map(\.name), ["Mine"])
    }

    // MARK: The connection

    /// Giving up has to name the same question to the service, or the set is counted.
    func testTheQuestionAndGivingUpAsTheyAreSent() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RecordingProtocol.self]
        RecordingProtocol.bodies = [:]
        let remote = RemoteTopicSetService(
            address: URL(string: "https://sets.invalid/v1/")!, session: URLSession(configuration: configuration), appProof: { "app" }
        )
        let request = sets().request
        let left = try await remote.left(subscription: nil)
        XCTAssertEqual(left, TopicBalance(left: 2, cardsLeft: 7))
        _ = try? await remote.make(request, known: [], subscription: "paid")
        await remote.drop(request.id, subscription: "paid")
        let bodies = RecordingProtocol.bodies
        XCTAssertEqual(Set(bodies.keys), ["/v1/left", "/v1/set", "/v1/drop"])
        XCTAssertEqual(bodies["/v1/left"], ["app": "app"], "nothing about the learner")
        XCTAssertEqual(bodies["/v1/set"], [
            "id": request.id.uuidString, "kind": "words", "topic": "holiday", "learned": "English", "translation": "Russian",
            "level": request.level.rawValue, "app": "app", "subscription": "paid"
        ])
        XCTAssertEqual(bodies["/v1/drop"], ["id": request.id.uuidString, "app": "app", "subscription": "paid"])
    }

    func testReasonsOfTheService() {
        XCTAssertEqual(RemoteTopicSetService.error(for: "not_understood"), .notUnderstood)
        XCTAssertEqual(RemoteTopicSetService.error(for: "free_over"), .freeSetsOver)
        XCTAssertEqual(RemoteTopicSetService.error(for: "month_over"), .monthOver)
        XCTAssertEqual(RemoteTopicSetService.error(for: "not_offered"), .notOffered)
        XCTAssertEqual(RemoteTopicSetService.error(for: "gone"), .gone)
        XCTAssertEqual(RemoteTopicSetService.error(for: "anything"), .unavailable)
        XCTAssertEqual(RemoteTopicSetService.error(for: nil), .unavailable)
    }
}

/// Keeps what was sent and answers that two sets and seven cards are left.
private final class RecordingProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var bodies: [String: [String: String]] = [:]

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, let stream = request.httpBodyStream else { return }
        var data = Data(), buffer = [UInt8](repeating: 0, count: 4_096)
        stream.open()
        while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { data.append(buffer, count: count) }
        stream.close()
        Self.bodies[url.path()] = try? JSONDecoder().decode([String: String].self, from: data)
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"left":2,"cardsLeft":7}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

import XCTest
import SwiftData
@testable import flipabulary

@MainActor
final class AnswerHistoryTests: XCTestCase {
    private var harness: TestHarness!

    override func setUp() async throws {
        harness = try TestHarness()
    }

    override func tearDown() async throws {
        harness.finish()
        harness = nil
    }

    private func event(
        id: UUID = UUID(),
        card: VocabularyCard,
        grade: ReviewGrade = .good,
        at date: Date,
        front: Double = 1,
        back: Double = 2
    ) {
        let event = ReviewEvent(
            id: id,
            presentationID: UUID(),
            sessionID: UUID(),
            cardID: card.id,
            grade: grade,
            timestamp: date,
            beforeRepeatCount: 0,
            afterRepeatCount: 1,
            beforeLifecycle: .learning,
            afterLifecycle: .learning,
            rulesVersion: 1,
            card: card,
            frontSeconds: front,
            backSeconds: back
        )
        harness.context.insert(event)
    }

    func testAnswerHistoryLoadsInPortionsNewestFirstWithStableTieBreak() async throws {
        let stack = harness.makeStack()
        let card = harness.makeCard(word: "history", stack: stack)
        let other = harness.makeCard(word: "other", stack: stack)
        let now = harness.clock.now
        var inserted: [ReviewEvent] = []
        for index in 0..<250 {
            let timestamp = now.addingTimeInterval(-Double(index / 2))
            let grade: ReviewGrade = index.isMultiple(of: 3) ? .again : .good
            let event = ReviewEvent(
                id: UUID(),
                presentationID: UUID(),
                sessionID: UUID(),
                cardID: card.id,
                grade: grade,
                timestamp: timestamp,
                beforeRepeatCount: 0,
                afterRepeatCount: 1,
                beforeLifecycle: .learning,
                afterLifecycle: .learning,
                rulesVersion: 1,
                card: card,
                frontSeconds: Double(index),
                backSeconds: 0.5
            )
            harness.context.insert(event)
            inserted.append(event)
        }
        event(card: other, at: now)
        event(card: other, at: now.addingTimeInterval(-1))
        try harness.save()

        let expected = inserted.sorted { lhs, rhs in
            if lhs.timestamp != rhs.timestamp { return lhs.timestamp > rhs.timestamp }
            return lhs.id < rhs.id
        }

        let first = await harness.library.answerHistory(cardID: card.id, offset: 0, limit: 100)
        let second = await harness.library.answerHistory(cardID: card.id, offset: 100, limit: 100)
        let third = await harness.library.answerHistory(cardID: card.id, offset: 200, limit: 100)
        let fourth = await harness.library.answerHistory(cardID: card.id, offset: 300, limit: 100)

        XCTAssertEqual(first.count, 100)
        XCTAssertEqual(second.count, 100)
        XCTAssertEqual(third.count, 50)
        XCTAssertTrue(fourth.isEmpty)

        let loaded = first + second + third
        XCTAssertEqual(loaded.map(\.id), expected.map(\.id))
        XCTAssertEqual(loaded.map(\.date), expected.map(\.timestamp))
        XCTAssertEqual(loaded.map(\.grade), expected.map(\.grade))
        XCTAssertEqual(loaded.first?.frontSeconds ?? 0, Double(expected.first?.frontSeconds ?? 0), accuracy: 0.001)
        XCTAssertEqual(loaded.first?.backSeconds ?? 0, 0.5, accuracy: 0.001)
        XCTAssertEqual(Set(loaded.map(\.id)).count, 250)
        XCTAssertFalse(loaded.contains { $0.id == inserted.first!.id && $0.frontSeconds != Double(inserted.first!.frontSeconds ?? 0) })
    }

    func testAnswerHistoryGroupsByCalendarDayAcrossMidnightAndInAnotherTimeZone() {
        let utc = testCalendar(timeZone: "UTC")
        let newYork = testCalendar(timeZone: "America/New_York")
        let beforeMidnight = testDate("2026-11-06T23:59:59Z")
        let midnight = testDate("2026-11-07T00:00:00Z")
        let later = testDate("2026-11-07T00:30:00Z")
        let items = [later, midnight, beforeMidnight].map {
            WordReviewHistoryItem(id: UUID(), date: $0, grade: .good, frontSeconds: 1, backSeconds: 1)
        }

        let utcGroups = AnswerHistoryGrouping.groups(for: items, calendar: utc)
        XCTAssertEqual(utcGroups.map(\.dayKey), ["2026-11-07", "2026-11-06"])
        XCTAssertEqual(utcGroups[0].items.count, 2)
        XCTAssertEqual(utcGroups[1].items.count, 1)
        XCTAssertEqual(utcGroups[0].items.map(\.date), [later, midnight])

        let localLater = testDate("2026-11-07T03:00:00Z")
        let localMidnight = testDate("2026-11-07T05:00:00Z")
        let zonedItems = [localMidnight, localLater].map {
            WordReviewHistoryItem(id: UUID(), date: $0, grade: .again, frontSeconds: 1, backSeconds: 1)
        }
        let utcZoned = AnswerHistoryGrouping.groups(for: zonedItems, calendar: utc)
        XCTAssertEqual(utcZoned.map(\.dayKey), ["2026-11-07"])

        let newYorkGroups = AnswerHistoryGrouping.groups(for: zonedItems, calendar: newYork)
        XCTAssertEqual(newYorkGroups.map(\.dayKey), ["2026-11-07", "2026-11-06"])
        XCTAssertEqual(newYorkGroups[1].items.map(\.date), [localLater])
    }

    func testAnswerHistoryDayTitlesUseTodayYesterdayAndTheAppLanguageDate() {
        let saved = L10n.language
        defer { L10n.language = saved }
        L10n.language = .english
        let utc = testCalendar(timeZone: "UTC")
        let now = testDate("2026-11-07T10:00:00Z")

        XCTAssertEqual(AnswerHistoryGrouping.title(for: utc.startOfDay(for: now), now: now, calendar: utc), "Today")
        XCTAssertEqual(
            AnswerHistoryGrouping.title(for: utc.startOfDay(for: testDate("2026-11-06T10:00:00Z")), now: now, calendar: utc),
            "Yesterday"
        )
        let older = testDate("2026-11-05T10:00:00Z")
        XCTAssertEqual(AnswerHistoryGrouping.title(for: utc.startOfDay(for: older), now: now, calendar: utc), L10n.day(older))
        XCTAssertNotEqual(AnswerHistoryGrouping.title(for: utc.startOfDay(for: older), now: now, calendar: utc), "Today")
    }

    func testAnswerHistoryTotalsUseThePluralFormOfEachLanguage() {
        func text(_ language: AppLanguage, _ total: Int, _ good: Int, _ again: Int) -> String {
            String(
                format: L10n.string("%lld answers · Good %lld · Again %lld", language: language),
                locale: language.locale,
                arguments: [total, good, again]
            )
        }
        XCTAssertEqual(text(.english, 1, 1, 0), "1 answer · Good 1 · Again 0")
        XCTAssertEqual(text(.english, 5, 3, 2), "5 answers · Good 3 · Again 2")
        XCTAssertEqual(text(.german, 1, 1, 0), "1 Antwort · Gut 1 · Nochmal 0")
        XCTAssertEqual(text(.german, 5, 3, 2), "5 Antworten · Gut 3 · Nochmal 2")
        XCTAssertEqual(text(.russian, 1, 1, 0), "1 ответ · Хорошо 1 · Заново 0")
        XCTAssertEqual(text(.russian, 2, 1, 1), "2 ответа · Хорошо 1 · Заново 1")
        XCTAssertEqual(text(.russian, 5, 3, 2), "5 ответов · Хорошо 3 · Заново 2")
        XCTAssertEqual(text(.russian, 21, 1, 0), "21 ответ · Хорошо 1 · Заново 0")
        XCTAssertEqual(text(.polish, 1, 1, 0), "1 odpowiedź · Dobrze 1 · Jeszcze raz 0")
        XCTAssertEqual(text(.polish, 2, 1, 1), "2 odpowiedzi · Dobrze 1 · Jeszcze raz 1")
        XCTAssertEqual(text(.spanish, 5, 3, 2), "5 respuestas · Bien 3 · Otra vez 2")
    }
}

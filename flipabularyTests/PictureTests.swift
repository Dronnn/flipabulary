import SwiftData
import SwiftUI
import WidgetKit
import XCTest
@testable import flipabulary

/// How the screens and widgets look, compared with approved pictures. See `Picture`.
@MainActor
final class PictureTests: XCTestCase {
    private var demo: Demo?
    private var language: AppLanguage?
    private var zone: String?
    private var isAnimated = true
    private var isPrepared = false

    override func setUp() async throws {
        try Picture.skipOnOtherSystems()
        language = L10n.language
        zone = ProcessInfo.processInfo.environment["TZ"]
        isAnimated = UIView.areAnimationsEnabled
        L10n.language = .english
        Self.setZone("UTC")
        UIView.setAnimationsEnabled(false)
        isPrepared = true
        XCTAssertEqual(Demo.now.formatted(Date.FormatStyle(time: .shortened).locale(Locale(identifier: "en_GB"))), "10:00")
    }

    override func tearDown() async throws {
        demo?.finish()
        demo = nil
        guard isPrepared else { return }
        L10n.language = language
        Self.setZone(zone)
        UIView.setAnimationsEnabled(isAnimated)
    }

    /// Texts made outside of views, like the time of the next reminder, follow the zone of the process.
    private static func setZone(_ name: String?) {
        if let name { setenv("TZ", name, 1) } else { unsetenv("TZ") }
        NSTimeZone.resetSystemTimeZone()
    }

    // MARK: Screens

    func testWords() async throws {
        try await checkScreen("words", isRoot: true) { _ in WordsView() }
        try await checkScreen("words-dark", isDark: true, isRoot: true) { _ in WordsView() }
        try await checkScreen("words-largest", text: .accessibilityExtraExtraExtraLarge, isRoot: true) { _ in WordsView() }
        try await checkScreen("words-german", .german, isRoot: true) { _ in WordsView() }
        try await checkScreen("words-empty", isEmpty: true, isRoot: true) { _ in WordsView() }
    }

    func testReviewQuestion() async throws {
        try await checkCover("review-front") { ReviewView(sessionID: try $0.review(), onClose: {}) }
    }

    func testReviewAnswer() async throws {
        try await checkCover("review-back") { ReviewView(sessionID: try $0.review(showsBack: true), onClose: {}) }
        try await checkCover("review-back-dark", isDark: true) { ReviewView(sessionID: try $0.review(showsBack: true), onClose: {}) }
        try await checkCover("review-back-largest", text: .accessibilityExtraExtraExtraLarge) {
            ReviewView(sessionID: try $0.review(showsBack: true), onClose: {})
        }
        try await checkCover("review-back-long-word", .german, text: .accessibilityExtraExtraExtraLarge) {
            ReviewView(sessionID: try $0.review(showsBack: true, translation: "Geschwindigkeitsbegrenzung"), onClose: {})
        }
        try await checkCover("review-back-german", .german) { ReviewView(sessionID: try $0.review(showsBack: true), onClose: {}) }
    }

    func testReviewSummary() async throws {
        try await checkCover("review-summary") { ReviewView(sessionID: try $0.finishedReview(), onClose: {}) }
    }

    func testReviewThatIsGone() async throws {
        try await checkCover("review-gone") { _ in ReviewView(sessionID: UUID(), onClose: {}) }
        try await checkCover("review-word-gone") { ReviewView(sessionID: try $0.reviewOfDeletedWord(), onClose: {}) }
    }

    func testEditor() async throws {
        try await checkCover("editor") { CardEditorView(target: .edit($0.cards[0].id)) }
        try await checkCover("editor-dark", isDark: true) { CardEditorView(target: .edit($0.cards[0].id)) }
    }

    func testStackSettings() async throws {
        try await checkScreen("stack-settings") { StackSettingsView(stackID: $0.stack.id) }
        try await checkScreen("stack-settings-japanese", .japanese) { StackSettingsView(stackID: $0.stack.id) }
    }

    func testStatistics() async throws {
        try await checkScreen("statistics") { _ in StatisticsView(stackID: nil) }
        try await checkScreen("statistics-dark", isDark: true) { _ in StatisticsView(stackID: nil) }
    }

    func testCram() async throws {
        try await checkCover("cram-setup") { _ in PracticeView(launch: PracticeLaunch()) }
        try await checkCover("cram-setup-german", .german) { _ in PracticeView(launch: PracticeLaunch()) }
        try await checkCover("cram-quiz") { PracticeView(launch: try $0.practice(.quiz)) }
        try await checkCover("cram-quiz-largest", text: .accessibilityExtraExtraExtraLarge) { PracticeView(launch: try $0.practice(.quiz)) }
        try await checkCover("cram-letters") { PracticeView(launch: try $0.practice(.letters)) }
    }

    func testPurchase() async throws {
        try await checkCover("cram-purchase") { _ in PracticePurchaseView(onUnlocked: {}) }
    }

    func testLockScreenSettings() async throws {
        try await checkScreen("lock-screen") { _ in LockScreenView(page: .overview) }
        try await checkScreen("lock-screen-german", .german) { _ in LockScreenView(page: .overview) }
    }

    func testWidgetSettings() async throws {
        try await checkScreen("widget-settings") { _ in WidgetSettingsView() }
    }

    func testReminders() async throws {
        try await checkScreen("reminders") { _ in RemindersView() }
        try await checkScreen("reminders-german", .german) { _ in RemindersView() }
    }

    // MARK: Wide layouts

    func testWideWords() async throws {
        for (name, size) in Self.wideSizes {
            try await checkScreen("wide-words-\(name)", size: size, isRoot: true) { _ in WordsView() }
        }
    }

    func testWideReviewShowsTheQueueBesideTheCard() async throws {
        for (name, size) in Self.wideSizes {
            try await checkCover("wide-review-\(name)", size: size) { ReviewView(sessionID: try $0.review(showsBack: true), onClose: {}) }
        }
    }

    func testWideEditorShowsThePreviewBesideTheForm() async throws {
        for (name, size) in Self.wideSizes {
            try await checkCover("wide-editor-\(name)", size: size) { CardEditorView(target: .edit($0.cards[0].id)) }
        }
    }

    private static let wideSizes = [("pad", Picture.pad), ("duo", Picture.duo)]

    // MARK: Home Screen widgets

    func testSummaryWidget() async throws {
        let entry = try await entry()
        try await checkBoard("widget-summary") {
            ForEach([WidgetFamily.systemSmall, .systemMedium, .systemLarge], id: \.self) { family in
                Self.widget(family, inset: 16) { SummaryWidgetView(entry: entry, familyOverride: family) }
            }
        }
    }

    func testListWidget() async throws {
        for look in [WidgetLook.cards, .calm] {
            var entry = try await entry()
            entry.look = look
            try await checkBoard("widget-list-\(look.rawValue)") {
                ForEach([WidgetFamily.systemSmall, .systemMedium, .systemLarge], id: \.self) { family in
                    Self.widget(family) { ListWidgetView(entry: entry, familyOverride: family) }
                }
            }
        }
    }

    func testCardWidgetShowsTheWordOrTheTranslation() async throws {
        let card = try await snapshot().stacks[0].cards[0]
        func entry(_ look: WidgetLook, turns: Int) -> WidgetCardEntry {
            WidgetCardEntry(date: Demo.now, content: .card(card, turns: turns), source: .all, look: look, languageCode: "en")
        }
        for turns in [0, 1] {
            try await checkBoard("widget-card-\(turns == 0 ? "front" : "back")") {
                ForEach([WidgetLook.cards, .calm], id: \.self) { look in
                    ForEach([WidgetFamily.systemSmall, .systemMedium], id: \.self) { family in
                        Self.widget(family) { CardWidgetView(entry: entry(look, turns: turns), familyOverride: family) }
                    }
                }
            }
        }
    }

    func testCountdownWidget() async throws {
        func entry(_ content: WidgetCountdown) -> CountdownEntry {
            CountdownEntry(date: Demo.now, content: content, source: .all, languageCode: "en")
        }
        let running = entry(.running(from: Demo.now.addingTimeInterval(-3_600), to: Demo.now.addingTimeInterval(8_100)))
        try await checkBoard("widget-countdown") {
            ForEach([WidgetFamily.systemSmall, .systemMedium], id: \.self) { family in
                Self.widget(family, inset: 16) { CountdownWidgetView(entry: running, familyOverride: family) }
                Self.widget(family, inset: 16, background: AppColor.accentStrong) {
                    CountdownWidgetView(entry: entry(.due(6)), familyOverride: family)
                }
            }
        }
    }

    func testWidgetsWithoutWords() async throws {
        let empty = WidgetData.makeEntry(date: Demo.now, snapshot: .empty)
        func card(_ content: WidgetCardEntry.Content) -> WidgetCardEntry {
            WidgetCardEntry(date: Demo.now, content: content, source: .all, look: .cards, languageCode: "en")
        }
        func countdown(_ content: WidgetCountdown) -> CountdownEntry {
            CountdownEntry(date: Demo.now, content: content, source: .all, languageCode: "en")
        }
        try await checkBoard("widget-empty", modes: [false]) {
            HStack(spacing: 12) {
                Self.widget(.systemSmall, inset: 16) { SummaryWidgetView(entry: empty, familyOverride: .systemSmall) }
                Self.widget(.systemSmall) { ListWidgetView(entry: empty, familyOverride: .systemSmall) }
            }
            HStack(spacing: 12) {
                Self.widget(.systemSmall) { CardWidgetView(entry: card(.noWords), familyOverride: .systemSmall) }
                Self.widget(.systemSmall) { CardWidgetView(entry: card(.sourceDeleted), familyOverride: .systemSmall) }
            }
            HStack(spacing: 12) {
                Self.widget(.systemSmall, inset: 16) { CountdownWidgetView(entry: countdown(.nothing), familyOverride: .systemSmall) }
                Self.widget(.systemSmall, inset: 16) { CountdownWidgetView(entry: countdown(.sourceDeleted), familyOverride: .systemSmall) }
            }
        }
    }

    // MARK: Lock Screen

    func testLockScreenWidgets() async throws {
        let cards = try await snapshot().stacks[0].cards
        var two = LockWordSettings(), sound = LockWordSettings()
        two.count = 2
        sound.showsTranscription = true
        func rectangle(_ content: LockWordContent, _ settings: LockWordSettings = .init()) -> some View {
            LockWordRectangle(content: content, settings: settings, isExample: true).frame(width: 172, height: 76)
        }
        try await checkPicture("lock-widgets", size: CGSize(width: 388, height: 520)) {
            VStack(spacing: 12) {
                ForEach([LockWordContent.words([cards[0]]), .noWords, .sourceDeleted, .unavailable], id: \.self) { content in
                    LockWordLine(content: content, settings: .init()).font(AppFont.font(15, .semibold, upTo: 17))
                }
                HStack(spacing: 12) {
                    rectangle(.words([cards[0]]))
                    rectangle(.words([cards[0]]), sound)
                }
                HStack(spacing: 12) {
                    rectangle(.words([cards[1], cards[2]]), two)
                    rectangle(.noWords)
                }
                HStack(spacing: 12) {
                    rectangle(.sourceDeleted)
                    rectangle(.unavailable)
                }
                HStack(spacing: 12) {
                    ForEach([LockDueEntry.Content.due(4), .due(0), .noWords, .sourceDeleted], id: \.self) { content in
                        LockDueCircle(content: content, isExample: true).frame(width: 76, height: 76)
                    }
                }
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { LockScreenWallpaper() }
            .environment(\.locale, Locale(identifier: "en"))
        }
    }

    func testLiveWords() async throws {
        let snapshot = try await snapshot()
        func state(_ count: Int, _ color: LiveWordsColor, _ translation: LiveWordsTranslation) throws -> LiveWordsState {
            var settings = LiveWordsSettings()
            (settings.count, settings.color, settings.translation, settings.order) = (count, color, translation, .inOrder)
            settings.showsTranscription = true
            return try XCTUnwrap(LiveWordsState(
                snapshot: snapshot, settings: settings, after: nil, place: .init(), startsAt: Demo.now, now: Demo.now
            ))
        }
        let states = [
            try state(1, .cream, .byTap), try state(1, .mint, .shown), try state(4, .blue, .shown), try state(4, .lavender, .byTap)
        ]
        for isDark in [false, true] {
            try await checkPicture("live-words" + (isDark ? "-dark" : ""), size: CGSize(width: 388, height: 680), isDark: isDark) {
                VStack(spacing: 12) {
                    ForEach(states, id: \.self) { state in
                        let palette = LiveWordsPalette(state.color, isDark: isDark)
                        LiveWordsCard(state: state, palette: palette)
                            .frame(height: state.count == 1 ? 128 : 138)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .background(palette.background, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { LockScreenWallpaper() }
                .environment(\.locale, Locale(identifier: "en"))
            }
        }
    }

    // MARK: The comparison itself

    /// A comparison that lets faults through would make all the others worthless.
    func testComparisonFindsFaultsAndForgivesAntialiasing() async throws {
        func draw(_ text: String = "ephemeral", y: CGFloat = 0, color: Color = AppColor.accent, scale: CGFloat = 1) async throws -> UIImage {
            let window = try Picture.window(
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: text).font(AppFont.font(17, .semibold)).foregroundStyle(AppColor.textPrimary)
                    Text(verbatim: "fleeting").font(AppFont.font(13)).offset(y: y)
                    Capsule().fill(color).frame(width: 40, height: 8)
                }
                .scaleEffect(scale)
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(AppColor.page),
                size: CGSize(width: 200, height: 120), isDark: false, text: .large
            )
            defer { Picture.close(window) }
            try await Task.sleep(for: .milliseconds(50))
            return Picture.shot(window)
        }
        let good = try await draw()
        let again = try await draw(), antialiased = try await draw(scale: 1.0005)
        XCTAssertNil(Picture.difference(again, good))
        XCTAssertNotEqual(antialiased.pngData(), good.pngData())
        XCTAssertNil(Picture.difference(antialiased, good))
        let clipped = try await draw("ephemer…"), moved = try await draw(y: 1), recolored = try await draw(color: AppColor.accentStrong)
        XCTAssertNotNil(Picture.difference(clipped, good), "clipped text")
        XCTAssertNotNil(Picture.difference(moved, good), "a row moved by one point")
        XCTAssertNotNil(Picture.difference(recolored, good), "a wrong color of a small bar")
    }

    // MARK: Helpers

    /// A page of the main navigation, with the bar and the arrow back that it has in the app.
    private func checkScreen(
        _ name: String, _ language: AppLanguage = .english, size: CGSize = Picture.screen, isDark: Bool = false, text: UIContentSizeCategory = .large,
        isEmpty: Bool = false, isRoot: Bool = false, line: UInt = #line, _ view: (Demo) throws -> some View
    ) async throws {
        try await check(name, language, size, isDark, text, isEmpty, line) { demo in
            let page = try view(demo)
            return NavigationStack(path: .constant(isRoot ? [] : [0])) {
                Group { if isRoot { page } else { Color.clear } }
                    .navigationDestination(for: Int.self) { _ in page.toolbarRole(.editor) }
            }
            .tint(AppColor.accent)
        }
    }

    private func checkCover(
        _ name: String, _ language: AppLanguage = .english, size: CGSize = Picture.screen, isDark: Bool = false, text: UIContentSizeCategory = .large,
        line: UInt = #line, _ view: (Demo) throws -> some View
    ) async throws {
        try await check(name, language, size, isDark, text, false, line, view)
    }

    private func check(
        _ name: String, _ language: AppLanguage, _ size: CGSize, _ isDark: Bool, _ text: UIContentSizeCategory, _ isEmpty: Bool, _ line: UInt,
        _ view: (Demo) throws -> some View
    ) async throws {
        demo?.finish()
        let demo = try Demo(language: language, isEmpty: isEmpty)
        self.demo = demo
        await demo.app.reminders.reconcile()
        let content = try view(demo)
        try await checkPicture(name, size: size, isDark: isDark, text: text, line: line) {
            content
                .environment(demo.app)
                .modelContainer(demo.app.container)
                .defaultAppStorage(demo.defaults)
                .environment(\.locale, language.locale)
                .environment(\.calendar, Demo.calendar)
                .environment(\.timeZone, Demo.calendar.timeZone)
                .environment(\._accessibilityReduceMotion, true)
        }
    }

    private func snapshot() async throws -> WidgetSnapshot {
        let demo = try demo ?? Demo(language: .english)
        self.demo = demo
        return try await demo.app.maintenance.buildSnapshot().get()
    }

    private func entry() async throws -> FlipWidgetEntry {
        WidgetData.makeEntry(date: Demo.now, snapshot: try await snapshot(), sortOverride: .dueFirst, translationsOverride: true)
    }

    /// Widgets among each other, in light and in dark.
    private func checkBoard(
        _ name: String, modes: [Bool] = [false, true], line: UInt = #line, @ViewBuilder _ widgets: () -> some View
    ) async throws {
        for isDark in modes {
            let board = VStack(spacing: 12) { widgets() }.padding(12)
                .environment(\.locale, Locale(identifier: "en")).environment(\.timeZone, Demo.calendar.timeZone)
            let size = UIHostingController(rootView: board).sizeThatFits(in: CGSize(width: 388, height: 2_000))
            try await checkPicture(name + (isDark ? "-dark" : ""), size: size, isDark: isDark, line: line) {
                board.background(Color(white: isDark ? 0.4 : 0.75))
            }
        }
    }

    private static func widget(
        _ family: WidgetFamily, inset: CGFloat = 0, background: Color = AppColor.page, @ViewBuilder _ content: () -> some View
    ) -> some View {
        content()
            .padding(inset)
            .frame(width: family == .systemSmall ? 170 : 364, height: family == .systemLarge ? 382 : 170)
            .background(background)
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}

/// A library that is the same every time: fixed words, ids and moments.
@MainActor
private final class Demo {
    /// Far ahead, so that everything that counts from the real time to this moment stands still.
    static let now = testDate("2040-11-07T10:00:00Z")
    static let calendar = testCalendar()

    let app: AppEnvironment
    let stack: VocabularyStack
    private(set) var cards: [VocabularyCard] = []
    let defaults: UserDefaults
    private let suite: String
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("pictures-\(UUID().uuidString)")

    private struct Word {
        let word: String, phonetic: String, part: String, example: String, repeats: Int
        /// Hours until the next review.
        let due: Double
        let texts: [AppLanguage: String]
    }

    private static let words = [
        Word(word: "ephemeral", phonetic: "ɪˈfem(ə)rəl", part: "adj", example: "Fame can be ephemeral.", repeats: 3, due: -4,
             texts: [.english: "мимолетный", .german: "vergänglich", .japanese: "儚い"]),
        Word(word: "ubiquitous", phonetic: "juːˈbɪkwɪtəs", part: "adj", example: "Phones are ubiquitous now.", repeats: 9, due: 90,
             texts: [.english: "вездесущий", .german: "allgegenwärtig", .japanese: "至る所にある"]),
        Word(word: "mitigate", phonetic: "ˈmɪtɪɡeɪt", part: "v", example: "We can mitigate the risk.", repeats: 1, due: -3,
             texts: [.english: "смягчать", .german: "abschwächen", .japanese: "和らげる"]),
        Word(word: "resilient", phonetic: "rɪˈzɪliənt", part: "adj", example: "Children are wonderfully resilient.", repeats: 5, due: -2,
             texts: [.english: "устойчивый", .german: "widerstandsfähig", .japanese: "回復力のある"]),
        Word(word: "ambiguous", phonetic: "amˈbɪɡjuəs", part: "adj", example: "The answer was ambiguous.", repeats: 7, due: 5,
             texts: [.english: "двусмысленный", .german: "mehrdeutig", .japanese: "曖昧な"]),
        Word(word: "thorough", phonetic: "ˈθʌrə", part: "adj", example: "She did a thorough check.", repeats: 0, due: 0,
             texts: [.english: "тщательный", .german: "gründlich", .japanese: "徹底的な"]),
        Word(word: "speed limit", phonetic: "", part: "n", example: "Mind the speed limit.", repeats: 2, due: -1,
             texts: [.english: "ограничение скорости", .german: "Geschwindigkeitsbegrenzung", .japanese: "制限速度"]),
        Word(word: "reluctant", phonetic: "rɪˈlʌktənt", part: "adj", example: "He was reluctant to leave.", repeats: 9, due: 200,
             texts: [.english: "неохотный", .german: "widerwillig", .japanese: "気が進まない"])
    ]

    private static func id(_ number: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", number))! }

    init(language: AppLanguage, isEmpty: Bool = false) throws {
        L10n.language = language
        let name = "pictures.\(UUID().uuidString)"
        suite = name
        defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        let memory = ModelConfiguration(schema: FlipabularySchema.schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: FlipabularySchema.schema, configurations: [memory])
        let context = container.mainContext
        let start = Self.now.addingTimeInterval(-40 * 86_400)
        let home = VocabularyStack(id: Self.id(900), name: "English B2", isDefault: true, createdAt: start, shuffleOrder: false)
        stack = home
        context.insert(home)
        if !isEmpty {
            context.insert(VocabularyStack(id: Self.id(901), name: "Travel", createdAt: start.addingTimeInterval(60), sortOrder: 1))
            cards = Self.words.enumerated().map { Self.card($1, number: $0, language, home, start, context) }
            Self.addHistory(cards.filter { $0.learningState?.lifecycle != .new }, context)
        }
        try context.save()
        let clock = MutableClock(now: Self.now)
        let services = AppServices(
            container: container, defaults: defaults, clock: clock, calendar: Self.calendar,
            snapshotStore: WidgetSnapshotStore(fileURL: folder.appendingPathComponent("words.json")),
            notifications: FakeNotificationAdapter(), practiceStore: PreviewPracticeStore()
        )
        L10n.language = language
        services.preferences.preferences.language = language
        app = AppEnvironment(services: services)
        app.selectedStackID = stack.id
        var reminders = ReminderPreferences()
        reminders.addTime()
        reminders.setTime(reminders.allTimes[0].id, hour: 8, minute: 30)
        reminders.enabled = true
        services.preferences.preferences.reminders = reminders
        // Words that follow the real time would change every half an hour.
        for kind in [LockScreenPage.Kind.underClock, .aboveClock] where !isEmpty {
            services.preferences.preferences.lockScreen[word: kind].interval = .never
            services.preferences.preferences.lockScreen[word: kind].cardID = cards[kind == .underClock ? 3 : 0].id
        }
        services.preferences.preferences.lockScreen.live.order = .inOrder
    }

    private static func card(
        _ word: Word, number: Int, _ language: AppLanguage, _ stack: VocabularyStack, _ start: Date, _ context: ModelContext
    ) -> VocabularyCard {
        let card = VocabularyCard(
            id: id(number), word: word.word, translation: word.texts[language] ?? "", sourceExample: word.example,
            phonetic: word.phonetic.isEmpty ? nil : word.phonetic, partOfSpeech: word.part, stack: stack,
            createdAt: start.addingTimeInterval(Double(number) * 3_600)
        )
        context.insert(card)
        guard let state = card.learningState, word.repeats > 0 else { return card }
        state.repeatCount = word.repeats
        state.lifecycle = word.repeats > 8 ? .learned : .learning
        state.stepIndex = word.repeats - 1
        state.totalGrades = word.repeats
        state.nextDueAt = now.addingTimeInterval(word.due * 3_600)
        state.lastGradedAt = now.addingTimeInterval(-86_400)
        state.learnedAnchor = word.repeats > 8 ? now.addingTimeInterval(-86_400) : nil
        return card
    }

    /// Three weeks of short reviews with a pause now and then.
    private static func addHistory(_ cards: [VocabularyCard], _ context: ModelContext) {
        for day in 1..<22 where day % 6 != 4 {
            let date = now.addingTimeInterval(Double(-day) * 86_400), sessionID = id(1_000 + day)
            for index in 0..<(8 + day * 7 % 12) {
                let card = cards[(day + index) % cards.count]
                let isLearned = card.learningState?.lifecycle == .learned && day < 12
                context.insert(ReviewEvent(
                    id: id(day * 100 + index), presentationID: id(50_000 + day * 100 + index), sessionID: sessionID, cardID: card.id,
                    grade: index % 6 == 5 ? .again : .good, timestamp: date.addingTimeInterval(Double(-index) * 12),
                    beforeRepeatCount: 1, afterRepeatCount: 2, beforeLifecycle: isLearned ? .learned : .learning,
                    afterLifecycle: isLearned ? .learned : .learning, rulesVersion: LearningRules.default.version, card: card,
                    frontSeconds: 5, backSeconds: 4
                ))
            }
            context.insert(AppUsageRecord(dayKey: CalendarTools.dayKey(for: date, calendar: calendar), seconds: Double(180 + day * 53 % 240)))
        }
    }

    /// The first question of a review.
    func review(showsBack: Bool = false, translation: String? = nil) throws -> UUID {
        if let translation { cards[0].translation = translation }
        app.startReview(scopeID: stack.id)
        let id = try XCTUnwrap(app.router.reviewLaunch?.id)
        if showsBack { XCTAssertTrue(app.review.setShowingBack(try XCTUnwrap(app.review.session(id: id)), showing: true)) }
        return id
    }

    func finishedReview() throws -> UUID {
        let id = try review(), session = try XCTUnwrap(app.review.session(id: id))
        for _ in 0..<20 where session.status == .active {
            _ = app.review.setShowingBack(session, showing: true)
            _ = app.review.grade(session, grade: .good)
        }
        XCTAssertEqual(session.status, .completed)
        return id
    }

    /// The word on the screen was deleted, and the review cannot go on: the storage is full.
    func reviewOfDeletedWord() throws -> UUID {
        let id = try review(), context = app.container.mainContext
        context.delete(cards[0])
        try context.save()
        app.review.saveOverride = { throw CocoaError(.fileWriteOutOfSpace) }
        return id
    }

    func practice(_ mode: PracticeMode) throws -> PracticeLaunch {
        let service = PracticeService(modelContext: app.container.mainContext, clock: MutableClock(now: Self.now), seedProvider: { 7 })
        return PracticeLaunch(run: try XCTUnwrap(service.start(wordIDs: cards.map(\.id), modes: [mode], count: 5)))
    }

    func finish() {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
    }
}

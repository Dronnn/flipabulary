import Foundation
import UIKit

/// What tests ask of a launch. A release never listens.
enum DebugLaunch {
    #if DEBUG
    /// Lines are written as \\n: a launch argument ends at a real one.
    @MainActor static func paste() {
        value(of: "-DebugPaste").map { UIPasteboard.general.string = $0.replacingOccurrences(of: "\\n", with: "\n") }
    }

    private static let arguments = ProcessInfo.processInfo.arguments
    static let hostsUnitTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    #else
    private static let arguments: [String] = []
    static let hostsUnitTests = false
    #endif

    static func has(_ argument: String) -> Bool { arguments.contains(argument) }

    /// The word after the argument.
    static func value(of argument: String) -> String? {
        arguments.firstIndex(of: argument).flatMap { arguments.dropFirst($0 + 1).first }
    }
}

#if DEBUG
extension AppEnvironment {
    /// `-DebugRoute name` opens a screen.
    func openDebugRoute() {
        switch DebugLaunch.value(of: "-DebugRoute") {
        case "settings": router.push(.settings)
        case "widgets": router.push(.widgets)
        case "lock": router.push(.lockScreen(.overview))
        case "lockWord": router.push(.lockScreen(.settings(.underClock)))
        case "lockLine": router.push(.lockScreen(.settings(.aboveClock)))
        case "lockDue": router.push(.lockScreen(.settings(.due)))
        case "lockLive": router.push(.lockScreen(.settings(.live)))
        case "lockSource": router.push(.lockScreen(.source(.underClock)))
        case "lockSchedule": router.push(.lockScreen(.schedule))
        case "lockSoon":
            // The schedule starts at the next minute but one, every day.
            let start = Calendar.current.dateComponents([.hour, .minute], from: Date().addingTimeInterval(120))
            changeLockScreen {
                $0.live.schedule = LiveWordsSchedule(isOn: true, weekdays: Set(1...7), hour: start.hour!, minute: start.minute!)
            }
            router.push(.lockScreen(.schedule))
        case "lockHelp": router.push(.lockScreen(.help))
        case "watch": router.push(.watch)
        case "reminders": router.push(.reminders)
        case "remindersOn":
            var prefs = ReminderPreferences()
            prefs.addTime()
            prefs.setTime(prefs.allTimes[0].id, hour: 8, minute: 30)
            prefs.enabled = true
            reminders.prefs = prefs
            Task { await reminders.reconcile() }
            router.push(.reminders)
        case "stacks": router.push(.stacks)
        case "aiHelper": router.aiHelperVisible = true
        case "ownAI":
            DebugLaunch.paste()
            router.push(.ownAI)
        case "statistics": router.push(.statistics(nil))
        case "rules": selectedStack().map { router.push(.stackRules($0.id)) }
        case "stackSettings": selectedStack().map { router.push(.stackSettings($0.id)) }
        case "editor": router.presentEditor(.new(stackID: selectedScopeID() ?? library.defaultStack()?.id))
        case "editorEdit":
            let cards = library.cards()
            (cards.first { $0.word == "ephemeral" } ?? cards.first).map { router.presentEditor(.edit($0.id)) }
        case "donationLock": router.donationOffer = DonationOffer(learnedWords: nil)
        case "donation": router.donationOffer = DonationOffer(learnedWords: 24)
        case "topic":
            openTopicSets()
            if DebugLaunch.has("-DebugTopicSetsReady") {
                services.topicSets.request.learned = TopicLanguage(code: "en")
                services.topicSets.request.translation = TopicLanguage(code: "ru")
                services.topicSets.request.topic = "Еду в отпуск: отель, ресторан, транспорт"
            }
        case "fill":
            // A stack from elsewhere: words and translations only.
            guard case .success(let stack) = library.createStack(named: "Anki English") else { return }
            for (word, translation) in [("hammer", "молоток"), ("ladder", "лестница"), ("screw", "шуруп"), ("bolt", "болт"), ("saw", "пила")] {
                var draft = CardDraft()
                draft.stackID = stack.id
                draft.word = word
                draft.translation = translation
                if word == "saw" { (draft.sourceExample, draft.translatedExample) = ("The saw is old.", "Пила старая.") }
                _ = library.saveCard(draft: draft, existing: nil)
            }
            router.push(.stackSettings(stack.id))
        case "topicDone":
            // A stack made by topic with nothing left for today.
            var request = TopicSetRequest()
            request.topic = "Рыбалка на озере"
            request.learned = TopicLanguage(code: "en")
            request.translation = TopicLanguage(code: "ru")
            guard case .success(let saved) = library.save(TopicSet(request: request, title: "Рыбалка", lines: PreviewTopicSetService.sample(.words))) else { return }
            library.stack(id: saved.stackID)?.newCardsPerDay = 0
            maintenance.refresh()
            services.topicSets.remember(request, for: saved.stackID)
            showWords(stackID: saved.stackID)
        case "support": router.supportVisible = true
        case "import":
            DebugLaunch.paste()
            router.push(.importExport)
            router.fileToImport = DebugLaunch.value(of: "-DebugImport").map { URL(fileURLWithPath: $0) }
        case "review": startReview(scopeID: selectedScopeID(), singleCardID: DebugLaunch.has("-DebugLongPhrase") ? saveLongPhrase() : nil)
        case "games": router.push(.games)
        case "gameResults":
            services.games.fillWithSamples(words: library.cards().map(\.id))
            router.push(.gameResults)
        case "game":
            // Straight to the start page of one game.
            router.push(.games)
            guard let kind = DebugLaunch.value(of: "-DebugGame").flatMap(GameKind.init) else { return }
            router.game = GameLaunch(kind: kind, hall: GameHall(app: self))
        case "practice": router.practice = PracticeLaunch(run: debugPractice())
        default: break
        }
    }

    /// Without `-DebugPracticeModes` the setup opens.
    private func debugPractice() -> PracticeRun? {
        guard let modes = DebugLaunch.value(of: "-DebugPracticeModes") else { return nil }
        var ids = library.cards().map(\.id)
        if DebugLaunch.has("-DebugLongPhrase"), let id = saveLongPhrase() { ids = [id] }
        let chosen = Set(modes.split(separator: ",").compactMap { PracticeMode(rawValue: String($0)) })
        return practice.start(wordIDs: ids, modes: chosen, count: ids.count)
    }

    private func saveLongPhrase() -> UUID? {
        var draft = CardDraft()
        draft.stackID = library.defaultStack()?.id
        draft.word = "I am writing to you because the parcel that I ordered three weeks ago has still not arrived, and nobody at the shop picks up the phone when I call them in the morning"
        draft.translation = "Длинная фраза"
        draft.sourceExample = draft.word
        draft.translatedExample = "Перевод длинной фразы"
        guard case .success(let card) = library.saveCard(draft: draft, existing: nil, addAnyway: true) else { return nil }
        return card.id
    }
}
#endif

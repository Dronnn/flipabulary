import AppIntents
import Foundation

/// The source of one widget. Without a choice of its own it follows the settings of the app.
struct LockSourceEntity: AppEntity, Sendable {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Source"
    static let defaultQuery = LockSourceQuery()

    static let app = LockSourceEntity(id: "app", name: "")

    let id: String
    let name: String
    var isSet = false

    /// Nil: as in the app.
    var source: LockScreenSource? { LockScreenSource(text: id) }

    var displayRepresentation: DisplayRepresentation {
        switch source {
        case nil: DisplayRepresentation(title: "As in the app")
        case .all: DisplayRepresentation(title: "All words")
        case .stack, .wordSet:
            // The choice is kept when its words are gone: the widget then says so and shows no others.
            name.isEmpty ? DisplayRepresentation(title: "Deleted")
                : DisplayRepresentation(title: "\(name)", subtitle: isSet ? "Word set" : "Stack")
        }
    }
}

struct LockSourceQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [LockSourceEntity] {
        let snapshot = WidgetSnapshotStore.shared.load()
        return identifiers.map { id in
            LockScreenSource(text: id).map { Self.entity($0, snapshot) } ?? .app
        }
    }

    func suggestedEntities() async throws -> [LockSourceEntity] {
        let snapshot = WidgetSnapshotStore.shared.load()
        let sources: [LockScreenSource] = [.all]
            + (snapshot?.stacks ?? []).map { .stack($0.id) } + (snapshot?.wordSets ?? []).map { .wordSet($0.id) }
        return [.app] + sources.map { Self.entity($0, snapshot) }
    }

    func defaultResult() async -> LockSourceEntity? { .app }

    private static func entity(_ source: LockScreenSource, _ snapshot: WidgetSnapshot?) -> LockSourceEntity {
        var entity = LockSourceEntity(id: source.text, name: snapshot?.name(of: source) ?? "")
        if case .wordSet = source { entity.isSet = true }
        return entity
    }
}

enum LockIntervalOption: String, AppEnum, Sendable {
    case app, quarter, halfHour, hour, threeHours, day

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Change word"
    static let caseDisplayRepresentations: [LockIntervalOption: DisplayRepresentation] = [
        .app: "As in the app",
        .quarter: "Every 15 minutes",
        .halfHour: "Every 30 minutes",
        .hour: "Every hour",
        .threeHours: "Every 3 hours",
        .day: "Once a day"
    ]
}

enum LockTranslationOption: String, AppEnum, Sendable {
    case app, on, off

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Show translation"
    static let caseDisplayRepresentations: [LockTranslationOption: DisplayRepresentation] = [
        .app: "As in the app", .on: "On", .off: "Off"
    ]
}

struct LockWordIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Word on the Lock Screen"
    static let description = IntentDescription("Choose the words for this widget.")

    @Parameter(title: "Source")
    var source: LockSourceEntity?

    @Parameter(title: "Change word", default: .app)
    var interval: LockIntervalOption

    @Parameter(title: "Show translation", default: .app)
    var translation: LockTranslationOption

    /// What this widget shows: its own choices on top of the settings of the app.
    func settings(over app: LockWordSettings) -> LockWordSettings {
        var settings = app
        if let own = source?.source, own != app.source {
            settings.source = own
            // The word chosen in the app belongs to other words.
            settings.cardID = nil
            if settings.interval == .never { settings.interval = .halfHour }
        }
        if let own = LockScreenInterval(rawValue: interval.rawValue) { settings.interval = own }
        if translation != .app { settings.showsTranslation = translation == .on }
        return settings
    }
}

struct LockDueIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Words to review"
    static let description = IntentDescription("Choose the words for this widget.")

    @Parameter(title: "Source", optionsProvider: LockStackOptions())
    var source: LockSourceEntity?
}

/// A review runs through all words or one stack, never through a word set.
struct LockStackOptions: DynamicOptionsProvider {
    func results() async throws -> [LockSourceEntity] {
        try await LockSourceQuery().suggestedEntities().filter { !$0.isSet }
    }

    func defaultResult() async -> LockSourceEntity? { .app }
}

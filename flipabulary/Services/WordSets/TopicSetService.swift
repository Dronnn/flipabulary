import Foundation
import StoreKit

/// What went wrong, as the learner has to know it.
enum TopicSetError: Error, Equatable {
    case offline, notUnderstood, freeSetsOver, monthOver, notOffered, unavailable
    /// Made and counted more than a day ago; the words are not kept any longer.
    case gone
}

/// The set as the service sends it.
struct TopicSetAnswer: Codable, Equatable, Sendable {
    var title: String
    var words: [TopicSetLine]
    /// Sets left after this one: free ones, or those of the month for a subscriber.
    var left: Int
}

@MainActor
protocol TopicSetMaking: AnyObject {
    /// Asked right before words leave the phone: the consent may have been taken back in another window.
    var maySend: () -> Bool { get set }
    func make(_ request: TopicSetRequest, known: [String], subscription: String?) async throws -> TopicSetAnswer
    func fill(_ request: CardFillRequest, subscription: String?) async throws -> CardFillAnswer
    func left(subscription: String?) async throws -> TopicBalance
    /// The learner does not wait any longer: what is not ready yet is not counted.
    func drop(_ request: UUID, subscription: String?) async
}

/// Free ones, or those of the month for a subscriber.
struct TopicBalance: Codable, Equatable, Sendable {
    var left: Int
    var cardsLeft: Int
    /// All questions of this day are used up, for everybody.
    var isBusy: Bool?
}

/// The own small service that asks the model. The key to the model is there, never in the app.
@MainActor
final class RemoteTopicSetService: TopicSetMaking {
    nonisolated static let address = URL(string: "https://sets.mrmaier.com/v1/")!

    private let session: URLSession
    private let address: URL
    private let appProof: () async throws -> String
    var maySend: () -> Bool = { true }

    init(
        address: URL = RemoteTopicSetService.address,
        session: URLSession = RemoteTopicSetService.quietSession(),
        appProof: @escaping () async throws -> String = { try await AppTransaction.shared.jwsRepresentation }
    ) {
        self.address = address
        self.session = session
        self.appProof = appProof
    }

    /// Nothing of a request stays on the disk.
    nonisolated static func quietSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 90
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }

    private struct Question: Encodable {
        var id: UUID?
        var kind: TopicSetKind?
        var topic: String?
        var learned: String?
        var translation: String?
        var level: TopicSetLevel?
        var known: [String]?
        var cards: [CardFillRequest.Card]?
        var wanted: [CardText]?
        /// Signed by Apple: which app of which account asks. Holds no name.
        let app: String
        let subscription: String?
    }

    private struct Refusal: Decodable { let reason: String }

    func make(_ request: TopicSetRequest, known: [String], subscription: String?) async throws -> TopicSetAnswer {
        var question = Question(app: try await proof(), subscription: subscription)
        question.id = request.id
        question.kind = request.kind
        question.topic = request.trimmedTopic
        question.learned = request.learned?.englishName
        question.translation = request.translation?.englishName
        question.level = request.level
        question.known = known.isEmpty ? nil : known
        guard maySend() else { throw TopicSetError.unavailable }
        return try await send(question, to: "set")
    }

    func fill(_ request: CardFillRequest, subscription: String?) async throws -> CardFillAnswer {
        var question = Question(app: try await proof(), subscription: subscription)
        question.id = request.id
        question.learned = request.learned.englishName
        question.translation = request.translation.englishName
        question.cards = request.cards
        question.wanted = request.wanted
        guard maySend() else { throw TopicSetError.unavailable }
        return try await send(question, to: "cards")
    }

    func left(subscription: String?) async throws -> TopicBalance {
        try await send(Question(app: try await proof(), subscription: subscription), to: "left")
    }

    func drop(_ request: UUID, subscription: String?) async {
        guard let app = try? await proof() else { return }
        var question = Question(app: app, subscription: subscription)
        question.id = request
        let _: TopicBalance? = try? await send(question, to: "drop")
    }

    private func proof() async throws -> String {
        do { return try await appProof() } catch { throw TopicSetError.unavailable }
    }

    private func send<Answer: Decodable>(_ question: Question, to path: String) async throws -> Answer {
        var request = URLRequest(url: address.appending(path: path))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(question)
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw error.code == .timedOut ? TopicSetError.unavailable : .offline
        }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw Self.error(for: (try? JSONDecoder().decode(Refusal.self, from: data))?.reason)
        }
        do { return try JSONDecoder().decode(Answer.self, from: data) } catch { throw TopicSetError.unavailable }
    }

    nonisolated static func error(for reason: String?) -> TopicSetError {
        switch reason {
        case "not_understood": .notUnderstood
        case "free_over": .freeSetsOver
        case "month_over": .monthOver
        case "not_offered": .notOffered
        case "gone": .gone
        default: .unavailable
        }
    }
}

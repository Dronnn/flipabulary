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
    func make(_ request: TopicSetRequest, subscription: String?) async throws -> TopicSetAnswer
    func left(subscription: String?) async throws -> Int
    /// The learner does not wait any longer: a set not ready yet is not counted.
    func drop(_ request: TopicSetRequest, subscription: String?) async
}

/// The own small service that asks the model. The key to the model is there, never in the app.
@MainActor
final class RemoteTopicSetService: TopicSetMaking {
    static let address = URL(string: "https://sets.mrmaier.com/v1/")!

    private let session: URLSession
    private let address: URL
    private let appProof: () async throws -> String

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
        /// Signed by Apple: which app of which account asks. Holds no name.
        let app: String
        let subscription: String?
    }

    private struct Left: Decodable { let left: Int }
    private struct Refusal: Decodable { let reason: String }

    func make(_ request: TopicSetRequest, subscription: String?) async throws -> TopicSetAnswer {
        var question = Question(app: try await proof(), subscription: subscription)
        question.id = request.id
        question.kind = request.kind
        question.topic = request.trimmedTopic
        question.learned = request.learned?.englishName
        question.translation = request.translation?.englishName
        question.level = request.level
        return try await send(question, to: "set")
    }

    func left(subscription: String?) async throws -> Int {
        let answer: Left = try await send(Question(app: try await proof(), subscription: subscription), to: "left")
        return answer.left
    }

    func drop(_ request: TopicSetRequest, subscription: String?) async {
        guard let app = try? await proof() else { return }
        var question = Question(app: app, subscription: subscription)
        question.id = request.id
        let _: Left? = try? await send(question, to: "drop")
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

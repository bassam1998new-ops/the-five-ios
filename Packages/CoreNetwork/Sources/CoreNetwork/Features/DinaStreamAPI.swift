import CoreAuth
import Foundation
import OpenAPIRuntime
import OpenAPIURLSession

public struct DinaAsk: Sendable, Equatable {
    public let prompt: String
    public let conversationID: UUID?
    public let isArabic: Bool

    public init(prompt: String, conversationID: UUID?, isArabic: Bool) {
        self.prompt = prompt
        self.conversationID = conversationID
        self.isArabic = isArabic
    }
}

/// How an answer ended. Only `complete` is a finished answer.
public enum DinaEnding: Sendable, Equatable {
    case complete
    case stopped
    /// The answer broke off. Any text shown so far is partial.
    case cutOff
    case refused(String?)
    case overLimit(String?)
    /// No answer started.
    case failed(APIProblem)
}

public enum DinaStreamEvent: Sendable, Equatable {
    case started(runID: UUID, conversationID: UUID)
    case text(String)
    /// Always the last event, and sent once.
    case ended(DinaEnding)
}

public extension LiveAPI {
    /// Sends one message and reports the answer as it arrives. Ending the iteration closes the connection.
    func dinaAnswer(_ scope: SessionScope, _ ask: DinaAsk) -> AsyncStream<DinaStreamEvent> {
        AsyncStream { continuation in
            let task = Task {
                let ending = await answer(scope, ask) { continuation.yield($0) }
                continuation.yield(.ended(ending))
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

extension LiveAPI {
    private func answer(
        _ scope: SessionScope, _ ask: DinaAsk, _ emit: @Sendable (DinaStreamEvent) -> Void
    ) async -> DinaEnding {
        let body: HTTPBody
        do {
            body = try await openStream(scope, ask)
        } catch {
            return DinaEnding(APIProblem(error))
        }
        do {
            var frames = DinaFrames(expectedConversation: ask.conversationID)
            for try await event in body.asDecodedServerSentEvents() {
                guard await authorization.owns(scope), !Task.isCancelled else { return .failed(.init(.signedOut)) }
                switch frames.accept(name: event.event, data: event.data) {
                case let .event(value): emit(value)
                case let .ending(ending): return ending
                case .ignored: continue
                }
            }
        } catch {
            return .cutOff
        }
        return .cutOff
    }

    private func openStream(_ scope: SessionScope, _ ask: DinaAsk) async throws -> HTTPBody {
        let transport = transport is URLSessionTransport ? LiveTransport.answers : transport
        let client = network.generatedScopedClient(
            serverURL: serverURL, scope: scope, authorization: authorization,
            transport: transport, middlewares: [ProblemMiddleware()]
        )
        let request = Components.Schemas.DinaStreamRequest(
            prompt: ask.prompt, conversationId: ask.conversationID.map(DinaWire.text),
            locale: ask.isArabic ? .ar : .en
        )
        do {
            return try await client.streamDina(body: .json(request)).ok.body.text_event_hyphen_stream
        } catch {
            // A refused token means nothing was processed, so one more send is safe.
            guard APIProblem(error).kind == .signedOut, await authorization.prepareRead(for: scope) else {
                throw error
            }
            return try await client.streamDina(body: .json(request)).ok.body.text_event_hyphen_stream
        }
    }
}

extension DinaEnding {
    init(_ problem: APIProblem) {
        switch problem.kind {
        case .invalid, .notFound, .conflict: self = .refused(problem.message)
        case .tooMany: self = .overLimit(problem.message)
        default: self = .failed(problem)
        }
    }
}

/// One server-sent frame. Unknown names are skipped, not rendered as actions.
enum DinaFrame: Equatable {
    case event(DinaStreamEvent)
    case ending(DinaEnding)
    case ignored

}

/// A stream is one exact run for one conversation. Known malformed or cross-run frames are never
/// shown and never turn a partial answer into a completed one.
struct DinaFrames {
    let expectedConversation: UUID?
    private var run: UUID?
    private var conversation: UUID?

    init(expectedConversation: UUID?) {
        self.expectedConversation = expectedConversation
    }

    private struct Payload: Decodable {
        let runId: String?
        let conversationId: String?
        let text: String?
        let finishReason: String?
        let code: String?
    }

    mutating func accept(name: String?, data: String?) -> DinaFrame {
        guard let name, ["meta", "delta", "done", "error"].contains(name) else { return .ignored }
        guard let data, let payload = try? JSONDecoder().decode(Payload.self, from: Data(data.utf8)),
              let actualRun = payload.runId.flatMap(UUID.init)
        else { return .ending(.cutOff) }
        if name == "meta" {
            guard run == nil, let chat = payload.conversationId.flatMap(UUID.init),
                  expectedConversation == nil || expectedConversation == chat else { return .ending(.cutOff) }
            run = actualRun
            conversation = chat
            return .event(.started(runID: actualRun, conversationID: chat))
        }
        guard run == actualRun else { return .ending(.cutOff) }
        switch name {
        case "delta":
            return payload.text.map { .event(.text($0)) } ?? .ending(.cutOff)
        case "done":
            guard let chat = payload.conversationId.flatMap(UUID.init), conversation == chat else {
                return .ending(.cutOff)
            }
            return .ending(Self.ending(finishReason: payload.finishReason))
        default:
            return .ending(Self.ending(errorCode: payload.code))
        }
    }

    private static func ending(finishReason: String?) -> DinaEnding {
        switch finishReason {
        case "stop": .complete
        case "cancelled": .stopped
        case "refusal", "refused", "content_filter", "safety": .refused(nil)
        default: .cutOff
        }
    }

    /// The server's sentence in an error frame is English only, so the app uses its own.
    private static func ending(errorCode: String?) -> DinaEnding {
        switch errorCode {
        case "forbidden", "validation_error", "content_filtered", "refused": .refused(nil)
        case "rate_limited", "quota_exceeded", "limit_exceeded": .overLimit(nil)
        default: .cutOff
        }
    }
}

extension LiveTransport {
    /// An answer may take longer than an ordinary request is allowed to.
    static let answers: any ClientTransport = {
        let value = configuration
        value.timeoutIntervalForRequest = 60
        value.timeoutIntervalForResource = 600
        return URLSessionTransport(configuration: .init(session: URLSession(configuration: value)))
    }()
}

import CoreAuth
@testable import CoreNetwork
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

@Suite("Repeated keys")
struct SavedEarlierTests {
    private struct Answer {
        let status: Int
        let repeated: Bool
        let body: [String: Any]
    }

    private func send(_ server: PreviewServer, key: String?, note: String = "Sample") async throws -> Answer {
        var request = HTTPRequest(method: .post, scheme: nil, authority: nil, path: "/v1/dina/memories")
        request.headerFields[.authorization] = "Bearer access-owner-1"
        if let key, let name = HTTPField.Name("Idempotency-Key") {
            request.headerFields[name] = key
        }
        let (response, content) = try await server.send(
            request, body: HTTPBody(#"{"content":"\#(note)","scope":"personal"}"#),
            baseURL: #require(URL(string: "https://api.example.invalid")), operationID: "createDinaMemory"
        )
        let data = try await Data(collecting: #require(content), upTo: 64 * 1024)
        let body = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        return Answer(status: response.status.code, repeated: APIProblem.isStored(response), body: body)
    }

    private func code(_ answer: Answer) -> String? {
        (answer.body["error"] as? [String: Any])?["code"] as? String
    }

    @Test func theSampleServerTreatsKeysAsTheRealOneDoes() async throws {
        let server = PreviewServer(enabling: ["dina"])
        for bad in [nil, "not-a-uuid"] {
            let refused = try await send(server, key: bad)
            #expect(refused.status == 400 && code(refused) == "validation_error")
        }
        let key = UUID().uuidString
        let first = try await send(server, key: key)
        let second = try await send(server, key: key)
        #expect(!first.repeated && second.repeated && second.status == first.status)
        #expect((first.body["data"] as? [String: Any])?["content"] as? String == "Sample")
        #expect((second.body["data"] as? [String: Any]).map { Set($0.keys) } == ["id"])
        let other = try await send(server, key: key, note: "Changed")
        #expect(other.status == 409 && code(other) == "idempotency_conflict")
    }

    @Test func theSampleServerKeysWhatTheContractKeys() throws {
        let package = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: package.appending(path: "Sources/CoreNetwork/OpenAPI/openapi.json"))
        let contract = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let paths = try #require(contract["paths"] as? [String: [String: Any]])
        let shared = (contract["components"] as? [String: Any])?["parameters"] as? [String: [String: Any]] ?? [:]
        var keyed: Set<String> = []
        for operation in paths.values.flatMap(\.values).compactMap({ $0 as? [String: Any] }) {
            let names = (operation["parameters"] as? [[String: Any]] ?? []).compactMap { parameter in
                let reference = (parameter["$ref"] as? String)?.split(separator: "/").last.map(String.init)
                return parameter["name"] as? String ?? reference.flatMap { shared[$0]?["name"] as? String }
            }
            if names.contains("Idempotency-Key"), let id = operation["operationId"] as? String {
                keyed.insert(id)
            }
        }
        #expect(keyed == PreviewReplays.operations)
    }

    @Test func aRepeatedRefusalStaysARefusal() async throws {
        let me = try await SignedIn(.employee)
        let quote = try await me.api.leaveWorkdays(me.scope, start: PreviewClock.day(20), end: PreviewClock.day(21))
            .get()
        let stale = try LeaveSubmission(
            typeID: #require(UUID(uuidString: PreviewLeave.annual)), startDate: PreviewClock.day(20),
            endDate: PreviewClock.day(21), reason: nil, workdays: quote.workdays, revision: "old"
        )
        let key = UUID()
        await me.server.failNext("/v1/leave/requests", .answerLost)
        _ = await me.api.createLeaveRequest(me.scope, key: key, stale)
        let checked = await me.api.createLeaveRequest(me.scope, key: key, stale)
        guard case let .failure(problem) = checked else {
            Issue.record("expected the stored refusal")
            return
        }
        #expect(problem.kind == .conflict)
    }
}

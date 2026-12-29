import CoreAuth
@testable import CoreNetwork
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

private struct FixedSupportCreationAnswer: ClientTransport {
    let data: String
    var status = HTTPResponse.Status.created
    var replayed = false

    func send(
        _: HTTPRequest, body _: HTTPBody?, baseURL _: URL, operationID _: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let json = #"{"ok":true,"data":\#(data),"meta":{"requestId":"1","serverTime":"2026-01-01T00:00:00Z"}}"#
        var response = HTTPResponse(status: status, headerFields: [.contentType: "application/json"])
        if replayed, let name = HTTPField.Name("Idempotency-Replayed") {
            response.headerFields[name] = "true"
        }
        return (response, HTTPBody(json))
    }
}

@Suite("Support creation adapter exact receipt")
struct SupportCreationReceiptAPITests {
    private let request = SupportRequest(
        subject: "Synthetic case", body: "Synthetic description", kind: .question, severity: .normal
    )

    private func answer(_ person: SignedIn, _ transport: FixedSupportCreationAnswer) -> LiveAPI {
        LiveAPI(
            serverURL: person.api.serverURL, network: person.api.network,
            authorization: person.api.authorization, transport: transport
        )
    }

    private func full(_ reporter: String, id: UUID, body: String = "Synthetic description") -> String {
        """
        {"id":"\(id.uuidString)","reporterId":"\(reporter)","assigneeId":null,\
        "subject":"Synthetic case","body":"\(body)","kind":"question","severity":"normal","status":"open",\
        "attachmentStoragePath":null,"category":null,"createdAt":"2026-01-01T00:00:00Z",\
        "updatedAt":"2026-01-01T00:00:00Z"}
        """
    }

    private func problem(_ result: Result<UUID, APIProblem>) -> APIProblem.Kind? {
        if case let .failure(problem) = result { return problem.kind }
        return nil
    }

    @Test func onlyTheMatchingFullCreationResponseProvidesAReceipt() async throws {
        let person = try await SignedIn(.owner, server: PreviewServer(enabling: ["support"]))
        let id = UUID()
        let good = answer(person, FixedSupportCreationAnswer(data: full(person.scope.userID, id: id)))
        #expect(try await good.createSupportTicket(person.scope, key: UUID(), request).get() == id)

        let wrongReporter = answer(person, FixedSupportCreationAnswer(data: full(UUID().uuidString, id: id)))
        let wrongReporterResult = await wrongReporter.createSupportTicket(person.scope, key: UUID(), request)
        #expect(problem(wrongReporterResult) == .outcomeUnknown)
        let wrongBody = full(person.scope.userID, id: id, body: "Different description")
        let other = answer(person, FixedSupportCreationAnswer(data: wrongBody))
        let otherResult = await other.createSupportTicket(person.scope, key: UUID(), request)
        #expect(problem(otherResult) == .outcomeUnknown)
    }

    @Test(arguments: [false, true])
    func onlyAMarkedCompactCreationReplyConfirmsWithoutAReceipt(replayed: Bool) async throws {
        let person = try await SignedIn(.owner, server: PreviewServer(enabling: ["support"]))
        let data = #"{"id":"\#(UUID().uuidString)"}"#
        let api = answer(person, FixedSupportCreationAnswer(data: data, replayed: replayed))
        let result = await api.createSupportTicket(person.scope, key: UUID(), request)
        #expect(problem(result) == (replayed ? .savedEarlier : .unreachable))
    }

    @Test func anUndocumentedExistingTicketResponseDoesNotBecomeANewReceipt() async throws {
        let person = try await SignedIn(.owner, server: PreviewServer(enabling: ["support"]))
        let data = full(person.scope.userID, id: UUID(), body: "Different description")
        let api = answer(person, FixedSupportCreationAnswer(data: data, status: .ok))
        #expect(await problem(api.createSupportTicket(person.scope, key: UUID(), request)) == .unreachable)
    }
}

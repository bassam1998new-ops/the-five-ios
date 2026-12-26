import CoreAuth
@testable import CoreNetwork
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

/// Answers every request with one fixed `data` value, to hand the adapters a bad answer.
private struct FixedPeopleAnswer: ClientTransport {
    let data: String

    func send(
        _: HTTPRequest, body _: HTTPBody?, baseURL _: URL, operationID _: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let json = #"{"ok":true,"data":\#(data),"meta":{"requestId":"1","serverTime":"2026-01-01T00:00:00Z"}}"#
        let response = HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"])
        return (response, HTTPBody(json))
    }
}

private extension SignedIn {
    func answeringPeople(_ data: String) -> LiveAPI {
        LiveAPI(
            serverURL: api.serverURL, network: api.network, authorization: api.authorization,
            transport: FixedPeopleAnswer(data: data)
        )
    }
}

@Suite("People, access requests and search")
struct PeopleAPITests {
    private let id = "00000000-0000-4000-8000-000000000201"

    @Test func onlyPermittedPeopleReadAndWriteRecords() async throws {
        let me = try await SignedIn(.employee)
        let mine = try #require(UUID(uuidString: PreviewClock.id(201)))
        let other = try #require(UUID(uuidString: PreviewClock.id(202)))
        #expect(await me.api.people(me.scope, PeopleQuery(), limit: 50, offset: 0).problem?.kind == .denied)
        #expect(try await me.api.person(me.scope, id: mine).get().canEdit == false)
        #expect(await me.api.person(me.scope, id: other).problem?.kind == .denied)
        let write = await me.api.setPersonStatus(me.scope, key: UUID(), id: mine, .onLeave)
        #expect(write.problem?.kind == .denied)

        let owner = try await SignedIn(.owner, server: me.server)
        let gone = await owner.api.person(owner.scope, id: UUID())
        #expect(gone.problem?.kind == .notFound)
    }

    @Test(arguments: [
        #""name":"","status":"active","startDate":null"#,
        #""name":"A","status":"active","startDate":"2026-13-01""#,
        #""name":"A","status":"","startDate":null"#,
    ])
    func aMalformedDirectoryRowFailsTheWholeAnswer(fields: String) async throws {
        let me = try await SignedIn(.owner)
        let api = me.answeringPeople(
            #"{"total":1,"items":[{"id":"\#(id)","personId":"\#(id)","title":null,"department":null,"#
                + #""branch":null,\#(fields)}]}"#
        )
        #expect(await api.people(me.scope, PeopleQuery(), limit: 50, offset: 0).problem?.kind == .unreachable)
    }

    @Test func anUnknownStatusIsKeptAndAnotherPersonsRecordIsRefused() async throws {
        let me = try await SignedIn(.owner)
        let record = #"{"id":"\#(id)","personId":"\#(id)","name":"A","email":" ","phone":null,"title":null,"#
            + #""department":null,"branch":null,"code":null,"status":"probation","startDate":null,"#
            + #""endDate":null,"managerId":null,"managerName":null,"canEdit":false,"birthDate":null,"nationalId":null}"#
        let api = me.answeringPeople(record)
        let person = try await api.person(me.scope, id: #require(UUID(uuidString: id))).get()
        #expect(person.status == .other("probation"))
        #expect(person.email == nil)
        #expect(await api.person(me.scope, id: UUID()).problem?.kind == .unreachable)
    }
}

private extension Result where Failure == APIProblem {
    var problem: APIProblem? {
        if case let .failure(problem) = self {
            return problem
        }
        return nil
    }
}

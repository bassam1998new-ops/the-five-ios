import CoreAuth
@testable import CoreNetwork
import CoreObservability
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

private struct StageHistoryWire: ClientTransport {
    let json: String

    func send(
        _: HTTPRequest, body _: HTTPBody?, baseURL _: URL, operationID _: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        (HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]), HTTPBody(json))
    }
}

@Suite("Exact application recorded stage history")
struct HiringStageHistoryAPITests {
    private let application = UUID(uuidString: PreviewClock.id(7201)) ?? UUID()
    private let candidate = UUID(uuidString: PreviewClock.id(7101)) ?? UUID()
    private let role = UUID(uuidString: PreviewClock.id(7001)) ?? UUID()

    @Test func consumedOffsetsAndNullFromAreReadFromExistingRecords() async throws {
        let user = try await SignedIn(.owner, server: PreviewServer(enabling: ["hiring"]))
        let first = try await user.api.applicationStageEvents(
            user.scope, application: application, candidate: candidate, role: role, limit: 1
        ).get()
        let offset = try #require(first.nextOffset)
        #expect(offset == 1 && first.events.count == 1 && first.events.first?.to == .screen)
        let second = try await user.api.applicationStageEvents(
            user.scope, application: application, candidate: candidate, role: role, limit: 1, offset: offset
        ).get()
        #expect(second.events.count == 1 && second.events.first?.from == nil)
        #expect(second.events.first?.to == .applied && second.nextOffset == nil)
        let emptyApp = try #require(UUID(uuidString: PreviewClock.id(7202)))
        let emptyCandidate = try #require(UUID(uuidString: PreviewClock.id(7102)))
        let emptyRole = try #require(UUID(uuidString: PreviewClock.id(7002)))
        let empty = try await user.api.applicationStageEvents(
            user.scope, application: emptyApp, candidate: emptyCandidate, role: emptyRole
        ).get()
        #expect(empty.events.isEmpty && empty.nextOffset == nil)
        #expect(await user.server.writeKeys.isEmpty)
    }

    @Test func deniedOrArchivedApplicationNeverHasAnEmptySuccess() async throws {
        let server = PreviewServer(enabling: ["hiring"])
        let denied = try await SignedIn(.lead, server: server)
        let deniedRead = await denied.api.applicationStageEvents(
            denied.scope, application: application, candidate: candidate, role: role
        )
        #expect(deniedRead.failure?.kind == .denied)
        let owner = try await SignedIn(.owner, server: server)
        let archivedApp = try #require(UUID(uuidString: PreviewClock.id(7204)))
        let archivedCandidate = try #require(UUID(uuidString: PreviewClock.id(7104)))
        let archived = await owner.api.applicationStageEvents(
            owner.scope, application: archivedApp, candidate: archivedCandidate, role: role
        )
        #expect(archived.failure?.kind == .notFound)
    }

    @Test func unknownRecordedStageAndFractionalInstantRemainReadable() async throws {
        let user = try await SignedIn(.owner)
        let result = try await read(user, scenario: "valid").get()
        #expect(result.events.first?.from == nil)
        #expect(result.events.first?.to == .other("review_v2"))
        #expect(result.events.first?.at == ServerDate.instant("2026-12-28T08:12:34.123456+02:00"))
        #expect(result.nextOffset == nil)
    }

    @Test(arguments: [
        "wrong-app", "wrong-candidate", "wrong-role", "missing-from", "missing-next", "bad-time",
        "blank-stage", "duplicate", "unordered", "wrong-offset", "wrong-limit", "bad-next", "unexpected-data",
    ])
    func malformedOrForeignPageIsUnavailable(_ scenario: String) async throws {
        let user = try await SignedIn(.owner)
        let result = try await read(user, scenario: scenario)
        #expect(result.failure?.kind == .unreachable)
    }

    @Test func outOfRangePagingNeverTouchesTransport() async throws {
        let user = try await SignedIn(.owner, server: PreviewServer(enabling: ["hiring"]))
        let requests = await user.server.requests
        let invalid = await user.api.applicationStageEvents(
            user.scope, application: application, candidate: candidate, role: role, limit: 101, offset: 100_001
        )
        #expect(invalid.failure?.kind == .invalid)
        #expect(await user.server.requests == requests)
    }

    private func read(_ user: SignedIn, scenario: String) async throws -> Result<HiringStageHistoryPage, APIProblem> {
        let from = scenario == "missing-from" ? "" : #""fromStage":null,"#
        let time = scenario == "bad-time" ? "yesterday" : "2026-12-28T08:12:34.123456+02:00"
        let to = scenario == "blank-stage" ? " " : "review_v2"
        let event = """
        {"id":"\(PreviewClock.id(7501))",\(from)"toStage":"\(to)","at":"\(time)"}
        """
        let rows: String = if scenario == "duplicate" {
            "\(event),\(event)"
        } else if scenario == "unordered" {
            """
            \(event),{"id":"\(PreviewClock.id(7502))","fromStage":"applied","toStage":"screen",
            "at":"2026-12-29T00:00:00Z"}
            """
        } else {
            event
        }
        let next = scenario == "missing-next" ? "" : ",\"nextOffset\":\(scenario == "bad-next" ? "9" : "null")"
        let appID = scenario == "wrong-app" ? UUID() : application
        let candidateID = scenario == "wrong-candidate" ? UUID() : candidate
        let roleID = scenario == "wrong-role" ? UUID() : role
        let extra = scenario == "unexpected-data" ? #","actor":"hidden""# : ""
        let response = """
        {"ok":true,"meta":{"requestId":"sample","serverTime":"2026-12-28T10:00:00Z"},"data":{
        "applicationId":"\(appID.uuidString.lowercased())","candidateId":"\(candidateID.uuidString.lowercased())",
        "roleId":"\(roleID.uuidString.lowercased())","events":[\(rows)],
        "page":{"offset":\(scenario == "wrong-offset" ? 1 : 0),"limit":\(scenario == "wrong-limit" ? 4 : 50)
        \(next)}\(extra)}}
        """
        let connectionCandidate = ServerConnection(
            address: "https://preview.example.invalid", build: 1, observability: Observability(),
            language: { "en" }, transport: StageHistoryWire(json: response)
        )
        let connection = try #require(connectionCandidate)
        return await connection.api(authorization: user.session).applicationStageEvents(
            user.scope, application: application, candidate: candidate, role: role
        )
    }
}

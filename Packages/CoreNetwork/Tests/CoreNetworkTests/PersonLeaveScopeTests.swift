@testable import CoreNetwork
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

private struct WrongEmployeeLeaveTransport: ClientTransport {
    let server: PreviewServer
    let employee: String?

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let (response, content) = try await server.send(request, body: body, baseURL: baseURL, operationID: operationID)
        guard operationID == "getLeaveTeamEmployeesIdRequests", let content else { return (response, content) }
        let bytes = try await Data(collecting: content, upTo: 1024 * 1024)
        var envelope = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        var data = try #require(envelope["data"] as? [String: Any])
        var rows = try #require(data["items"] as? [[String: Any]])
        try #require(!rows.isEmpty)
        rows[0]["employeeId"] = employee.map { $0 as Any } ?? NSNull()
        data["items"] = rows
        envelope["data"] = data
        return try (response, HTTPBody(JSONSerialization.data(withJSONObject: envelope)))
    }
}

@Suite("Person-specific leave wire identity")
struct PersonLeaveScopeTests {
    @Test func missingOrUnrecordableColleagueCannotBecomeAnEmptyAuthoritativeBalance() async throws {
        let owner = try await SignedIn(.owner)
        let team = try await owner.api.teamLeaveBalances(owner.scope, year: 2026).get()
        let known = try #require(team.recordable.first)
        #expect(team.recordableBalances(of: known.id)?.items == known.balances)
        let unknown = UUID()
        #expect(team.people.allSatisfy { $0.id != unknown })
        #expect(team.recordableBalances(of: unknown) == nil)

        let server = PreviewServer()
        await server.setReach("people", "none", for: .lead)
        let lead = try await SignedIn(.lead, server: server)
        let notAllowed = try await lead.api.teamLeaveBalances(lead.scope, year: 2026).get()
        #expect(!notAllowed.people.isEmpty && notAllowed.recordable.isEmpty)
        #expect(notAllowed.people.allSatisfy { notAllowed.recordableBalances(of: $0.id) == nil })
    }

    @Test(arguments: [nil, "00000000-0000-4000-8000-000000000202"] as [String?])
    func aDifferentOrMissingEmployeeNeverAppearsInTheSelectedRecord(employee: String?) async throws {
        let owner = try await SignedIn(.owner)
        let mona = try #require(UUID(uuidString: PreviewClock.id(201)))
        let altered = LiveAPI(serverURL: owner.api.serverURL, network: owner.api.network,
                              authorization: owner.api.authorization,
                              transport: WrongEmployeeLeaveTransport(server: owner.server, employee: employee))
        #expect(await altered
            .employeeLeaveHistory(owner.scope, employee: mona, offset: 0) == .failure(APIProblem(.unreachable)))
    }
}

import CoreAuth
@testable import CoreNetwork
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

@Suite("Account session identity and receipts")
struct AccountSessionsIntegrityTests {
    @Test(arguments: ["missing", "different", "duplicate", "multiple", "blank"])
    func invalidDeviceListsFailClosed(scenario: String) async throws {
        let setup = try await fixture(scenario)
        #expect(await setup.api.accountSessions(setup.signedIn.scope) == .failure(APIProblem(.unreachable)))
    }

    @Test func aWrongRevocationReceiptCannotBeConfirmed() async throws {
        let setup = try await fixture("wrong-receipt")
        #expect(await setup.api.signOutSession(setup.signedIn.scope, id: "other") == .failure(APIProblem(.unreachable)))
    }

    @Test func theCurrentSessionCannotBeRevokedByThisAdapter() async throws {
        let setup = try await fixture("wrong-receipt")
        let scope = setup.signedIn.scope
        let before = await setup.signedIn.server.requests
        #expect(await setup.api.signOutSession(scope, id: scope.sessionID) == .failure(APIProblem(.conflict)))
        #expect(await setup.api.accountScopeIsCurrent(scope))
        #expect(await setup.transport.revocations == 0)
        #expect(await setup.signedIn.server.requests == before)
    }

    @Test(arguments: ["", " ", " padded "])
    func malformedDeviceIDsAreRejectedBeforeTransport(id: String) async throws {
        let setup = try await fixture("wrong-receipt")
        let before = await setup.signedIn.server.requests
        #expect(await setup.api.signOutSession(setup.signedIn.scope, id: id) == .failure(APIProblem(.denied)))
        #expect(await setup.transport.revocations == 0)
        #expect(await setup.signedIn.server.requests == before)
    }

    @Test func retiredScopeCannotReportACurrentDeviceConflict() async throws {
        let setup = try await fixture("wrong-receipt")
        let scope = setup.signedIn.scope
        #expect(await setup.signedIn.session.signOut() == .signedOut)
        let before = await setup.signedIn.server.requests
        #expect(await setup.api.signOutSession(scope, id: scope.sessionID) == .failure(APIProblem(.denied)))
        #expect(await setup.api.accountScopeIsCurrent(scope) == false)
        #expect(await setup.transport.revocations == 0)
        #expect(await setup.signedIn.server.requests == before)
    }

    private struct Setup {
        let signedIn: SignedIn
        let transport: DeviceFixture
        let api: LiveAPI
    }

    private func fixture(_ scenario: String) async throws -> Setup {
        let signedIn = try await SignedIn(.employee)
        let transport = DeviceFixture(server: signedIn.server, scope: signedIn.scope, scenario: scenario)
        let api = LiveAPI(
            serverURL: signedIn.api.serverURL, network: signedIn.api.network, authorization: signedIn.session,
            transport: transport
        )
        return Setup(signedIn: signedIn, transport: transport, api: api)
    }
}

/// Fixture-only generated-operation responses; no external request or account.
private actor DeviceFixture: ClientTransport {
    let server: PreviewServer
    let scope: SessionScope
    let scenario: String
    private(set) var revocations = 0

    init(server: PreviewServer, scope: SessionScope, scenario: String) {
        self.server = server
        self.scope = scope
        self.scenario = scenario
    }

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        switch operationID {
        case "listAccountSessions":
            let current = row(scope.sessionID, current: true)
            let rows: [[String: Any]] = switch scenario {
            case "missing": [row("other", current: false)]
            case "different": [row("different", current: true)]
            case "duplicate": [current, row(scope.sessionID, current: false)]
            case "multiple": [current, row("other", current: true)]
            case "blank": [current, row(" ", current: false)]
            default: [current, row("other", current: false)]
            }
            return try reply(["sessions": rows])
        case "revokeAccountSession":
            revocations += 1
            return try reply(["revoked": true, "sessionId": "wrong"])
        default:
            return try await server.send(request, body: body, baseURL: baseURL, operationID: operationID)
        }
    }

    private func row(_ id: String, current: Bool) -> [String: Any] {
        [
            "id": id,
            "current": current,
            "createdAt": NSNull(),
            "updatedAt": NSNull(),
            "userAgent": NSNull(),
            "ip": NSNull(),
        ]
    }

    private func reply(_ data: [String: Any]) throws -> (HTTPResponse, HTTPBody?) {
        let bytes = try JSONSerialization.data(withJSONObject: [
            "ok": true, "data": data, "meta": ["requestId": "sample", "serverTime": "2026-12-26T12:00:00Z"],
        ])
        return (HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]), HTTPBody(bytes))
    }
}

import CoreAuth
@testable import CoreNetwork
import CoreObservability
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

struct GeneratedSessionTransportTests {
    @Test func generatedAuthLifecycleUsesContractOperationsAndBearerOnlyWhereNeeded() async throws {
        let fixture = SessionFixtureTransport()
        let api = try GeneratedSessionTransport(
            network: NetworkClient(observability: Observability()),
            serverURL: #require(URL(string: "https://fixture.invalid")),
            transport: fixture
        )
        let tokens = try await api.refresh(refreshToken: "fixture-refresh-first")
        #expect(tokens.accessToken == "fixture-access-rotated")
        #expect(tokens.refreshToken == "fixture-refresh-rotated")
        #expect(tokens.expiresIn == 300)
        let context = try await api.session(accessToken: tokens.accessToken)
        #expect(context.userID == "fixture-user")
        #expect(context.organizationID == "fixture-org")
        #expect(context.personID == "fixture-person")
        #expect(context.isActive)
        try await api.signOut(accessToken: tokens.accessToken)
        let calls = await fixture.calls
        #expect(calls.map(\.operation) == ["authRefresh", "getSession", "authSignOut"])
        #expect(calls.first?.authorization == nil)
        #expect(calls.dropFirst().allSatisfy { $0.authorization == ("Bearer " + "fixture-access-rotated") })
    }

    @Test func typedRevocationAndMFAGateDoNotConflateFailures() async throws {
        let fixture = SessionFixtureTransport(rejectedRefresh: true, requiresMFA: true)
        let api = try GeneratedSessionTransport(
            network: NetworkClient(observability: Observability()),
            serverURL: #require(URL(string: "https://fixture.invalid")),
            transport: fixture
        )
        do {
            _ = try await api.refresh(refreshToken: "fixture-revoked")
            Issue.record("Expected typed invalid refresh")
        } catch let error as SessionTransportFailure {
            #expect(error == .invalidRefresh)
        }
        do {
            _ = try await api.session(accessToken: "fixture-challenge")
            Issue.record("Expected typed MFA challenge")
        } catch let error as SessionTransportFailure {
            #expect(error == .needsMFA)
        }
    }
}

private actor SessionFixtureTransport: ClientTransport {
    struct Call: Sendable {
        let operation: String
        let authorization: String?
    }

    let rejectedRefresh: Bool
    let requiresMFA: Bool
    private(set) var calls: [Call] = []

    init(rejectedRefresh: Bool = false, requiresMFA: Bool = false) {
        self.rejectedRefresh = rejectedRefresh
        self.requiresMFA = requiresMFA
    }

    func send(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        calls.append(Call(operation: operationID, authorization: request.headerFields[.authorization]))
        switch operationID {
        case "authRefresh":
            if rejectedRefresh {
                return response(.unauthorized, """
                {"ok":false,"error":{"code":"unauthenticated","message":"fixture","requestId":"fixture-1"}}
                """)
            }
            return response(.ok, """
            {"ok":true,"data":{"accessToken":"fixture-access-rotated","refreshToken":"fixture-refresh-rotated",
            "expiresIn":300},"meta":{"requestId":"fixture-1","serverTime":"2026-12-24T12:00:00Z"}}
            """)
        case "getSession":
            if requiresMFA {
                return response(.forbidden, """
                {"ok":false,"error":{"code":"mfa_required","message":"fixture","requestId":"fixture-2"}}
                """)
            }
            return response(.ok, """
            {"ok":true,"data":{"user_id":"fixture-user","email":"fixture-email","session_id":"fixture-session",
            "aal":"aal1","org_id":"fixture-org","org_name":"Fixture organization","lifecycle":"active",
            "person_id":"fixture-person","authority":{}},
            "meta":{"requestId":"fixture-2","serverTime":"2026-12-24T12:00:00Z"}}
            """)
        case "authSignOut":
            return response(.ok, """
            {"ok":true,"data":{"signedOut":true},"meta":{"requestId":"fixture-3","serverTime":"2026-12-24T12:00:00Z"}}
            """)
        default:
            throw SessionTransportFailure.invalidResponse
        }
    }

    private func response(_ status: HTTPResponse.Status, _ json: String) -> (HTTPResponse, HTTPBody?) {
        var response = HTTPResponse(status: status)
        response.headerFields[.contentType] = "application/json"
        return (response, HTTPBody(json, length: .known(Int64(json.utf8.count))))
    }
}

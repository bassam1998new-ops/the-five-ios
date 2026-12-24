import CoreAuth
@testable import CoreNetwork
import CoreObservability
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

struct GeneratedAuthWorkflowTests {
    @Test func generatedSignInCarriesOnlyExplicitCredentialsAndReturnsUserIdentity() async throws {
        let transport = RecordingAuthTransport(responses: [
            .init(status: 200, body: AuthResponses.signIn),
        ])
        let service = try makeService(transport)
        let email = "employee" + "@" + "example.invalid"
        let receipt = try await service.signIn(email: email, password: "unit-input")
        #expect(receipt.userID == "unit-user")
        #expect(receipt.tokens.expiresIn == 3600)
        let captures = await transport.captures
        let request = try #require(captures.first)
        #expect(request.operation == "authSignIn")
        #expect(request.authorization == nil)
        #expect(!request.workspaceHeader)
        #expect(request.body == ["email": email, "password": "unit-input"])
    }

    @Test func credentialFailuresDoNotExposeServerMessages() async throws {
        let cases: [(Int, AuthWorkflowFailure)] = [
            (401, .invalidCredentials),
            (426, .updateRequired),
            (429, .rateLimited),
            (503, .unavailable),
        ]
        for (status, expected) in cases {
            let transport = RecordingAuthTransport(responses: [.init(status: status, body: AuthResponses.error)])
            let service = try makeService(transport)
            do {
                _ = try await service.signIn(email: "employee" + "@" + "example.invalid", password: "unit-input")
                Issue.record("Failed response must not generate an authenticated receipt.")
            } catch let actual as AuthWorkflowFailure {
                #expect(actual == expected)
            }
        }
    }

    @Test func challengeErrorWithoutTokensDoesNotPretendPasswordWasWrong() async throws {
        for code in ["mfa_required", "terms_required"] {
            let body = """
            {"ok":false,"error":{"code":"\(code)","message":"Synthetic challenge without tokens","requestId":"fixture"}}
            """
            let transport = RecordingAuthTransport(responses: [.init(status: 401, body: body)])
            let service = try makeService(transport)
            do {
                _ = try await service.signIn(email: "employee" + "@" + "example.invalid", password: "unit-input")
                Issue.record("An error without tokens must never become a receipt.")
            } catch let failure as AuthWorkflowFailure {
                #expect(failure == .accessDenied)
            }
        }
    }

    @Test func mfaUsesOnlyChallengeCredentialAndVerifiedTotpFactor() async throws {
        let transport = RecordingAuthTransport(responses: [
            .init(status: 200, body: AuthResponses.factors),
            .init(status: 200, body: AuthResponses.verified),
        ])
        let service = try makeService(transport)
        let session = AuthSession(store: ChallengeTestStore(), transport: ChallengeSessionTransport())
        let attempt = try await session.beginAuthentication()
        let state = try await session.establish(
            SessionTokens(accessToken: "unit-challenge", refreshToken: "unit-refresh", expiresIn: 3600),
            expectedUserID: "unit-user",
            attempt: attempt
        )
        #expect(state == .needsMFA)
        let credential = await session.challengeCredential()
        let challenge = try #require(credential)
        let factors = try await service.factors(challenge: challenge)
        #expect(factors.map(\.id) == ["unit-factor"])
        let tokens = try await service.verify(challenge: challenge, factorID: "unit-factor", code: "001234")
        #expect(tokens.accessToken == "unit-verified")
        let requests = await transport.captures
        #expect(requests.map(\.operation) == ["listMfaFactors", "verifyMfaFactor"])
        #expect(requests.allSatisfy { $0.authorization == "Bearer unit-challenge" && !$0.workspaceHeader })
        #expect(requests.last?.body == ["factorId": "unit-factor", "code": "001234"])
    }

    @Test func passwordResetIsGeneratedAndDoesNotSendAPasswordOrAnAuthenticationHeader() async throws {
        let transport = RecordingAuthTransport(responses: [.init(status: 200, body: AuthResponses.reset)])
        let service = try makeService(transport)
        let email = "employee" + "@" + "example.invalid"
        try await service.requestPasswordReset(email: email)
        let captures = await transport.captures
        let request = try #require(captures.first)
        #expect(request.operation == "authPasswordReset")
        #expect(request.body == ["email": email])
        #expect(request.authorization == nil)
        #expect(!request.workspaceHeader)
    }

    private func makeService(_ transport: RecordingAuthTransport) throws -> GeneratedAuthWorkflow {
        let url = try #require(URL(string: "https://example.invalid"))
        return GeneratedAuthWorkflow(
            network: NetworkClient(observability: Observability()),
            serverURL: url,
            transport: transport
        )
    }
}

private enum AuthResponses {
    static let signIn = """
    {"ok":true,"data":{"accessToken":"unit-access","refreshToken":"unit-refresh",
    "expiresIn":3600,"userId":"unit-user","email":"\("unit" + "@example.invalid")"},
    "meta":{"requestId":"fixture","serverTime":"2026-12-24T12:00:00Z"}}
    """

    static let error = """
    {"ok":false,"error":{"code":"unauthenticated","message":"Non-user-facing synthetic server text",
    "requestId":"fixture"}}
    """

    static let factors = """
    {"ok":true,"data":{"factors":[
    {"id":"waiting","friendlyName":null,"factorType":"totp","status":"unverified"},
    {"id":"unsupported","friendlyName":null,"factorType":"phone","status":"verified"},
    {"id":"unit-factor","friendlyName":null,"factorType":"totp","status":"verified"},
    {"id":"unit-factor","friendlyName":"Duplicate","factorType":"totp","status":"verified"}]},
    "meta":{"requestId":"fixture","serverTime":"2026-12-24T12:00:00Z"}}
    """

    static let verified = """
    {"ok":true,"data":{"accessToken":"unit-verified","refreshToken":"unit-next-refresh",
    "expiresIn":3600,"aal":"aal2"},"meta":{"requestId":"fixture","serverTime":"2026-12-24T12:00:00Z"}}
    """

    static let reset = """
    {"ok":true,"data":{"sent":true},"meta":{"requestId":"fixture","serverTime":"2026-12-24T12:00:00Z"}}
    """
}

private actor RecordingAuthTransport: ClientTransport {
    struct Response: Sendable {
        let status: Int
        let body: String
    }

    struct Capture: Sendable {
        let operation: String
        let authorization: String?
        let workspaceHeader: Bool
        let body: [String: String]?
    }

    private var responses: [Response]
    private(set) var captures: [Capture] = []

    init(responses: [Response]) {
        self.responses = responses
    }

    func send(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let payload: [String: String]? = if let body {
            try await JSONDecoder().decode([String: String].self, from: Data(collecting: body, upTo: 16384))
        } else {
            nil
        }
        captures.append(Capture(
            operation: operationID,
            authorization: request.headerFields[.authorization],
            workspaceHeader: request.headerFields.contains {
                ["x-workplace-id", "x-workspace-id"].contains($0.name.rawName.lowercased())
            },
            body: payload
        ))
        guard !responses.isEmpty else {
            throw AuthWorkflowFailure.unavailable
        }
        let next = responses.removeFirst()
        var response = HTTPResponse(status: .init(code: next.status))
        response.headerFields[.contentType] = "application/json"
        return (response, HTTPBody(next.body))
    }
}

private struct ChallengeTestStore: RefreshCredentialStore {
    func read() throws -> String? {
        nil
    }

    func write(_ refreshToken: String) throws {}
    func clear() throws {}
}

private struct ChallengeSessionTransport: SessionTransport {
    func refresh(refreshToken: String) async throws -> SessionTokens {
        throw SessionTransportFailure.unavailable
    }

    func session(accessToken: String) async throws -> SessionContext {
        throw SessionTransportFailure.needsMFA
    }

    func signOut(accessToken: String) async throws {}
}

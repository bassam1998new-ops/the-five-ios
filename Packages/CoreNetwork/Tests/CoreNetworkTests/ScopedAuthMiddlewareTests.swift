import CoreAuth
@testable import CoreNetwork
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

struct ScopedAuthMiddlewareTests {
    @Test func unauthorizedReadReplaysOnceWithOriginalRequestID() async throws {
        let auth = TestAuthorization()
        let middleware = ScopedAuthMiddleware(scope: TestAuthorization.scope, authorization: auth)
        let next = TestNext(statuses: [.unauthorized, .ok])
        let response = try await middleware.intercept(
            request(.get),
            body: nil,
            baseURL: fixtureURL(),
            operationID: "listLeaveRequests",
            next: { request, body, _ in await next.send(request, body: body) }
        )
        let received = await next.requests
        let refreshes = await auth.refreshes
        #expect(response.0.status == .ok)
        #expect(received.count == 2)
        #expect(refreshes == 1)
        #expect(received.first?.headerFields[.authorization] == ("Bearer " + "fixture-access-one"))
        #expect(received.last?.headerFields[.authorization] == ("Bearer " + "fixture-access-two"))
        let requestId = try #require(HTTPField.Name(RequestIdMiddleware.headerName))
        let id = try #require(received.first?.headerFields[requestId])
        #expect(received.last?.headerFields[requestId] == id)
    }

    @Test func mutatingRequestNeverReplaysEvenWithStableActionKey() async throws {
        let auth = TestAuthorization()
        let middleware = ScopedAuthMiddleware(scope: TestAuthorization.scope, authorization: auth)
        let next = TestNext(statuses: [.unauthorized, .ok])
        var write = request(.post)
        let field = try #require(HTTPField.Name("Idempotency-Key"))
        write.headerFields[field] = "fixture-action-key"
        let response = try await middleware.intercept(
            write,
            body: nil,
            baseURL: fixtureURL(),
            operationID: "createLeaveRequest",
            next: { request, body, _ in await next.send(request, body: body) }
        )
        let received = await next.requests
        #expect(response.0.status == .unauthorized)
        #expect(received.count == 1)
        #expect(received.first?.headerFields[field] == "fixture-action-key")
    }

    @Test func secondUnauthorizedRetiresLeaseWithoutThirdRequest() async throws {
        let auth = TestAuthorization()
        let middleware = ScopedAuthMiddleware(scope: TestAuthorization.scope, authorization: auth)
        let next = TestNext(statuses: [.unauthorized, .unauthorized, .ok])
        do {
            _ = try await middleware.intercept(
                request(.get),
                body: nil,
                baseURL: fixtureURL(),
                operationID: "getHomeDashboard",
                next: { request, body, _ in await next.send(request, body: body) }
            )
            Issue.record("No third request or successful result expected")
        } catch let failure as SessionError {
            #expect(failure == .unavailable)
        }
        let received = await next.requests
        let refreshes = await auth.refreshes
        let rejections = await auth.rejections
        #expect(received.count == 2)
        #expect(refreshes == 1)
        #expect(rejections == 1)
    }

    @Test func foreignScopeNeverReachesTransport() async throws {
        let auth = TestAuthorization()
        let foreign = SessionScope(
            userID: "other", sessionID: "other-session", organizationID: "other-org",
            personID: "other-person", generation: UUID()
        )
        let middleware = ScopedAuthMiddleware(scope: foreign, authorization: auth)
        let next = TestNext(statuses: [.ok])
        do {
            _ = try await middleware.intercept(
                request(.get), body: nil, baseURL: fixtureURL(), operationID: "fixture",
                next: { request, body, _ in await next.send(request, body: body) }
            )
            Issue.record("Unexpected access")
        } catch let failure as SessionError {
            #expect(failure == .staleSession)
        }
        let received = await next.requests
        #expect(received.isEmpty)
    }

    @Test func unverifiedScopeAliasesNeverReachTransport() async throws {
        let auth = TestAuthorization()
        let middleware = ScopedAuthMiddleware(scope: TestAuthorization.scope, authorization: auth)
        let next = TestNext(statuses: [.ok])
        for alias in ["X-Workplace-Id", "X-Org-Id"] {
            var request = request(.get)
            let field = try #require(HTTPField.Name(alias))
            request.headerFields[field] = "fixture-unverified"
            do {
                _ = try await middleware.intercept(
                    request, body: nil, baseURL: fixtureURL(), operationID: "fixture",
                    next: { request, body, _ in await next.send(request, body: body) }
                )
                Issue.record("Unverified scope header should not be admitted")
            } catch let failure as SessionError {
                #expect(failure == .forbidden)
            }
        }
        let received = await next.requests
        #expect(received.isEmpty)
    }

    private func request(_ method: HTTPRequest.Method) -> HTTPRequest {
        HTTPRequest(method: method, scheme: "https", authority: "fixture.invalid", path: "/fixture")
    }

    private func fixtureURL() throws -> URL {
        try #require(URL(string: "https://fixture.invalid"))
    }
}

private actor TestAuthorization: SessionAuthorizationProviding {
    static let scope = SessionScope(
        userID: "fixture-user", sessionID: "fixture-session", organizationID: "fixture-org",
        personID: "fixture-person", generation: UUID()
    )
    private let first = SessionCredential(
        scope: TestAuthorization.scope,
        accessToken: "fixture-access-one",
        revision: UUID()
    )
    private let second = SessionCredential(
        scope: TestAuthorization.scope,
        accessToken: "fixture-access-two",
        revision: UUID()
    )
    private(set) var refreshes = 0
    private(set) var rejections = 0

    func authorizedCredential(for scope: SessionScope) async throws -> SessionCredential {
        guard scope == Self.scope else { throw SessionError.staleSession }
        return first
    }

    func refreshCredential(after rejected: SessionCredential) async throws -> SessionCredential {
        guard rejected.scope == Self.scope else { throw SessionError.staleSession }
        refreshes += 1
        return second
    }

    func isCurrent(_ scope: SessionScope) async -> Bool {
        scope == Self.scope && rejections == 0
    }

    func rejectCredential(_ rejected: SessionCredential) async {
        rejections += 1
    }
}

private actor TestNext {
    private let statuses: [HTTPResponse.Status]
    private(set) var requests: [HTTPRequest] = []

    init(statuses: [HTTPResponse.Status]) {
        self.statuses = statuses
    }

    func send(_ request: HTTPRequest, body: HTTPBody?) -> (HTTPResponse, HTTPBody?) {
        requests.append(request)
        return (HTTPResponse(status: statuses[min(requests.count - 1, statuses.count - 1)]), nil)
    }
}

import CoreAuth
import CoreObservability
import Foundation
import HTTPTypes
import OpenAPIRuntime

extension NetworkClient {
    /// Internal generated client for anonymous configuration and explicit auth-only operations.
    func generatedClient(
        serverURL: URL,
        accessToken: String? = nil,
        transport: any ClientTransport = LiveTransport.shared,
        middlewares: [any ClientMiddleware] = []
    ) -> Client {
        Client(
            serverURL: serverURL,
            transport: transport,
            middlewares: middlewares + [
                AppIdentityMiddleware(identity: identity),
                GeneratedBearerMiddleware(accessToken: accessToken),
                GeneratedTransportOutcomes(observability: observability),
            ]
        )
    }

    /// A scope-pinned client for authorized feature operations. Never reuse across generations.
    func generatedScopedClient(
        serverURL: URL,
        scope: SessionScope,
        authorization: any SessionAuthorizationProviding,
        transport: any ClientTransport = LiveTransport.shared,
        middlewares: [any ClientMiddleware] = []
    ) -> Client {
        Client(
            serverURL: serverURL,
            transport: transport,
            middlewares: middlewares + [
                AppIdentityMiddleware(identity: identity),
                ScopedAuthMiddleware(scope: scope, authorization: authorization),
                GeneratedTransportOutcomes(observability: observability),
            ]
        )
    }
}

private enum GeneratedRequestHeaders {
    static func prepare(_ request: HTTPRequest, baseURL: URL, token: String?) throws -> HTTPRequest {
        guard baseURL.scheme?.lowercased() == "https" else { throw SessionError.forbidden }
        var request = request
        if let field = HTTPField.Name(RequestIdMiddleware.headerName) {
            if request.headerFields[field].map(RequestIdMiddleware.isValidRequestId) != true {
                request.headerFields[field] = UUID().uuidString
            }
        }
        if let token {
            guard request.headerFields[.authorization] == nil,
                  !token.isEmpty,
                  !token.unicodeScalars.contains(where: {
                      CharacterSet.whitespacesAndNewlines.contains($0) || CharacterSet.controlCharacters.contains($0)
                  })
            else { throw SessionError.forbidden }
            request.headerFields[.authorization] = "Bearer \(token)"
        }
        return request
    }

    static func replacingToken(_ request: HTTPRequest, baseURL: URL, with token: String) throws -> HTTPRequest {
        var request = request
        request.headerFields[.authorization] = nil
        return try prepare(request, baseURL: baseURL, token: token)
    }
}

private struct AppIdentityMiddleware: ClientMiddleware {
    let identity: AppClientIdentity?

    func intercept(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String,
        next: @Sendable (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
    ) async throws -> (HTTPResponse, HTTPBody?) {
        var request = request
        for (name, value) in identity?.headers ?? [] {
            if let field = HTTPField.Name(name) {
                request.headerFields[field] = value
            }
        }
        return try await next(request, body, baseURL)
    }
}

private struct GeneratedBearerMiddleware: ClientMiddleware {
    let accessToken: String?

    func intercept(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String,
        next: @Sendable (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let prepared = try GeneratedRequestHeaders.prepare(request, baseURL: baseURL, token: accessToken)
        return try await next(prepared, body, baseURL)
    }
}

/// Only read requests without a body are retried automatically. No write replay is authorized here.
struct ScopedAuthMiddleware: ClientMiddleware {
    let scope: SessionScope
    let authorization: any SessionAuthorizationProviding

    func intercept(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String,
        next: @Sendable (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
    ) async throws -> (HTTPResponse, HTTPBody?) {
        // The contract has org_id but no authoritative physical workplace header value.
        // Never substitute the organization ID or accept an unverified workplace override.
        for alias in ["X-Workplace-Id", "X-Org-Id"] {
            if let field = HTTPField.Name(alias), request.headerFields[field] != nil {
                throw SessionError.forbidden
            }
        }

        let credential = try await authorization.authorizedCredential(for: scope)
        try await requireCurrent(credential)
        let prepared = try GeneratedRequestHeaders.prepare(request, baseURL: baseURL, token: credential.accessToken)
        let response = try await next(prepared, body, baseURL)
        if response.0.status != .unauthorized {
            // Only a write's own workflow may decide what a late confirmation means. Reads must
            // still belong to the account on screen; an access token expiring meanwhile is fine.
            if request.method == .get || request.method == .head {
                guard await authorization.owns(scope), !Task.isCancelled else { throw SessionError.staleSession }
            }
            return response
        }

        let replacement = try await authorization.refreshCredential(after: credential)
        try await requireCurrent(replacement)
        // Preserve the original write response; an action can only be resubmitted by its own
        // explicitly verified idempotent workflow. A stable key alone does not authorize replay.
        guard body == nil, request.method == .get || request.method == .head else { return response }

        let replay = try GeneratedRequestHeaders.replacingToken(
            prepared,
            baseURL: baseURL,
            with: replacement.accessToken
        )
        let retried = try await next(replay, nil, baseURL)
        if retried.0.status == .unauthorized {
            await authorization.rejectCredential(replacement)
            throw SessionError.unavailable
        }
        try await requireCurrent(replacement)
        return retried
    }

    private func requireCurrent(_ credential: SessionCredential) async throws {
        guard credential.scope == scope, await authorization.isCurrent(scope), !Task.isCancelled else {
            throw SessionError.staleSession
        }
    }
}

/// Innermost generated middleware sees each prepared wire attempt (including
/// an eligible retry). Only fixed safe failure categories and validated IDs leave it.
private struct GeneratedTransportOutcomes: ClientMiddleware {
    let observability: Observability

    func intercept(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String,
        next: @Sendable (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
    ) async throws -> (HTTPResponse, HTTPBody?) {
        do {
            let response = try await next(request, body, baseURL)
            if response.0.status.code >= 400 {
                record(request, response: response.0)
            }
            return response
        } catch {
            if !Task.isCancelled {
                record(request, response: nil)
            }
            throw error
        }
    }

    private func record(_ request: HTTPRequest, response: HTTPResponse?) {
        let field = HTTPField.Name(RequestIdMiddleware.headerName)
        let responseID = field.flatMap { response?.headerFields[$0] }
        let requestID = field.flatMap { request.headerFields[$0] }
        let safeID = [responseID, requestID].compactMap(\.self).first(where: RequestIdMiddleware.isValidRequestId)
        observability.recordHTTPFailure(
            GeneratedOutcomeError(),
            requestId: safeID,
            method: request.method.rawValue,
            statusCode: response?.status.code
        )
    }
}

private struct GeneratedOutcomeError: Error {}

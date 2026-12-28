import CoreAuth
import Foundation
import HTTPTypes
import OpenAPIRuntime

extension LiveAPI {
    /// A package-internal copy for specific feature admissions; never changes the original session owner.
    func locallyAdmitted(_ permits: @escaping @MainActor @Sendable () -> Bool) -> LiveAPI {
        let admission = LocalAdmission(permits: permits)
        return LiveAPI(
            serverURL: serverURL, network: network,
            authorization: LocalAdmissionAuthorization(base: authorization, admission: admission),
            transport: LocalAdmissionTransport(base: transport, admission: admission)
        )
    }
}

/// A feature-local admission, never a replacement for the existing credential or actor checks.
private struct LocalAdmission: Sendable {
    let permits: @MainActor @Sendable () -> Bool

    func allows() async -> Bool {
        guard !Task.isCancelled else { return false }
        return await permits()
    }

    func require() async throws {
        guard await allows() else { throw SessionError.staleSession }
    }
}

/// A late 401 cannot start a refresh or repeat an existing operation after local admission ends.
private struct LocalAdmissionAuthorization: SessionAuthorizationProviding {
    let base: any SessionAuthorizationProviding
    let admission: LocalAdmission

    func authorizedCredential(for scope: SessionScope) async throws -> SessionCredential {
        try await admission.require()
        let credential = try await base.authorizedCredential(for: scope)
        try await admission.require()
        return credential
    }

    func refreshCredential(after rejected: SessionCredential) async throws -> SessionCredential {
        try await admission.require()
        let credential = try await base.refreshCredential(after: rejected)
        try await admission.require()
        return credential
    }

    func isCurrent(_ scope: SessionScope) async -> Bool {
        guard await admission.allows(), await base.isCurrent(scope) else { return false }
        return await admission.allows()
    }

    func owns(_ scope: SessionScope) async -> Bool {
        guard await admission.allows(), await base.owns(scope) else { return false }
        return await admission.allows()
    }

    func prepareRead(for scope: SessionScope) async -> Bool {
        guard await admission.allows(), await base.prepareRead(for: scope) else { return false }
        return await admission.allows()
    }

    func rejectCredential(_ rejected: SessionCredential) async {
        // Keep the ordinary owner's local rejection of a credential used by an admitted request.
        await base.rejectCredential(rejected)
    }
}

/// Last request boundary, including a generated read replay or LiveAPI's write retry.
/// Let the original response finish unchanged; the feature owning it decides whether to publish.
private struct LocalAdmissionTransport: ClientTransport {
    let base: any ClientTransport
    let admission: LocalAdmission

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        try await admission.require()
        return try await base.send(request, body: body, baseURL: baseURL, operationID: operationID)
    }
}

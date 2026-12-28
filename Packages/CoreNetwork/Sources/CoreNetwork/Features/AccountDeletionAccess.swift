import CoreAuth
import Foundation
import HTTPTypes
import OpenAPIRuntime

/// The only two things account deletion needs from the server. Whoever holds this can do nothing else.
public struct AccountDeletionAccess: Sendable {
    public let state: @Sendable () async -> Result<AccountDeletionState, APIProblem>
    public let delete: @Sendable (_ key: UUID) async -> Result<AccountDeletionReceipt, APIProblem>
}

public extension LiveAPI {
    func accountDeletion(_ scope: SessionScope) -> AccountDeletionAccess {
        AccountDeletionAccess(
            state: { await accountDeletionState(scope) },
            delete: { key in await deleteAccount(scope, key: key) }
        )
    }

    /// The root-owned active sheet has a shorter, local workspace admission than the session itself.
    /// Preserve the original generated operation and actor; fence credential work and every wire
    /// attempt without discarding an already received successful deletion receipt.
    func accountDeletion(
        _ scope: SessionScope, whileAdmitted: @escaping @MainActor @Sendable () -> Bool
    ) -> AccountDeletionAccess {
        let admission = DeletionAdmission(permits: whileAdmitted)
        let guarded = LiveAPI(
            serverURL: serverURL, network: network,
            authorization: DeletionAuthorization(base: authorization, admission: admission),
            transport: DeletionTransport(base: transport, admission: admission)
        )
        return guarded.accountDeletion(scope)
    }

    /// For a person whose workspace is suspended. The server refuses them everything but this.
    func suspendedAccountDeletion(
        _ lease: SuspendedAccountLease, authorization: any SuspendedAccountAuthorizing
    ) -> AccountDeletionAccess {
        AccountDeletionAccess(
            state: {
                let result = await send(lease, authorization) { client in
                    try await AccountDeletionState(client.getAccountDeletionState().ok.body.json.data)
                }
                // An answer for an account that has since been signed out is not shown.
                guard await authorization.holds(lease), !Task.isCancelled else { return .failure(.init(.signedOut)) }
                return result
            },
            delete: { key in
                await send(lease, authorization) { client in
                    let data = try await client.deleteOwnAccount(
                        headers: .init(Idempotency_hyphen_Key: key.uuidString.lowercased()),
                        body: .json(.init(confirm: .DELETE))
                    ).ok.body.json.data
                    return AccountDeletionReceipt(removes: data.removes, keeps: data.keeps)
                }
            }
        )
    }

    /// One send, and one more after a refused token: the server did nothing with the first.
    private func send<Value: Sendable>(
        _ lease: SuspendedAccountLease,
        _ authorization: any SuspendedAccountAuthorizing,
        _ operation: (Client) async throws -> Value
    ) async -> Result<Value, APIProblem> {
        do {
            let credential = try await authorization.deletionCredential(for: lease)
            do {
                return try await .success(operation(client(credential)))
            } catch {
                guard APIProblem(error).kind == .signedOut else { throw error }
                let renewed = try await authorization.refreshDeletionCredential(after: credential)
                return try await .success(operation(client(renewed)))
            }
        } catch {
            return .failure(APIProblem(error))
        }
    }

    private func client(_ credential: SuspendedDeletionCredential) -> Client {
        network.generatedClient(
            serverURL: serverURL, accessToken: credential.accessToken,
            transport: transport, middlewares: [ProblemMiddleware()]
        )
    }
}

/// A feature-local admission, never a replacement for the existing credential or actor checks.
private struct DeletionAdmission: Sendable {
    let permits: @MainActor @Sendable () -> Bool

    func allows() async -> Bool {
        guard !Task.isCancelled else { return false }
        return await permits()
    }

    func require() async throws {
        guard await allows() else { throw SessionError.staleSession }
    }
}

/// This copy is used only by the root-owned active deletion access. In particular a late 401
/// cannot start a refresh or an idempotent replay after the local sheet loses its admission.
private struct DeletionAuthorization: SessionAuthorizationProviding {
    let base: any SessionAuthorizationProviding
    let admission: DeletionAdmission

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

/// Last request boundary, including the generated middleware's read replay and LiveAPI's write retry.
/// Let an original, already admitted response finish unchanged; the deletion flow owns its outcome.
private struct DeletionTransport: ClientTransport {
    let base: any ClientTransport
    let admission: DeletionAdmission

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        try await admission.require()
        return try await base.send(request, body: body, baseURL: baseURL, operationID: operationID)
    }
}

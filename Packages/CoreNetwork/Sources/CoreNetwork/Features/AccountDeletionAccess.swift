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
        locallyAdmitted(whileAdmitted).accountDeletion(scope)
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

import CoreAuth
import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

private final class Store: RefreshCredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var value: String?

    init(_ value: String?) {
        self.value = value
    }

    func read() throws -> String? {
        lock.withLock { value }
    }

    func write(_ refreshToken: String) throws {
        lock.withLock { value = refreshToken }
    }

    func clear() throws {
        lock.withLock { value = nil }
    }
}

@MainActor
@Suite("Account deletion while suspended")
struct SuspendedDeletionModelTests {
    @Test func aLostAnswerEndsWithProbablyDeletedNotAGuessedReceipt() async throws {
        let server = PreviewServer()
        let connection = try #require(ServerConnection.preview(server))
        let session = AuthSession(
            store: Store(PreviewPerson.suspended.refreshCredential), transport: connection.sessionTransport
        )
        _ = await session.restore()
        let lease = try #require(await session.suspendedAccount())
        let access = connection.api(authorization: session)
            .suspendedAccountDeletion(lease, authorization: session)
        let flow = AccountDeletionFlow(access: access) { _ in }
        let model = flow.model
        await model.load()
        model.typed = "DELETE"
        await server.failNext("/v1/account/deletion", .answerLost)
        await model.submit()
        #expect(model.isUnconfirmed && flow.holdsOutcome)
        await model.check()
        #expect(model.isProbablyDeleted && flow.holdsOutcome)
        #expect(model.receipt == nil)
        #expect(await session.state() == .signedOut)
        #expect(await server.writeKeys.count == 1, "a check never asks to delete")
    }
}

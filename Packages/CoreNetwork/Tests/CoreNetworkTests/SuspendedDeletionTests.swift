import CoreAuth
@testable import CoreNetwork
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

private final class Clock: @unchecked Sendable {
    private let lock = NSLock()
    private var value = Date()

    func now() -> Date {
        lock.withLock { value }
    }

    func advance(_ seconds: TimeInterval) {
        lock.withLock { value += seconds }
    }
}

private struct Suspended {
    let server = PreviewServer()
    let clock = Clock()
    let session: AuthSession
    let api: LiveAPI
    let lease: SuspendedAccountLease
    let access: AccountDeletionAccess

    init() async throws {
        let connection = try #require(ServerConnection.preview(server))
        let clock = clock
        session = AuthSession(
            store: Store(PreviewPerson.suspended.refreshCredential), transport: connection.sessionTransport,
            now: { clock.now() }
        )
        #expect(await session.restore() == .refused(.workspaceSuspended))
        api = connection.api(authorization: session)
        lease = try #require(await session.suspendedAccount())
        access = api.suspendedAccountDeletion(lease, authorization: session)
    }

    func count(_ request: String) async -> Int {
        await server.requests.filter { $0 == request }.count
    }
}

@Suite("Deleting a suspended account")
struct SuspendedDeletionTests {
    @Test func theyCanReadAndDeleteAndNothingElseIsEverAsked() async throws {
        let me = try await Suspended()
        #expect(try await me.access.state().get().block == nil)
        #expect(try await me.access.delete(UUID()).get().keeps.contains("payroll"))
        #expect(await me.session.state() == .refused(.workspaceSuspended))
        let allowed: Set = [
            "GET /v1/config", "POST /v1/auth/refresh", "GET /v1/session", "GET /v1/account/deletion",
            "POST /v1/account/deletion",
        ]
        #expect(await Set(me.server.requests).isSubset(of: allowed))
    }

    @Test func theCredentialOpensNoOtherRoute() async throws {
        let me = try await Suspended()
        let guessed = SessionScope(
            userID: PreviewPerson.suspended.userID, sessionID: "s", organizationID: "o", personID: "p",
            generation: UUID()
        )
        await #expect(throws: SessionError.forbidden) { try await me.session.authorizedCredential(for: guessed) }
        #expect(await me.session.challengeCredential() == nil)
        let sent = await me.server.requests.count
        #expect(await me.api.accountSessions(guessed).failure != nil)
        #expect(await me.server.requests.count == sent, "nothing leaves without an authorized scope")
    }

    @Test func anExpiredTokenIsRenewedOnceAndNoWorkspaceAppears() async throws {
        let me = try await Suspended()
        let seen = await me.session.stateChanges()
        me.clock.advance(3601)
        async let first = me.access.state()
        async let second = me.access.state()
        _ = try await (first.get(), second.get())
        #expect(await me.count("POST /v1/auth/refresh") == 2, "one at launch and one for both calls")
        #expect(await me.count("GET /v1/session") == 1, "renewing does not ask for a workspace")
        _ = await me.session.signOut()
        var states: [SessionState] = []
        for await state in seen {
            states.append(state)
            if state == .signedOut {
                break
            }
        }
        #expect(states == [.refused(.workspaceSuspended), .signedOut])
    }

    @Test func aRefusedTokenIsRenewedAndTheSameRequestSentAgain() async throws {
        let me = try await Suspended()
        await me.server.failNext("/v1/account/deletion", .refused(status: 401, code: "unauthenticated"))
        _ = try await me.access.delete(UUID()).get()
        let keys = await me.server.writeKeys
        #expect(keys.count == 2 && Set(keys).count == 1)
    }

    @Test func aRefreshWithoutAnAnswerChangesNothing() async throws {
        let me = try await Suspended()
        me.clock.advance(3601)
        await me.server.failNext("/v1/auth/refresh", .offline)
        #expect(await me.access.state().failure?.kind == .unreachable)
        #expect(await me.session.state() == .refused(.workspaceSuspended))
        me.clock.advance(6)
        _ = try await me.access.state().get()
    }

    @Test(arguments: ["founder", "last_admin", "last_member"])
    func theServerSaysWhyItCannotBeDeleted(reason: String) async throws {
        let me = try await Suspended()
        await me.server.blockDeletion(reason, for: .suspended)
        #expect(try await me.access.state().get().block != nil)
        #expect(await me.access.delete(UUID()).failure?.kind == .conflict)
    }

    @Test func signingOutOrSigningInAgainEndsTheAccess() async throws {
        let out = try await Suspended()
        _ = await out.session.signOut()
        let sent = await out.server.requests.count
        #expect(await out.access.state().failure?.kind == .signedOut)
        #expect(await out.access.delete(UUID()).failure?.kind == .signedOut)
        #expect(await out.server.requests.count == sent)

        let other = try await Suspended()
        _ = try await other.session.beginAuthentication()
        #expect(await !(other.session.holds(other.lease)))
        #expect(await other.access.delete(UUID()).failure?.kind == .signedOut)
    }

    @Test func aRetryThatIsStillSuspendedKeepsTheSameAccess() async throws {
        let me = try await Suspended()
        _ = await me.session.revalidate()
        #expect(await me.session.suspendedAccount() == me.lease)
        _ = try await me.access.state().get()
    }

    @Test(arguments: ["workspace_denied", "pending_signup"])
    func noOtherRefusalGivesTheAccess(code: String) async throws {
        let server = PreviewServer()
        let connection = try #require(ServerConnection.preview(server))
        let session = AuthSession(
            store: Store(PreviewPerson.employee.refreshCredential), transport: connection.sessionTransport
        )
        await server.failNext("/v1/session", .refused(status: 403, code: code))
        _ = await session.restore()
        #expect(await session.suspendedAccount() == nil)
    }
}

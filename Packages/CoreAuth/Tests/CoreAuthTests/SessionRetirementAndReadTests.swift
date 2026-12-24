@testable import CoreAuth
import Foundation
import Testing

struct SessionRetirementAndReadTests {
    @Test func expiredReadPreflightRenewsJustOnceForConcurrentReaders() async throws {
        let clock = TestClock()
        let gate = TestRefreshGate()
        let service = TestSessionService(gate: gate)
        let store = TestRefreshStore()
        let session = AuthSession(store: store, transport: service, now: { clock.read() })
        let scope = try await establish(session)
        clock.advance(by: Double(SessionOwnerTests.firstTokens.expiresIn + 1))
        let expired = await session.isCurrent(scope)
        #expect(!expired)
        let first = Task { await session.prepareRead(for: scope) }
        let second = Task { await session.prepareRead(for: scope) }
        await gate.waitUntilStarted()
        await gate.open()
        let firstReady = await first.value
        let secondReady = await second.value
        let calls = await service.refreshCalls
        #expect(firstReady && secondReady)
        #expect(calls == 1)
    }

    @Test func expiryDuringSessionValidationDoesNotAdmitOrSaveAccess() async throws {
        let clock = TestClock()
        let gate = TestRefreshGate()
        let store = TestRefreshStore()
        let session = AuthSession(
            store: store, transport: TestSessionService(validationGate: gate), now: { clock.read() }
        )
        let validating = Task { try await establish(session) }
        await gate.waitUntilStarted()
        clock.advance(by: Double(SessionOwnerTests.firstTokens.expiresIn + 1))
        await gate.open()
        do {
            _ = try await validating.value
            Issue.record("Expired candidate must not be admitted")
        } catch let error as SessionError {
            #expect(error == .unavailable)
        }
        let state = await session.state()
        #expect(state == .unavailable)
        #expect(try store.read() == nil)
    }

    @Test func failedDeleteLeavesNonCredentialMarkerAndBlocksFreshActorRestore() async throws {
        let store = TestRefreshStore()
        let service = TestSessionService()
        let session = AuthSession(store: store, transport: service)
        _ = try await establish(session)
        store.failClears()
        let signedOut = await session.signOut()
        #expect(signedOut == .unavailable)
        #expect(try store.read() == LocalSessionRetirement.marker)
        let marker = SessionTokens(accessToken: "synthetic", refreshToken: LocalSessionRetirement.marker, expiresIn: 1)
        #expect(!marker.isValid)
        let fresh = AuthSession(store: store, transport: service)
        let restored = await fresh.restore()
        let calls = await service.refreshCalls
        #expect(restored == .unavailable && calls == 0)
        let pending = await fresh.requiresLocalCleanup()
        #expect(pending)
        store.allowClears()
        let retried = await fresh.signOut()
        #expect(retried == .signedOut)
        #expect(try store.read() == nil)
    }

    @Test func markerAndDeletionFailureCannotClaimDurableCleanup() async throws {
        let store = TestRefreshStore()
        let service = TestSessionService()
        let session = AuthSession(store: store, transport: service)
        let scope = try await establish(session)
        store.failWrites()
        store.failClears()
        let signedOut = await session.signOut()
        let current = await session.isCurrent(scope)
        let restored = await session.restore()
        #expect(signedOut == .unavailable && !current && restored == .unavailable)
        #expect(try store.read() == SessionOwnerTests.firstTokens.refreshToken)
    }

    private func establish(_ session: AuthSession) async throws -> SessionScope {
        let attempt = try await session.beginAuthentication()
        let state = try await session.establish(
            SessionOwnerTests.firstTokens, expectedUserID: SessionOwnerTests.context.userID, attempt: attempt
        )
        guard case let .authorized(scope) = state else { throw SessionError.invalidResponse }
        return scope
    }
}

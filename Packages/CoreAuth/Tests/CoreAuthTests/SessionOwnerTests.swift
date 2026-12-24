@testable import CoreAuth
import Foundation
import Testing

struct SessionOwnerTests {
    @Test func signInValidatesServerContextBeforePublishingAndStoresOnlyRefresh() async throws {
        let store = TestRefreshStore()
        let service = TestSessionService()
        let session = AuthSession(store: store, transport: service)
        let scope = try await establish(session)
        #expect(scope.userID == "fixture-user")
        #expect(scope.organizationID == "fixture-org")
        #expect(scope.personID == "fixture-person")
        let current = await session.isCurrent(scope)
        let credential = try await session.authorizedCredential(for: scope)
        let stored = try store.read()
        #expect(current)
        #expect(credential.accessToken == "access-fixture-one")
        #expect(stored == "refresh-fixture-one")
        #expect(!String(reflecting: credential).contains(credential.accessToken))
    }

    @Test func concurrentUnauthorizedRenewalsShareOneRotation() async throws {
        let gate = TestRefreshGate()
        let store = TestRefreshStore()
        let service = TestSessionService(gate: gate)
        let session = AuthSession(store: store, transport: service)
        let scope = try await establish(session)
        let old = try await session.authorizedCredential(for: scope)
        let callers = (0 ..< 10).map { _ in
            Task { try await session.refreshCredential(after: old) }
        }
        await gate.waitUntilStarted()
        await gate.open()
        var credentials: [SessionCredential] = []
        for caller in callers {
            try await credentials.append(caller.value)
        }
        let first = try #require(credentials.first)
        #expect(credentials.count == 10)
        #expect(credentials.allSatisfy { $0.scope == scope && $0.revision == first.revision })
        #expect(first.revision != old.revision)
        #expect(first.accessToken == "access-fixture-two")
        let late = try await session.refreshCredential(after: old)
        let calls = await service.refreshCalls
        let stored = try store.read()
        #expect(late.revision == first.revision)
        #expect(calls == 1)
        #expect(stored == "refresh-fixture-two")
    }

    @Test func transientFailureFailsOneRequestAndKeepsTheScope() async throws {
        let clock = TestClock()
        let store = TestRefreshStore()
        let service = TestSessionService(refreshResult: .failure(.rateLimited))
        let session = AuthSession(store: store, transport: service, now: { clock.read() })
        let scope = try await establish(session)
        let old = try await session.authorizedCredential(for: scope)
        await expectError(.rateLimited) { _ = try await session.refreshCredential(after: old) }
        let stored = try store.read()
        let valid = await session.isCurrent(scope)
        let state = await session.state()
        #expect(stored == "refresh-fixture-one")
        #expect(!valid, "the rejected token is not usable")
        #expect(state == .authorized(scope), "the pages and their drafts stay")
        await expectError(.rateLimited) { _ = try await session.authorizedCredential(for: scope) }
        let before = await service.refreshCalls
        #expect(before == 1, "no request leaves during the pause")
        clock.advance(by: 31)
        await service.setRefreshResult(.success(Self.rotatedTokens))
        let renewed = try await session.authorizedCredential(for: scope)
        #expect(renewed.accessToken == Self.rotatedTokens.accessToken)
        #expect(await session.state() == .authorized(scope))
        let finalCalls = await service.refreshCalls
        #expect(finalCalls == 2)
    }

    @Test func confirmedInvalidRefreshClearsCredentialAndSignsOut() async throws {
        let store = TestRefreshStore()
        let service = TestSessionService(refreshResult: .failure(.invalidRefresh))
        let session = AuthSession(store: store, transport: service)
        let scope = try await establish(session)
        let old = try await session.authorizedCredential(for: scope)
        await expectError(.signedOut) { _ = try await session.refreshCredential(after: old) }
        let stored = try store.read()
        let state = await session.state()
        let valid = await session.isCurrent(scope)
        #expect(stored == nil)
        #expect(state == .signedOut)
        #expect(!valid)
    }

    @Test func signOutWhileRefreshIsInFlightDiscardsLateRotation() async throws {
        let gate = TestRefreshGate()
        let store = TestRefreshStore()
        let service = TestSessionService(gate: gate)
        let session = AuthSession(store: store, transport: service)
        let scope = try await establish(session)
        let old = try await session.authorizedCredential(for: scope)
        let pending = Task { try await session.refreshCredential(after: old) }
        await gate.waitUntilStarted()
        let state = await session.signOut()
        #expect(state == .signedOut)
        await gate.open()
        await expectError(.staleSession) { _ = try await pending.value }
        let stored = try store.read()
        let valid = await session.isCurrent(scope)
        #expect(stored == nil)
        #expect(!valid)
        let after = await session.restore()
        #expect(after == .signedOut)
    }

    @Test func foreignOrganizationDuringRotationRemovesBothCredentials() async throws {
        let service = TestSessionService(rotatedContext: .success(SessionContext(
            userID: "fixture-user", sessionID: "fixture-session", organizationID: "foreign-org",
            personID: "fixture-person", isActive: true
        )))
        let store = TestRefreshStore()
        let session = AuthSession(store: store, transport: service)
        let scope = try await establish(session)
        let old = try await session.authorizedCredential(for: scope)
        await expectError(.forbidden) { _ = try await session.refreshCredential(after: old) }
        let stored = try store.read()
        let valid = await session.isCurrent(scope)
        let state = await session.state()
        #expect(stored == nil)
        #expect(!valid)
        #expect(state == .signedOut)
        _ = await session.signOut()
        let remotelyRevoked = await service.signedOutTokens
        #expect(remotelyRevoked.isEmpty)
    }

    @Test func staleSignInAttemptCannotResurrectAccountAfterSignOut() async throws {
        let store = TestRefreshStore()
        let session = AuthSession(store: store, transport: TestSessionService())
        let old = try await session.beginAuthentication()
        _ = await session.signOut()
        let current = try await session.beginAuthentication()
        await expectError(.staleSession) {
            _ = try await session.establish(Self.firstTokens, expectedUserID: "fixture-user", attempt: old)
        }
        let result = try await session.establish(Self.firstTokens, expectedUserID: "fixture-user", attempt: current)
        guard case .authorized = result else {
            Issue.record("New authentication attempt should succeed")
            return
        }
        let oldValid = await session.isCurrent(old)
        #expect(!oldValid)
    }
}

extension SessionOwnerTests {
    @Test func restoreResolvesIdentityAndPersistsRotation() async throws {
        let store = TestRefreshStore(initial: "refresh-fixture-one")
        let service = TestSessionService()
        let session = AuthSession(store: store, transport: service)
        let state = await session.restore()
        guard case let .authorized(scope) = state else {
            Issue.record("Authorized restore expected")
            return
        }
        #expect(scope.organizationID == "fixture-org")
        let stored = try store.read()
        let calls = await service.refreshCalls
        #expect(stored == "refresh-fixture-two")
        #expect(calls == 1)
    }

    @Test func stateChangesPublishRevocationTriggeredByFeatureRenewal() async throws {
        let store = TestRefreshStore()
        let service = TestSessionService(refreshResult: .failure(.invalidRefresh))
        let session = AuthSession(store: store, transport: service)
        let stream = await session.stateChanges()
        var iterator = stream.makeAsyncIterator()
        let initial = await iterator.next()
        #expect(initial == .signedOut)
        let attempt = try await session.beginAuthentication()
        let validating = await iterator.next()
        #expect(validating == .validating)
        let state = try await session.establish(Self.firstTokens, expectedUserID: "fixture-user", attempt: attempt)
        let published = await iterator.next()
        #expect(published == state)
        guard case let .authorized(scope) = state else {
            Issue.record("Expected authorized fixture")
            return
        }
        let old = try await session.authorizedCredential(for: scope)
        await expectError(.signedOut) { _ = try await session.refreshCredential(after: old) }
        let revoked = await iterator.next()
        #expect(revoked == .signedOut)
        let valid = await session.isCurrent(scope)
        #expect(!valid)
    }

    @Test func stateChangesNeverCoalesceTheRequiredValidationClear() async throws {
        let session = AuthSession(store: TestRefreshStore(), transport: TestSessionService())
        let scope = try await establish(session)
        let stream = await session.stateChanges()
        // Complete the revalidation before consuming anything from the stream.
        let recovered = await session.revalidate()
        var iterator = stream.makeAsyncIterator()
        let initial = await iterator.next()
        let intermediate = await iterator.next()
        let final = await iterator.next()
        #expect(initial == .authorized(scope))
        #expect(intermediate == .validating)
        #expect(final == recovered)
        guard case let .authorized(newScope) = recovered else {
            Issue.record("Expected active revalidation")
            return
        }
        #expect(newScope.generation != scope.generation)
        let oldValid = await session.isCurrent(scope)
        #expect(!oldValid)
    }

    @Test func staleRestoreCannotRetireANewerAuthenticationAttempt() async throws {
        let gate = TestRefreshGate()
        let store = TestRefreshStore(initial: "refresh-fixture-one")
        let service = TestSessionService(gate: gate)
        let session = AuthSession(store: store, transport: service)
        let pending = Task { await session.restore() }
        await gate.waitUntilStarted()
        let attempt = try await session.beginAuthentication()
        await gate.open()
        _ = await pending.value
        let valid = await session.isCurrent(attempt)
        #expect(valid)
        let state = try await session.establish(Self.firstTokens, expectedUserID: "fixture-user", attempt: attempt)
        guard case .authorized = state else {
            Issue.record("Stale restore must not invalidate a newer attempt")
            return
        }
        let saved = try store.read()
        #expect(saved == "refresh-fixture-one")
    }

    @Test func challengeOnlyCredentialCannotAuthorizeFeatureReadsAndExpiresOnSignOut() async throws {
        let store = TestRefreshStore()
        let service = TestSessionService(initialContext: .failure(.needsMFA))
        let session = AuthSession(store: store, transport: service)
        let attempt = try await session.beginAuthentication()
        let result = try await session.establish(Self.firstTokens, expectedUserID: "fixture-user", attempt: attempt)
        #expect(result == .needsMFA)
        let rawChallenge = await session.challengeCredential()
        let challenge = try #require(rawChallenge)
        #expect(challenge.expectedUserID == "fixture-user")
        let stored = try store.read()
        #expect(stored == nil)
        _ = await session.signOut()
        await expectError(.staleSession) {
            _ = try await session.establish(Self.rotatedTokens, expectedUserID: challenge.expectedUserID,
                                            attempt: challenge.attempt)
        }
        let noChallenge = await session.challengeCredential()
        #expect(noChallenge == nil)
    }

    @Test func failedStorageCannotPublishAuthorizedState() async throws {
        let store = TestRefreshStore()
        store.failWrites()
        let session = AuthSession(store: store, transport: TestSessionService())
        let attempt = try await session.beginAuthentication()
        await expectError(.storageUnavailable) {
            _ = try await session.establish(Self.firstTokens, expectedUserID: "fixture-user", attempt: attempt)
        }
        let state = await session.state()
        #expect(state == .unavailable)
    }

    @Test func failedClearRetiresAccessAndBlocksRestoreInProcess() async throws {
        let store = TestRefreshStore()
        let session = AuthSession(store: store, transport: TestSessionService())
        let scope = try await establish(session)
        store.failClears()
        let result = await session.signOut()
        #expect(result == .unavailable)
        let valid = await session.isCurrent(scope)
        #expect(!valid)
        let restored = await session.restore()
        #expect(restored == .unavailable)
    }

    @Test func existentialRejectionRetiresOnlyTheCurrentCredentialAndPublishesScopeLoss() async throws {
        let store = TestRefreshStore()
        let session = AuthSession(store: store, transport: TestSessionService())
        let scope = try await establish(session)
        let authorization: any SessionAuthorizationProviding = session
        let stream = await session.stateChanges()
        var iterator = stream.makeAsyncIterator()
        let initial = await iterator.next()
        #expect(initial == .authorized(scope))

        let old = try await authorization.authorizedCredential(for: scope)
        let replacement = try await authorization.refreshCredential(after: old)
        await authorization.rejectCredential(old)
        let afterStale = await authorization.isCurrent(scope)
        let retained = try await authorization.authorizedCredential(for: scope)
        #expect(afterStale)
        #expect(retained.revision == replacement.revision)

        await authorization.rejectCredential(replacement)
        let state = await session.state()
        let valid = await authorization.isCurrent(scope)
        let saved = try store.read()
        #expect(state == .unavailable)
        #expect(!valid)
        #expect(saved == Self.rotatedTokens.refreshToken)
        // Do not hang a failing test waiting for an event the incorrect owner never emitted.
        guard state == .unavailable else { return }
        let revoked = await iterator.next()
        #expect(revoked == .unavailable)
        await expectError(.unavailable) {
            _ = try await authorization.authorizedCredential(for: scope)
        }
    }

    @Test func secondRejectedAccessRetainsRefreshButRetiresScope() async throws {
        let store = TestRefreshStore()
        let session = AuthSession(store: store, transport: TestSessionService())
        let scope = try await establish(session)
        let old = try await session.authorizedCredential(for: scope)
        let replacement = try await session.refreshCredential(after: old)
        await session.rejectCredential(replacement)
        let stored = try store.read()
        let state = await session.state()
        let valid = await session.isCurrent(scope)
        #expect(stored == "refresh-fixture-two")
        #expect(state == .unavailable)
        #expect(!valid)
    }
}

extension SessionOwnerTests {
    static let firstTokens = SessionTokens(
        accessToken: "access-fixture-one", refreshToken: "refresh-fixture-one", expiresIn: 300
    )
    static let rotatedTokens = SessionTokens(
        accessToken: "access-fixture-two", refreshToken: "refresh-fixture-two", expiresIn: 300
    )
    static let context = SessionContext(
        userID: "fixture-user", sessionID: "fixture-session", organizationID: "fixture-org",
        personID: "fixture-person", isActive: true
    )

    private func establish(_ session: AuthSession) async throws -> SessionScope {
        let attempt = try await session.beginAuthentication()
        let state = try await session.establish(Self.firstTokens, expectedUserID: "fixture-user", attempt: attempt)
        guard case let .authorized(scope) = state else {
            Issue.record("Expected authorized session")
            throw SessionError.unavailable
        }
        return scope
    }

    private func expectError(_ expected: SessionError, _ action: () async throws -> Void) async {
        do {
            try await action()
            Issue.record("Expected session error")
        } catch let error as SessionError {
            #expect(error == expected)
        } catch {
            Issue.record("Unexpected error type; omitted details")
        }
    }
}

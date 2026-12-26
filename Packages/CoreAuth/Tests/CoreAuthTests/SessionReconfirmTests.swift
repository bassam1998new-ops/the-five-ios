@testable import CoreAuth
import Foundation
import Testing

@Suite("Session refusal, reconfirmation and sign-out")
struct SessionReconfirmTests {
    private static let authority = SessionAuthority(
        organizationName: "Fixture", employeeID: nil, sections: ["people"], reaches: ["people": .all], revision: 1
    )

    private func signedIn(
        _ service: ScriptedSessionService, store: TestRefreshStore = TestRefreshStore(), clock: TestClock = TestClock()
    ) async throws -> (AuthSession, SessionState) {
        let session = AuthSession(store: store, transport: service, now: { clock.read() })
        let attempt = try await session.beginAuthentication()
        let state = try await session.establish(
            SessionOwnerTests.firstTokens, expectedUserID: "fixture-user", attempt: attempt
        )
        return (session, state)
    }

    @Test func authorityBelongsOnlyToThePublishedScope() async throws {
        let service = ScriptedSessionService(context: .fixture(authority: Self.authority))
        let (session, state) = try await signedIn(service)
        guard case let .authorized(scope) = state else { Issue.record("Authorized expected"); return }
        #expect(await session.authority(for: scope) == Self.authority)
        await session.signOut()
        #expect(await session.authority(for: scope) == nil)
    }

    @Test func suspendedOrRefusedWorkspaceIsNotShownAsAnOutage() async throws {
        let suspended = ScriptedSessionService(context: .fixture(isActive: false))
        let session = AuthSession(store: TestRefreshStore(), transport: suspended)
        let attempt = try await session.beginAuthentication()
        _ = try? await session.establish(SessionOwnerTests.firstTokens, attempt: attempt)
        #expect(await session.state() == .refused(.workspaceSuspended))

        let incomplete = ScriptedSessionService(context: .fixture())
        await incomplete.setSession(.failure(.refused(.signupIncomplete)))
        let other = AuthSession(store: TestRefreshStore(), transport: incomplete)
        let second = try await other.beginAuthentication()
        _ = try? await other.establish(SessionOwnerTests.firstTokens, attempt: second)
        #expect(await other.state() == .refused(.signupIncomplete))
    }

    @Test func reconfirmKeepsTheSameScopeWhenNothingChangedOrTheServerIsQuiet() async throws {
        let service = ScriptedSessionService(context: .fixture(authority: Self.authority))
        let (session, state) = try await signedIn(service)
        #expect(await session.reconfirm())
        #expect(await session.state() == state)
        await service.setSession(.failure(.unavailable))
        #expect(await !session.reconfirm())
        #expect(await session.state() == state)
    }

    @Test func reconfirmRetiresTheScopeWhenPermissionsChange() async throws {
        let service = ScriptedSessionService(context: .fixture(authority: Self.authority))
        let (session, state) = try await signedIn(service)
        let reduced = SessionAuthority(
            organizationName: "Fixture", employeeID: nil, sections: [], reaches: [:], revision: 2
        )
        await service.setSession(.success(.fixture(authority: reduced)))
        #expect(await !session.reconfirm())
        let next = await session.state()
        #expect(next != state)
        guard case let .authorized(scope) = next else { Issue.record("Authorized expected"); return }
        #expect(await session.authority(for: scope) == reduced)
    }

    @Test func aTokenRotationWithUnchangedAuthorityKeepsScopeButChangedAuthorityRetiresIt() async throws {
        let clock = TestClock()
        let admission = HRSpaceAdmission(managementHome: true, employee: .limited)
        let original = SessionAuthority(
            organizationName: "Fixture", employeeID: nil, sections: ["home"], reaches: ["home": .mine],
            revision: 1, membershipGeneration: 7, hrSpaces: admission
        )
        let service = ScriptedSessionService(context: .fixture(authority: original))
        let (session, state) = try await signedIn(service, clock: clock)
        guard case let .authorized(before) = state else {
            Issue.record("Expected initial authorized scope")
            return
        }
        clock.advance(by: 100_000)
        #expect(await session.prepareRead(for: before), "same authority, same scope")
        #expect(await session.state() == state)

        let revoked = SessionAuthority(
            organizationName: "Fixture", employeeID: nil, sections: ["home"], reaches: ["home": .mine],
            revision: 1, membershipGeneration: 7, hrSpaces: HRSpaceAdmission(managementHome: true, employee: .none)
        )
        await service.setSession(.success(.fixture(authority: revoked)))
        clock.advance(by: 100_000)
        #expect(await !session.prepareRead(for: before), "a rotated token cannot be used with the retired scope")
        guard case let .authorized(after) = await session.state() else {
            Issue.record("Expected verified replacement scope")
            return
        }
        #expect(after.generation != before.generation)
        #expect(await !session.owns(before))
        #expect(await session.owns(after))
        #expect(await session.authority(for: before) == nil)
        #expect(await session.authority(for: after) == revoked)
    }

    @Test func membershipGenerationAloneRetiresTheScope() async throws {
        let admission = HRSpaceAdmission(managementHome: true, employee: .limited)
        let first = SessionAuthority(
            organizationName: "Fixture", employeeID: nil, sections: ["home"], reaches: ["home": .mine],
            revision: 1, membershipGeneration: 7, hrSpaces: admission
        )
        let service = ScriptedSessionService(context: .fixture(authority: first))
        let (session, state) = try await signedIn(service)
        let replacement = SessionAuthority(
            organizationName: "Fixture", employeeID: nil, sections: ["home"], reaches: ["home": .mine],
            revision: 1, membershipGeneration: 8, hrSpaces: admission
        )
        await service.setSession(.success(.fixture(authority: replacement)))
        #expect(await !session.reconfirm())
        #expect(await session.state() != state)
    }

    @Test func aRotatedTokenIsSavedEvenWhenTheSessionReadThenFails() async throws {
        let store = TestRefreshStore(initial: "refresh-fixture-one")
        let service = ScriptedSessionService(context: .fixture())
        await service.setSession(.failure(.unavailable))
        let session = AuthSession(store: store, transport: service)
        #expect(await session.restore() == .unavailable)
        #expect(try store.read() == SessionOwnerTests.rotatedTokens.refreshToken)
    }

    @Test func signOutAfterExpiryStillEndsTheServerSession() async throws {
        let clock = TestClock()
        let service = ScriptedSessionService(context: .fixture())
        let (session, _) = try await signedIn(service, clock: clock)
        clock.advance(by: 100_000)
        #expect(await session.signOut() == .signedOut)
        #expect(await service.signedOut == [SessionOwnerTests.rotatedTokens.accessToken])
    }

    @Test func anExpiredTokenStillOwnsTheAnswerThatAlreadyArrived() async throws {
        let clock = TestClock()
        let (session, state) = try await signedIn(ScriptedSessionService(context: .fixture()), clock: clock)
        guard case let .authorized(scope) = state else { Issue.record("Authorized expected"); return }
        clock.advance(by: 100_000)
        #expect(await !session.isCurrent(scope))
        #expect(await session.owns(scope))
    }
}

private extension SessionContext {
    static func fixture(isActive: Bool = true, authority: SessionAuthority? = nil) -> SessionContext {
        SessionContext(
            userID: "fixture-user", sessionID: "fixture-session", organizationID: "fixture-org",
            personID: "fixture-person", isActive: isActive, authority: authority
        )
    }
}

private actor ScriptedSessionService: SessionTransport {
    private var answer: Result<SessionContext, SessionTransportFailure>
    private(set) var signedOut: [String] = []

    init(context: SessionContext) {
        answer = .success(context)
    }

    func setSession(_ next: Result<SessionContext, SessionTransportFailure>) {
        answer = next
    }

    func refresh(refreshToken: String) async throws -> SessionTokens {
        SessionOwnerTests.rotatedTokens
    }

    func session(accessToken: String) async throws -> SessionContext {
        try answer.get()
    }

    func signOut(accessToken: String) async throws {
        signedOut.append(accessToken)
    }
}

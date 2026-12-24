#if DEBUG
import CoreAuth
import CoreContracts
import CoreEntitlements
import CoreNetwork
import DesignSystem
import FeatureHR
import Foundation

/// Disposable, explicitly named review data. No network, Keychain or real account is involved.
private enum FixtureEmployee: String, CaseIterable, Sendable {
    case first = "a"
    case second = "b"

    var email: String {
        "employee-\(rawValue)@example.invalid"
    }

    var context: SessionContext {
        SessionContext(
            userID: "sample-user-\(rawValue)",
            sessionID: "sample-session-\(rawValue)",
            organizationID: "sample-organization-\(rawValue)",
            personID: "sample-person-\(rawValue)",
            isActive: true
        )
    }

    var displayName: String {
        self == .first ? "Sample employee A" : "Sample employee B"
    }

    var employeeID: String {
        self == .first ? "00000000-0000-4000-8000-000000000001" : "00000000-0000-4000-8000-000000000002"
    }

    var tokens: SessionTokens {
        SessionTokens(
            accessToken: "synthetic-access-\(rawValue)",
            refreshToken: "synthetic-refresh-\(rawValue)",
            expiresIn: 900
        )
    }

    func matches(_ scope: SessionScope) -> Bool {
        scope.userID == context.userID && scope.sessionID == context.sessionID
            && scope.organizationID == context.organizationID && scope.personID == context.personID
    }
}

private final class FixtureCredentialStore: RefreshCredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var value: String?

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

private struct FixtureSessionService: SessionTransport, AuthWorkflowServing {
    private static let challenge = SessionTokens(
        accessToken: "synthetic-challenge-a",
        refreshToken: "synthetic-challenge-refresh-a",
        expiresIn: 300
    )

    func signIn(email: String, password: String) async throws -> AuthSignInReceipt {
        guard let employee = FixtureEmployee.allCases.first(where: { $0.email == email }),
              password == "246810"
        else { throw AuthWorkflowFailure.invalidCredentials }
        return AuthSignInReceipt(
            tokens: employee == .first ? Self.challenge : employee.tokens,
            userID: employee.context.userID
        )
    }

    func session(accessToken: String) async throws -> SessionContext {
        if accessToken == Self.challenge.accessToken {
            throw SessionTransportFailure.needsMFA
        }
        guard let employee = FixtureEmployee.allCases.first(where: { $0.tokens.accessToken == accessToken }) else {
            throw SessionTransportFailure.unauthenticated
        }
        return employee.context
    }

    func refresh(refreshToken: String) async throws -> SessionTokens {
        guard let employee = FixtureEmployee.allCases.first(where: { $0.tokens.refreshToken == refreshToken }) else {
            throw SessionTransportFailure.invalidRefresh
        }
        return employee.tokens
    }

    func signOut(accessToken: String) async throws {}

    func factors(challenge: SessionChallengeCredential) async throws -> [AuthMFAFactor] {
        guard challenge.accessToken == Self.challenge.accessToken else { throw AuthWorkflowFailure.accessDenied }
        return [AuthMFAFactor(id: "sample-factor-a", friendlyName: nil)]
    }

    func verify(challenge: SessionChallengeCredential, factorID: String, code: String) async throws -> SessionTokens {
        guard challenge.accessToken == Self.challenge.accessToken, factorID == "sample-factor-a" else {
            throw AuthWorkflowFailure.accessDenied
        }
        guard code == "246810" else { throw AuthWorkflowFailure.invalidCode }
        return FixtureEmployee.first.tokens
    }

    func requestPasswordReset(email: String) async throws {
        // This fixture must not claim that a reset email was sent.
        throw AuthWorkflowFailure.unavailable
    }
}

private struct FixtureEmployeeReads: EmployeeReadAPIProviding {
    func ownHomeIdentity(scope: SessionScope) async -> EmployeeReadResult<OwnHomeIdentity> {
        guard let employee = FixtureEmployee.allCases.first(where: { $0.matches(scope) }) else { return .denied }
        return .success(OwnHomeIdentity(
            userID: scope.userID, organizationID: scope.organizationID, personID: scope.personID,
            displayName: employee.displayName, roleLabel: nil, jobTitle: nil
        ))
    }

    func ownLeave(
        scope: SessionScope, employeeID: String, status: OwnLeaveStatusFilter
    ) async -> EmployeeReadResult<OwnLeaveWindow> {
        guard FixtureEmployee.first.matches(scope), employeeID == FixtureEmployee.first.employeeID else {
            return .denied
        }
        let request = OwnLeaveRequest(
            id: "00000000-0000-4000-8000-000000000003",
            employeeID: employeeID,
            leaveTypeID: "00000000-0000-4000-8000-000000000004",
            leaveTypeName: "Sample annual leave A",
            startDate: "2027-01-31", endDate: "2027-02-02", status: "approved",
            workdays: .unavailable, reason: "Sample note A", decisionNote: nil
        )
        let requests = status == .all || status == .approved ? [request] : []
        return .success(OwnLeaveWindow(requests: requests, coverage: .limited))
    }
}

extension AppShellModel {
    static func employeeJourneyFixture(language: FiveAppLanguage) -> AppShellModel {
        let service = FixtureSessionService()
        return AppShellModel(
            session: AuthSession(store: FixtureCredentialStore(), transport: service),
            workflow: service,
            employeeAPI: FixtureEmployeeReads(),
            language: language,
            policy: AppRoutingPolicy(
                releasedProducts: [.hr],
                routes: [
                    RouteCapability(route: .destination(.hr, .home), capability: "fixture.home"),
                    RouteCapability(route: .destination(.hr, .ownLeave), capability: "fixture.own-leave"),
                ]
            ),
            isFixture: true,
            authority: { scope in
                guard let employee = FixtureEmployee.allCases.first(where: { $0.matches(scope) }) else { return nil }
                // Exact fixture identity is the sole source of these synthetic grants.
                let canReadLeave = employee == .first
                return ReadAuthority(
                    snapshot: EntitlementSession(
                        scope: entitlementScope(scope),
                        validUntil: Date().addingTimeInterval(600),
                        products: [EntitlementProductGrant(product: .hr, visibility: .enabled)],
                        capabilities: canReadLeave ? ["fixture.home", "fixture.own-leave"] : ["fixture.home"]
                    ),
                    grants: EmployeeReadGrants(
                        home: .granted, leave: canReadLeave ? .granted(employeeID: employee.employeeID) : .denied
                    )
                )
            }
        )
    }
}
#endif

#if DEBUG
import CoreAuth
import CoreContracts
import CoreEntitlements
import CoreNetwork
import DesignSystem
import FeatureHR
import Foundation

/// Explicit synthetic accounts only. No role-name calculation and no real service or Keychain.
enum HRSpaceReviewAccount: String, CaseIterable, Sendable {
    case employeeOnly = "employee"
    case managementOnly = "management"
    case linked
    case limited
    case limitedOnly = "work"
    case noSpaces = "denied"

    var email: String {
        "space-\(rawValue)@example.invalid"
    }

    var context: SessionContext {
        SessionContext(
            userID: "sample-space-user-\(rawValue)", sessionID: "sample-space-session-\(rawValue)",
            organizationID: "sample-space-org-\(rawValue)", personID: "sample-space-person-\(rawValue)", isActive: true
        )
    }

    var tokens: SessionTokens {
        SessionTokens(
            accessToken: "space-access-\(rawValue)", refreshToken: "space-refresh-\(rawValue)", expiresIn: 900
        )
    }

    var employeeID: UUID? {
        switch self {
        case .employeeOnly: UUID(uuidString: "00000000-0000-4000-8000-000000000011")
        case .linked: UUID(uuidString: "00000000-0000-4000-8000-000000000012")
        case .managementOnly, .limited, .limitedOnly, .noSpaces: nil
        }
    }

    var employeeName: String {
        self == .employeeOnly ? "Sample employee only" : "Sample linked employee"
    }

    func matches(_ scope: SessionScope) -> Bool {
        scope.userID == context.userID && scope.sessionID == context.sessionID
            && scope.organizationID == context.organizationID && scope.personID == context.personID
    }

    var grants: [HRSpaceGrant] {
        var grants: [HRSpaceGrant] = []
        switch self {
        case .managementOnly, .linked, .limited:
            grants.append(HRSpaceGrant(space: .management, access: .granted, destinations: [.management(.home)]))
        case .employeeOnly, .limitedOnly, .noSpaces: break
        }
        if let employeeID {
            grants.append(HRSpaceGrant(
                space: .employee, access: .granted,
                destinations: [.employee(.home), .employee(.leave), .employee(.me)],
                employeeIdentity: .linked(employeeID: employeeID)
            ))
        } else if self == .limited || self == .limitedOnly {
            grants.append(HRSpaceGrant(
                space: .employee, access: .granted, destinations: [.employee(.home), .employee(.me)],
                employeeIdentity: .unlinked, organizationPulseAccess: .denied
            ))
        }
        return grants
    }

    var employeeReadGrants: EmployeeReadGrants {
        guard let employeeID else { return .unknown }
        return EmployeeReadGrants(home: .granted, leave: .granted(employeeID: employeeID.uuidString.lowercased()))
    }
}

private struct HRSpaceFixtureSession: SessionTransport, AuthWorkflowServing {
    func signIn(email: String, password: String) async throws -> AuthSignInReceipt {
        guard password == "246810",
              let account = HRSpaceReviewAccount.allCases.first(where: { $0.email == email })
        else {
            throw AuthWorkflowFailure.invalidCredentials
        }
        return AuthSignInReceipt(tokens: account.tokens, userID: account.context.userID)
    }

    func session(accessToken: String) async throws -> SessionContext {
        guard let account = HRSpaceReviewAccount.allCases.first(where: { $0.tokens.accessToken == accessToken }) else {
            throw SessionTransportFailure.unauthenticated
        }
        return account.context
    }

    func refresh(refreshToken: String) async throws -> SessionTokens {
        guard let account = HRSpaceReviewAccount.allCases.first(where: { $0.tokens.refreshToken == refreshToken })
        else {
            throw SessionTransportFailure.invalidRefresh
        }
        return account.tokens
    }

    func signOut(accessToken: String) async throws {}

    func factors(challenge: SessionChallengeCredential) async throws -> [AuthMFAFactor] {
        throw AuthWorkflowFailure.accessDenied
    }

    func verify(challenge: SessionChallengeCredential, factorID: String, code: String) async throws -> SessionTokens {
        throw AuthWorkflowFailure.accessDenied
    }

    func requestPasswordReset(email: String) async throws {
        throw AuthWorkflowFailure.unavailable
    }
}

private struct HRSpaceFixtureEmployeeReads: EmployeeReadAPIProviding {
    func ownHomeIdentity(scope: SessionScope) async -> EmployeeReadResult<OwnHomeIdentity> {
        guard let account = HRSpaceReviewAccount.allCases.first(where: { $0.matches(scope) }),
              account.employeeID != nil
        else { return .denied }
        return .success(OwnHomeIdentity(
            userID: scope.userID, organizationID: scope.organizationID, personID: scope.personID,
            displayName: account.employeeName, roleLabel: nil, jobTitle: nil
        ))
    }

    func ownLeave(
        scope: SessionScope,
        employeeID: String,
        status: OwnLeaveStatusFilter
    ) async -> EmployeeReadResult<OwnLeaveWindow> {
        guard let account = HRSpaceReviewAccount.allCases.first(where: { $0.matches(scope) }),
              let ownID = account.employeeID, UUID(uuidString: employeeID) == ownID
        else { return .denied }
        let request = OwnLeaveRequest(
            id: account == .employeeOnly ? "00000000-0000-4000-8000-000000000013" :
                "00000000-0000-4000-8000-000000000014",
            employeeID: ownID.uuidString.lowercased(),
            leaveTypeID: "00000000-0000-4000-8000-000000000015",
            leaveTypeName: account == .employeeOnly ? "Sample employee leave" : "Sample linked leave",
            startDate: "2027-01-31", endDate: "2027-02-02", status: "approved",
            workdays: .unavailable, reason: nil, decisionNote: nil
        )
        let requests = status == .all || status == .approved ? [request] : []
        return .success(OwnLeaveWindow(requests: requests, coverage: .limited))
    }
}

extension AppShellModel {
    static func hrSpaceJourneyFixture(
        language: FiveAppLanguage,
        spaceAccessChanged: @escaping @MainActor (HRSpaceFeatureContext?) -> Void = { _ in }
    ) -> AppShellModel {
        let service = HRSpaceFixtureSession()
        return AppShellModel(
            session: AuthSession(store: FixtureCredentialStore(), transport: service),
            workflow: service,
            employeeAPI: HRSpaceFixtureEmployeeReads(),
            language: language,
            isFixture: true,
            spacePolicy: HRSpaceRoutingPolicy(implementedRoutes: [
                .management(.home), .employee(.home), .employee(.leave), .employee(.me),
            ]),
            spaceAccessChanged: spaceAccessChanged,
            authority: { scope in
                guard let account = HRSpaceReviewAccount.allCases.first(where: { $0.matches(scope) })
                else { return nil }
                return ReadAuthority(
                    snapshot: EntitlementSession(
                        scope: entitlementScope(scope),
                        validUntil: Date().addingTimeInterval(600),
                        products: [.init(product: .hr, visibility: .enabled)],
                        capabilities: [],
                        hrSpaceGrants: account.grants
                    ),
                    grants: account.employeeReadGrants
                )
            }
        )
    }
}
#endif

#if DEBUG
import CoreAuth
import CoreContracts
import CoreEntitlements
import CoreNetwork
import DesignSystem
import FeatureHR
import Foundation
import SwiftUI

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

@MainActor
final class HRSpaceJourneyRuntime {
    let model: AppShellModel
    let features: HRSpaceReviewFeatures

    init(language: FiveAppLanguage) {
        let service = HRSpaceFixtureSession()
        let session = AuthSession(store: FixtureCredentialStore(), transport: service)
        let features = HRSpaceReviewFeatures(authorization: session, language: language)
        self.features = features
        let model = AppShellModel(
            session: session,
            workflow: service,
            employeeAPI: HRSpaceFixtureEmployeeReads(),
            language: language,
            isFixture: true,
            spacePolicy: HRSpaceRoutingPolicy(implementedRoutes: HRSpaceReviewPlan.implementedRoutes),
            spaceAccessChanged: { features.accessChanged($0) },
            spaceLanguageChanged: { features.changeLanguage($0) },
            authority: { scope in
                guard let plan = features.plan(for: scope) else { return nil }
                return AppShellModel.ReadAuthority(
                    snapshot: EntitlementSession(
                        scope: AppShellModel.entitlementScope(scope),
                        validUntil: Date().addingTimeInterval(600),
                        products: [.init(product: .hr, visibility: .enabled)],
                        capabilities: [],
                        hrSpaceGrants: plan.spaceGrants
                    ),
                    grants: plan.account.employeeReadGrants
                )
            }
        )
        self.model = model
        features.onAuthorityConflict = { [weak model] in model?.retireSpaceAuthorityForConflict() }
    }
}

/// Retains the exact same shell, actor, and feature composer across SwiftUI body updates.
@MainActor
struct HRSpaceJourneyRoot: View {
    @State private var runtime: HRSpaceJourneyRuntime

    init(language: FiveAppLanguage) {
        _runtime = State(initialValue: HRSpaceJourneyRuntime(language: language))
    }

    var body: some View {
        RootView(model: runtime.model, spaceFeature: { context, shell in
            runtime.features.view(for: context, shell: shell)
        })
    }
}
#endif

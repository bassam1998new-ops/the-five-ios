import CoreAuth
import CoreContracts
import CoreEntitlements
import FeatureHR
import Foundation

/// What one signed-in account may see now. A new account or new permissions make a new workspace, and
/// the shell throws away every page of the old one.
struct Workspace: Identifiable, Equatable {
    let scope: SessionScope
    let organizationName: String
    let employeeID: UUID?
    let authorityRevision: Int
    let features: Set<HRServerFeature>
    let entitlements: EntitlementSession

    var id: UUID {
        scope.generation
    }

    /// Construct the same server-confirmed, expiring workspace without handling session state.
    static func admitted(
        scope: SessionScope, record: SessionAuthority, features: Set<HRServerFeature>, validUntil: Date
    ) -> Self {
        Workspace(
            scope: scope, organizationName: record.organizationName, employeeID: record.employeeID,
            authorityRevision: record.revision, features: features,
            entitlements: EntitlementSession(
                scope: EntitlementScope(
                    userID: scope.userID, sessionID: scope.sessionID, organizationID: scope.organizationID,
                    personID: scope.personID, generation: scope.generation
                ),
                validUntil: validUntil,
                products: [EntitlementProductGrant(product: .hr, visibility: .enabled)],
                capabilities: Set(
                    HRWorkspaceAccess.capabilities(authority: record, features: features).map(\.rawValue)
                ),
                hrSpaceGrants: HRWorkspaceAccess.grants(authority: record, features: features)
            )
        )
    }

    /// An expiry-only refresh retains the same authority; expiry validity is checked by AppModel.
    func hasSameAuthority(as snapshot: Self) -> Bool {
        scope == snapshot.scope && features == snapshot.features
            && authorityRevision == snapshot.authorityRevision
            && employeeID == snapshot.employeeID && organizationName == snapshot.organizationName
    }
}

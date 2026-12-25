import CoreAuth
import CoreContracts
import CoreEntitlements

/// Turns the server's permission record into the spaces and pages a person may open.
///
/// This is the only place pages are allowed or refused, and it reads both rules from the catalogue.
/// There is no role name here. A person has a Management space when at least one section reaches
/// past themselves and their home is open. Everyone has their own space; without a linked employee
/// record it holds only Home and Me.
/// Rights over a single row, such as deciding one request, come with that row from the server.
public enum HRWorkspaceAccess {
    public static func grants(authority: SessionAuthority, features: Set<HRServerFeature>) -> [HRSpaceGrant] {
        HRSpace.allCases.filter { $0 == .employee || hasManagement(authority) }.map { space in
            HRSpaceGrant(space: space, destinations: Set(HRSpaceDestination.ordered(for: space).filter { page in
                let entry = page.entry
                return entry.feature.map(features.contains) ?? true && entry.need.isMet(by: authority)
            }))
        }
    }

    /// The server lets only someone whose documents reach is everyone add to another person's record.
    public static func capabilities(
        authority: SessionAuthority, features: Set<HRServerFeature>
    ) -> Set<HRCapability> {
        let canUpload = features.isSuperset(of: [.documents, .uploads])
            && authority.reach(.documents) == .all && hasManagement(authority)
        return canUpload ? [.uploadEmployeeDocuments] : []
    }

    private static func hasManagement(_ authority: SessionAuthority) -> Bool {
        let own = [HRSection.home, .profile].map(\.rawValue)
        return authority.reach(.home) != .none && authority.sections.contains { section in
            !own.contains(section) && [.all, .team].contains(authority.reaches[section])
        }
    }
}

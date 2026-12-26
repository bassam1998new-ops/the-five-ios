import CoreAuth
import CoreContracts
import CoreEntitlements

/// Turns the server's permission record into the spaces and pages a person may open.
///
/// This is the only place pages are allowed or refused, and it reads both rules from the catalogue.
/// The server's current navigation projection decides space entry, not a role or a broad reach.
/// Each page still needs its separate permission and feature flag. Row-specific authority comes
/// with each record from the server.
public enum HRWorkspaceAccess {
    public static func grants(authority: SessionAuthority, features: Set<HRServerFeature>) -> [HRSpaceGrant] {
        guard let admission = authority.hrSpaces else { return [] }
        var grants: [HRSpaceGrant] = []
        if hasManagement(authority) {
            grants.append(HRSpaceGrant(
                space: .management, destinations: pages(.management, authority: authority, features: features)
            ))
        }
        switch admission.employee {
        case let .linked(employeeID) where authority.employeeID == employeeID:
            grants.append(HRSpaceGrant(
                space: .employee, destinations: pages(.employee, authority: authority, features: features)
            ))
        case .limited where authority.employeeID == nil && authority.reaches["me"] != .some(.none):
            grants.append(HRSpaceGrant(space: .employee, destinations: [.employee(.home), .employee(.me)]))
        case .linked, .limited, .none:
            break
        }
        return grants
    }

    private static func pages(
        _ space: HRSpace, authority: SessionAuthority, features: Set<HRServerFeature>
    ) -> Set<HRSpaceDestination> {
        Set(HRSpaceDestination.ordered(for: space).filter { page in
            let entry = page.entry
            return (entry.feature.map(features.contains) ?? true) && features.isSuperset(of: entry.additionalFeatures)
                && entry.need.isMet(by: authority)
                && ownSectionAllowed(page, authority: authority)
        })
    }

    /// Explicit denials of the web's personal sections are separate from organization-wide reach.
    /// The Home projection already accounts for its role-specific guard; a staff member denied
    /// Management Home may still enter independently verified Employee Home.
    private static func ownSectionAllowed(_ page: HRSpaceDestination, authority: SessionAuthority) -> Bool {
        let key: String
        switch page {
        case .employee(.attendance): key = "attendance-mine"
        case .employee(.payslips): key = "payslips-mine"
        case .employee(.leave): key = "leave-mine"
        case .employee(.documents): key = "documents-mine"
        case .employee(.me): key = "me"
        default: return true
        }
        return authority.reaches[key] != .some(.none)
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
        authority.hrSpaces?.managementHome == true && authority.reaches[HRSection.home.rawValue] != .some(.none)
    }
}

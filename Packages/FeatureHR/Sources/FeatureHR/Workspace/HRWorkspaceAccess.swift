import CoreAuth
import CoreContracts
import CoreEntitlements
import Foundation

/// Turns the server's permission record into the spaces and pages a person may open.
///
/// There is no role name here. A person has a Management space when at least one section reaches
/// past themselves (`all` or `team`) and their home is open. Everyone has their own space; without
/// a linked employee record it holds only Home and Me. A page also needs its server feature to be on.
/// Rights over a single row, such as deciding one request, come with that row from the server.
public enum HRWorkspaceAccess {
    public static func grants(authority: SessionAuthority, enabledFeatures: Set<String>) -> [HRSpaceGrant] {
        var grants: [HRSpaceGrant] = []
        if hasManagement(authority) {
            let destinations = ManagementSpaceDestination.allCases.filter {
                isOn($0.feature, enabledFeatures) && admits($0, authority)
            }
            grants.append(HRSpaceGrant(
                space: .management, access: .granted, destinations: Set(destinations.map(HRSpaceDestination.management))
            ))
        }
        let own = EmployeeSpaceDestination.allCases.filter {
            isOn($0.feature, enabledFeatures) && (authority.employeeID != nil || !$0.requiresVerifiedEmployee)
        }
        grants.append(HRSpaceGrant(
            space: .employee, access: .granted, destinations: Set(own.map(HRSpaceDestination.employee)),
            employeeIdentity: authority.employeeID.map { .linked(employeeID: $0) } ?? .unlinked
        ))
        return grants
    }

    /// The server lets only someone whose documents reach is everyone add to another person's record.
    public static func capabilities(authority: SessionAuthority, enabledFeatures: Set<String>) -> Set<HRCapability> {
        var granted: Set<HRCapability> = []
        let isOn = enabledFeatures.isSuperset(of: ["documents", "uploads"])
        let reachesEveryone = authority.sections.contains("documents") && authority.reaches["documents"] == .all
        if isOn, reachesEveryone, hasManagement(authority) {
            granted.insert(.uploadEmployeeDocuments)
        }
        return granted
    }

    private static func hasManagement(_ authority: SessionAuthority) -> Bool {
        guard opens("home", authority) else { return false }
        return authority.sections.contains { !["home", "profile"].contains($0) && isWide($0, authority) }
    }

    private static func admits(_ destination: ManagementSpaceDestination, _ authority: SessionAuthority) -> Bool {
        switch destination {
        case .home, .profile, .updates, .support: true
        case .requests: ["leaves", "fingerprint", "people"].contains { isWide($0, authority) }
        case .tasks: opens("tasks", authority)
        case .people: isWide("people", authority)
        case .documents: isWide("documents", authority)
        case .assets: isWide("assets", authority)
        case .leaves: isWide("leaves", authority)
        case .projects: isWide("projects", authority)
        case .checkIn: isWide("fingerprint", authority)
        // Everyone's records and the company's places: a team reach is refused by the server.
        case .workplaces, .attendance: reachesEveryone("fingerprint", authority)
        case .hiringPipeline: isWide("pipeline", authority)
        case .candidates: isWide("candidates", authority)
        case .roles, .hiringLinks: isWide("roles", authority)
        case .calendar: isWide("calendar", authority)
        case .imports: isWide("import", authority)
        case .archive: isWide("archive", authority)
        case .payrollOverview, .payrollEmployees, .payrollRuns, .payrollHistory, .payrollSettings:
            isWide("payroll", authority)
        case .finance: isWide("finance", authority)
        case .reports: isWide("reports", authority)
        case .organizationOverview: isWide("overview", authority)
        case .audit: isWide("audit", authority)
        case .developer: isWide("developer", authority)
        case .dina, .automations: isWide("ai", authority)
        case .settings: isWide("settings", authority)
        }
    }

    private static func opens(_ section: String, _ authority: SessionAuthority) -> Bool {
        authority.sections.contains(section) && authority.reaches[section].map { $0 != .none } ?? false
    }

    private static func isWide(_ section: String, _ authority: SessionAuthority) -> Bool {
        guard authority.sections.contains(section) else { return false }
        return authority.reaches[section] == .all || authority.reaches[section] == .team
    }

    private static func reachesEveryone(_ section: String, _ authority: SessionAuthority) -> Bool {
        authority.sections.contains(section) && authority.reaches[section] == .all
    }

    private static func isOn(_ feature: String?, _ enabled: Set<String>) -> Bool {
        feature.map(enabled.contains) ?? true
    }
}

extension ManagementSpaceDestination {
    /// The server feature this page needs, by its name in `/v1/config`. Nil needs none.
    var feature: String? {
        switch self {
        case .home, .profile: nil
        case .requests, .leaves: "leave"
        case .people: "people"
        case .documents: "documents"
        case .assets: "assets"
        case .projects: "projects"
        case .checkIn, .workplaces, .attendance: "checkin"
        case .hiringPipeline, .candidates, .roles, .hiringLinks, .imports, .archive: "hiring"
        case .calendar: "calendar"
        case .payrollOverview, .payrollEmployees, .payrollRuns, .payrollHistory, .payrollSettings: "payroll"
        case .finance: "finance"
        case .reports, .organizationOverview: "reports"
        case .audit: "audit"
        case .developer, .settings: "company"
        case .dina, .automations: "dina"
        case .tasks: "tasks"
        case .updates: "release_notes"
        case .support: "support"
        }
    }
}

extension EmployeeSpaceDestination {
    var feature: String? {
        switch self {
        // Corrections work without the attendance month, so the page is always there.
        case .home, .me, .attendance: nil
        case .payslips: "payslips"
        case .leave: "leave"
        case .documents: "documents"
        case .checkIn: "checkin"
        }
    }
}

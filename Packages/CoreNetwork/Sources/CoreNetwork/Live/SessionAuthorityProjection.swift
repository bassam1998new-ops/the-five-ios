import CoreAuth
import Foundation
import OpenAPIRuntime

/// Reads the fields of the server's permission record used by the iOS workspace. A record that
/// does not match grants nothing. The role name inside it is ignored on purpose.
enum SessionAuthorityProjection {
    private static let maxSafeInteger = 9_007_199_254_740_991

    static func authority(_ data: Components.Schemas.SessionResponse.dataPayload) -> SessionAuthority? {
        let record = data.authority.additionalProperties
        guard data.lifecycle == .active,
              string(record["actor_id"]) == data.user_id, string(record["org_id"]) == data.org_id,
              let phase = string(record["phase"]), ["expand", "enforced"].contains(phase),
              let revision = record["revision"]?.value as? Int, (0 ... maxSafeInteger).contains(revision),
              let membership = record["membership_generation"]?.value as? Int,
              (0 ... maxSafeInteger).contains(membership), // The web validator requires a JS-safe integer.
              let spaces = data.hr_spaces,
              let sections = strings(record["effective_sections"]),
              record.keys.contains("employee_id"),
              let scopes = record["section_scopes"]?.value as? [String: (any Sendable)?]
        else { return nil }
        var reaches: [String: SectionReach] = [:]
        for (key, value) in scopes {
            guard let text = value as? String, let reach = SectionReach(rawValue: text) else { return nil }
            reaches[key] = reach
        }
        let employeeID: UUID?
        switch record["employee_id"]?.value {
        case nil: employeeID = nil
        case let text as String:
            guard let id = UUID(uuidString: text) else { return nil }
            employeeID = id
        default: return nil
        }
        // The generated, closed oneOf variants come directly from the exported response schema.
        // A linked grant must agree with the current authority record; none may accompany a stale
        // raw link and must never become limited or expose an unverified employee ID.
        guard !spaces.management_home || reaches["home"] != .some(.none) else { return nil }
        let employee: HREmployeeSpaceAdmission
        switch spaces.employee_space {
        case let .case1(linked):
            guard let id = linkedID(linked.employee_id), id == employeeID else { return nil }
            employee = .linked(id)
        case .case2:
            guard employeeID == nil, reaches["me"] != .some(.none) else { return nil }
            employee = .limited
        case .case3:
            employee = .none
        }
        return SessionAuthority(
            organizationName: data.org_name, employeeID: employee.linkedEmployeeID, sections: Set(sections),
            reaches: reaches, revision: revision, membershipGeneration: membership,
            hrSpaces: HRSpaceAdmission(managementHome: spaces.management_home, employee: employee)
        )
    }

    /// The generator represents uuid as String. Enforce the exported uuid shape explicitly.
    private static func linkedID(_ text: String) -> UUID? {
        guard let id = UUID(uuidString: text), id.uuidString.lowercased() == text.lowercased() else { return nil }
        let groups = text.lowercased().split(separator: "-")
        let isBoundaryID = id.uuidString == "00000000-0000-0000-0000-000000000000"
            || id.uuidString == "FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF"
        if isBoundaryID {
            return id
        }
        guard groups.count == 5, let version = groups[2].first, "12345678".contains(version),
              let variant = groups[3].first, "89ab".contains(variant)
        else { return nil }
        return id
    }

    private static func string(_ value: OpenAPIValueContainer?) -> String? {
        value?.value as? String
    }

    private static func strings(_ value: OpenAPIValueContainer?) -> [String]? {
        guard let values = value?.value as? [(any Sendable)?] else { return nil }
        let texts = values.compactMap { $0 as? String }
        return texts.count == values.count ? texts : nil
    }
}

import CoreAuth
import Foundation
import OpenAPIRuntime

/// Reads the fields of the server's permission record used by the iOS workspace. A record that
/// does not match grants nothing. The role name inside it is ignored on purpose.
enum SessionAuthorityProjection {
    static func authority(_ data: Components.Schemas.SessionResponse.dataPayload) -> SessionAuthority? {
        let record = data.authority.additionalProperties
        guard string(record["actor_id"]) == data.user_id, string(record["org_id"]) == data.org_id,
              let phase = string(record["phase"]), ["expand", "enforced"].contains(phase),
              let membership = record["membership_generation"]?.value as? Int,
              (0 ... 9_007_199_254_740_991).contains(membership), // The web validator requires a JS-safe integer.
              let revision = record["revision"]?.value as? Int, revision >= 0,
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
        return SessionAuthority(
            organizationName: data.org_name, employeeID: employeeID, sections: Set(sections),
            reaches: reaches, revision: revision
        )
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

import Foundation

/// How far one section reaches for the signed-in person, in the server's own five words.
public enum SectionReach: String, Sendable, Equatable {
    case all
    case team
    case mine
    case directory
    case none
}

/// A server-confirmed entry to a person's own space. A stale link is never limited access.
public enum HREmployeeSpaceAdmission: Sendable, Equatable {
    case linked(UUID)
    case limited
    case none

    public var linkedEmployeeID: UUID? {
        guard case let .linked(id) = self else { return nil }
        return id
    }
}

/// Navigation only. Access to records or operations still comes from the separate permission record.
public struct HRSpaceAdmission: Sendable, Equatable {
    public let managementHome: Bool
    public let employee: HREmployeeSpaceAdmission

    public init(managementHome: Bool, employee: HREmployeeSpaceAdmission) {
        self.managementHome = managementHome
        self.employee = employee
    }
}

/// The server's permission record for this session, without the role name.
/// The role is a display label only, so it is not carried into the app's access decisions.
public struct SessionAuthority: Sendable, Equatable, CustomStringConvertible, CustomDebugStringConvertible {
    public let organizationName: String
    /// The employee record linked to this account. Nil means no personal attendance, pay or leave.
    public let employeeID: UUID?
    public let sections: Set<String>
    public let reaches: [String: SectionReach]
    public let revision: Int
    public let membershipGeneration: Int
    /// Nil when no current, verified navigation projection was available.
    public let hrSpaces: HRSpaceAdmission?

    public init(
        organizationName: String, employeeID: UUID?, sections: Set<String>,
        reaches: [String: SectionReach], revision: Int, membershipGeneration: Int = 0,
        hrSpaces: HRSpaceAdmission? = nil
    ) {
        self.organizationName = organizationName
        self.employeeID = employeeID
        self.sections = sections
        self.reaches = reaches
        self.revision = revision
        self.membershipGeneration = membershipGeneration
        self.hrSpaces = hrSpaces
    }

    public var description: String {
        "SessionAuthority(redacted)"
    }

    public var debugDescription: String {
        description
    }
}

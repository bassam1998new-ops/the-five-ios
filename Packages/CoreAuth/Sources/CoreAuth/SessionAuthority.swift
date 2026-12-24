import Foundation

/// How far one section reaches for the signed-in person, in the server's own five words.
public enum SectionReach: String, Sendable, Equatable {
    case all
    case team
    case mine
    case directory
    case none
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

    public init(
        organizationName: String, employeeID: UUID?, sections: Set<String>,
        reaches: [String: SectionReach], revision: Int
    ) {
        self.organizationName = organizationName
        self.employeeID = employeeID
        self.sections = sections
        self.reaches = reaches
        self.revision = revision
    }

    public var description: String {
        "SessionAuthority(redacted)"
    }

    public var debugDescription: String {
        description
    }
}

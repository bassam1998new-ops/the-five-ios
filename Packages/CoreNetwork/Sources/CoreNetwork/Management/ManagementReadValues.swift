import CoreAuth
import Foundation

public enum ManagementReadResult<Value: Equatable & Sendable>: Equatable, Sendable {
    case success(Value)
    case denied
    case authenticationRequired
    case unavailable
}

public enum ManagementReadCoverage: Equatable, Sendable {
    case receivedOnly
    /// Reserved for a source that independently proves completeness.
    case complete
}

public struct ManagementReadWindow<Row: Equatable & Sendable>: Equatable, Sendable {
    public let rows: [Row]
    public let coverage: ManagementReadCoverage

    public init(rows: [Row], coverage: ManagementReadCoverage) {
        self.rows = rows
        self.coverage = coverage
    }

    public var description: String {
        "ManagementReadWindow(redacted)"
    }

    public var debugDescription: String {
        description
    }
}

public struct ManagementDashboardIdentity: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public let userID: String
    public let organizationID: String
    public let organizationName: String?
    public let displayName: String?

    public init(userID: String, organizationID: String, organizationName: String?, displayName: String?) {
        self.userID = userID
        self.organizationID = organizationID
        self.organizationName = organizationName
        self.displayName = displayName
    }

    public var description: String {
        "ManagementDashboardIdentity(redacted)"
    }

    public var debugDescription: String {
        description
    }
}

public enum ManagementApprovalKind: String, CaseIterable, Hashable, Sendable {
    case leave
    case attendance
    case payroll
    case ai
}

public struct ManagementApprovalKey: Hashable, Sendable, Identifiable {
    public let kind: ManagementApprovalKind
    public let recordID: UUID

    public init(kind: ManagementApprovalKind, recordID: UUID) {
        self.kind = kind
        self.recordID = recordID
    }

    public var id: Self {
        self
    }

    public var description: String {
        "ManagementApprovalKey(redacted)"
    }

    public var debugDescription: String {
        description
    }
}

public struct ManagementApproval: Identifiable, Equatable, Sendable {
    public let id: ManagementApprovalKey
    public let title: String
    public let subtitle: String
    public let status: String
    public let createdAt: Date

    public init(id: ManagementApprovalKey, title: String, subtitle: String, status: String, createdAt: Date) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.status = status
        self.createdAt = createdAt
    }

    public var isPending: Bool {
        status == "pending" || (id.kind == .payroll && status == "reviewed")
    }

    public var description: String {
        "ManagementApproval(redacted)"
    }

    public var debugDescription: String {
        description
    }
}

public struct ManagementPersonSubject: Hashable, Sendable, Identifiable {
    public let employeeID: UUID
    public let personID: UUID

    public init(employeeID: UUID, personID: UUID) {
        self.employeeID = employeeID
        self.personID = personID
    }

    public var id: Self {
        self
    }

    public var description: String {
        "ManagementPersonSubject(redacted)"
    }

    public var debugDescription: String {
        description
    }
}

/// Directory-level fields only. Never derive detail access from a directory row.
public struct ManagementPerson: Identifiable, Equatable, Sendable {
    public let id: ManagementPersonSubject
    public let name: String
    public let jobTitle: String?
    public let department: String?
    public let branch: String?
    public let status: String
    public let startDate: String?

    public init(
        id: ManagementPersonSubject, name: String, jobTitle: String?, department: String?,
        branch: String?, status: String, startDate: String?
    ) {
        self.id = id
        self.name = name
        self.jobTitle = jobTitle
        self.department = department
        self.branch = branch
        self.status = status
        self.startDate = startDate
    }

    public var description: String {
        "ManagementPerson(redacted)"
    }

    public var debugDescription: String {
        description
    }
}

/// Deliberately excludes contact details, national identifiers, salary, and edit affordances.
public struct ManagementPersonDetail: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public let person: ManagementPerson
    public let endDate: String?
    public let managerName: String?

    public init(person: ManagementPerson, endDate: String?, managerName: String?) {
        self.person = person
        self.endDate = endDate
        self.managerName = managerName
    }

    public var description: String {
        "ManagementPersonDetail(redacted)"
    }

    public var debugDescription: String {
        description
    }
}

public enum ManagementTaskPriority: String, CaseIterable, Sendable {
    case low
    case normal
    case high
}

public struct ManagementTask: Identifiable, Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public let id: UUID
    public let ownerUserID: String
    public let title: String
    public let notes: String?
    public let priority: ManagementTaskPriority
    public let dueLocalDate: String?
    public let done: Bool

    public init(
        id: UUID, ownerUserID: String, title: String, notes: String?,
        priority: ManagementTaskPriority, dueLocalDate: String?, done: Bool
    ) {
        self.id = id
        self.ownerUserID = ownerUserID
        self.title = title
        self.notes = notes
        self.priority = priority
        self.dueLocalDate = dueLocalDate
        self.done = done
    }

    public var description: String {
        "ManagementTask(redacted)"
    }

    public var debugDescription: String {
        description
    }
}

extension ManagementReadWindow: CustomStringConvertible, CustomDebugStringConvertible {}
extension ManagementApprovalKey: CustomStringConvertible, CustomDebugStringConvertible {}
extension ManagementApproval: CustomStringConvertible, CustomDebugStringConvertible {}
extension ManagementPersonSubject: CustomStringConvertible, CustomDebugStringConvertible {}
extension ManagementPerson: CustomStringConvertible, CustomDebugStringConvertible {}
public protocol ManagementReadAPIProviding: Sendable {
    func dashboard(scope: SessionScope) async -> ManagementReadResult<ManagementDashboardIdentity>

    func approvals(
        scope: SessionScope, kind: ManagementApprovalKind
    ) async -> ManagementReadResult<ManagementReadWindow<ManagementApproval>>

    func people(scope: SessionScope) async -> ManagementReadResult<ManagementReadWindow<ManagementPerson>>

    func person(
        scope: SessionScope, subject: ManagementPersonSubject
    ) async -> ManagementReadResult<ManagementPersonDetail>

    func myTasks(scope: SessionScope) async -> ManagementReadResult<ManagementReadWindow<ManagementTask>>
}

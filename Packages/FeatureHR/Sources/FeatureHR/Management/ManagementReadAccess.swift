import CoreNetwork
import Foundation

public enum ManagementAdmission: Equatable, Sendable {
    case unknown
    case denied
    case granted
}

public enum ManagementScopedAdmission<Grant: Equatable & Sendable>: Equatable, Sendable {
    case unknown
    case denied
    case granted(Grant)
}

/// Positive kinds and exact approved request subjects are separate facts.
/// An empty approved ID set is not permission to read any other record.
public struct ManagementApprovalGrant: Equatable, Sendable {
    public let kinds: Set<ManagementApprovalKind>
    public let subjects: Set<ManagementApprovalKey>

    public init(kinds: Set<ManagementApprovalKind>, subjects: Set<ManagementApprovalKey>) {
        self.kinds = kinds
        self.subjects = subjects
    }

    public func permits(_ key: ManagementApprovalKey) -> Bool {
        kinds.contains(key.kind) && subjects.contains(key)
    }
}

/// A current, independently verified grant projection. No role names construct this value.
/// Directory and record-detail grants must never be inferred from one another.
public struct ManagementReadGrants: Equatable, Sendable {
    public let home: ManagementAdmission
    public let approvals: ManagementScopedAdmission<ManagementApprovalGrant>
    public let people: ManagementScopedAdmission<Set<ManagementPersonSubject>>
    public let personDetails: ManagementScopedAdmission<Set<ManagementPersonSubject>>
    public let tasks: ManagementAdmission

    public init(
        home: ManagementAdmission = .unknown,
        approvals: ManagementScopedAdmission<ManagementApprovalGrant> = .unknown,
        people: ManagementScopedAdmission<Set<ManagementPersonSubject>> = .unknown,
        personDetails: ManagementScopedAdmission<Set<ManagementPersonSubject>> = .unknown,
        tasks: ManagementAdmission = .unknown
    ) {
        self.home = home
        self.approvals = approvals
        self.people = people
        self.personDetails = personDetails
        self.tasks = tasks
    }

    public static let unknown = Self()
}

public enum ManagementReadState<Value: Equatable & Sendable>: Equatable, Sendable {
    case idle
    case loading
    case content(Value)
    case empty
    case denied
    case unavailable
}

public enum ManagementApprovalStatus: String, CaseIterable, Hashable, Sendable {
    case pending
    case approved
    case all

    func matches(_ row: ManagementApproval) -> Bool {
        switch self {
        case .pending: row.isPending
        case .approved: row.status == "approved"
        case .all: true
        }
    }
}

public enum ManagementPeopleStatus: String, CaseIterable, Hashable, Sendable {
    case all
    case active
    case offboarded
}

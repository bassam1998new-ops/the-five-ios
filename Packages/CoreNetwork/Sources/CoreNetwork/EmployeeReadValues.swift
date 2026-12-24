import Foundation

/// Display-only projection of a generated own-profile response; contact information is not retained.
public struct OwnHomeIdentity: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String {
        "OwnHomeIdentity(redacted)"
    }

    public var debugDescription: String {
        description
    }

    public let userID: String
    public let organizationID: String
    public let personID: String
    public let displayName: String?
    public let roleLabel: String?
    public let jobTitle: String?

    public init(
        userID: String, organizationID: String, personID: String,
        displayName: String?, roleLabel: String?, jobTitle: String?
    ) {
        self.userID = userID
        self.organizationID = organizationID
        self.personID = personID
        self.displayName = displayName
        self.roleLabel = roleLabel
        self.jobTitle = jobTitle
    }
}

public enum EmployeeReadQuantity: Equatable, Sendable {
    case unavailable
    case verified(Double)
}

public enum OwnLeaveStatusFilter: String, CaseIterable, Hashable, Sendable {
    case all
    case pending
    case approved
    case rejected
    case cancelled
}

/// UI projection only. The generated client is the sole decoder of network responses.
public struct OwnLeaveRequest: Identifiable, Equatable, Sendable, CustomStringConvertible {
    public var description: String {
        "OwnLeaveRequest(redacted)"
    }

    public let id: String
    public let employeeID: String
    public let leaveTypeID: String
    public let leaveTypeName: String?
    public let startDate: String
    public let endDate: String
    public let status: String
    public let workdays: EmployeeReadQuantity
    public let reason: String?
    public let decisionNote: String?

    public init(
        id: String, employeeID: String, leaveTypeID: String, leaveTypeName: String?,
        startDate: String, endDate: String, status: String, workdays: EmployeeReadQuantity,
        reason: String?, decisionNote: String?
    ) {
        self.id = id
        self.employeeID = employeeID
        self.leaveTypeID = leaveTypeID
        self.leaveTypeName = leaveTypeName
        self.startDate = startDate
        self.endDate = endDate
        self.status = status
        self.workdays = workdays
        self.reason = reason
        self.decisionNote = decisionNote
    }
}

extension OwnLeaveRequest: CustomDebugStringConvertible {
    public var debugDescription: String {
        description
    }
}

public enum OwnLeaveCoverage: Equatable, Sendable {
    /// No server-supplied completeness or cursor proof.
    case limited
    /// Only a source with a proven complete response may use this.
    case complete
}

public struct OwnLeaveWindow: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String {
        "OwnLeaveWindow(redacted)"
    }

    public var debugDescription: String {
        description
    }

    public let requests: [OwnLeaveRequest]
    public let coverage: OwnLeaveCoverage

    public init(requests: [OwnLeaveRequest], coverage: OwnLeaveCoverage) {
        self.requests = requests
        self.coverage = coverage
    }
}

public enum EmployeeReadResult<Value: Equatable & Sendable>: Equatable, Sendable {
    case success(Value)
    case denied
    case authenticationRequired
    case unavailable
}

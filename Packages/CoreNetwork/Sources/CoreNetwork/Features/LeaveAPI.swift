import CoreAuth
import Foundation

public enum LeaveStatus: String, Sendable, CaseIterable, Hashable {
    case pending
    case moreInfo = "more_info"
    case approved
    case rejected
    case cancelled

    /// Still waiting for a decision.
    public var isOpen: Bool {
        self == .pending || self == .moreInfo
    }
}

/// Whose requests to read. `team` answers only what the server lets the person see.
public enum LeaveScope: String, Sendable {
    case me
    case team
}

public struct LeaveType: Sendable, Equatable, Hashable, Identifiable {
    public let id: UUID
    public let name: String
    public let paid: Bool
    public let daysPerYear: Decimal
}

public struct LeaveBalance: Sendable, Equatable, Identifiable {
    public let typeID: UUID
    public let typeName: String
    public let allowance: Decimal
    public let used: Decimal
    public let pending: Decimal
    public let remaining: Decimal

    public var id: UUID {
        typeID
    }
}

public struct LeaveBalances: Sendable, Equatable {
    public let year: Int
    public let items: [LeaveBalance]
}

public struct LeaveRequest: Sendable, Equatable, Hashable, Identifiable {
    public let id: UUID
    /// Nil for the person's own list.
    public let employeeID: UUID?
    public let employeeName: String?
    public let typeID: UUID
    public let typeName: String?
    /// Calendar days as `yyyy-MM-dd`, never instants.
    public let startDate: String
    public let endDate: String
    public let workdays: Decimal
    public var status: LeaveStatus
    public let reason: String?
    public let decisionNote: String?
    public let decidedAt: Date?
    public let createdAt: Date
    /// The server's answer for this one row. Never derived from a permission.
    public var canDecide: Bool
    /// HR's questions and the employee's replies, oldest first.
    public let messages: [LeaveMessage]
}

/// The server's count of working days for a range, and the schedule version it was counted from.
public struct LeaveWorkdays: Sendable, Equatable {
    public let startDate: String
    public let endDate: String
    public let workdays: Int
    public let revision: String
    public let standardWeekendDays: Int
}

public struct LeaveSubmission: Sendable, Equatable {
    public let typeID: UUID
    public let startDate: String
    public let endDate: String
    public let reason: String?
    public let workdays: Int
    public let revision: String

    public init(typeID: UUID, startDate: String, endDate: String, reason: String?, workdays: Int, revision: String) {
        self.typeID = typeID
        self.startDate = startDate
        self.endDate = endDate
        self.reason = reason
        self.workdays = workdays
        self.revision = revision
    }
}

public struct LeaveReceipt: Sendable, Equatable {
    public let id: UUID
    public let status: LeaveStatus
    public let workdays: Decimal
}

/// The fields every list of leave requests sends for one row.
protocol LeaveRow {
    associatedtype Status: RawRepresentable where Status.RawValue == String
    var id: String { get }
    var employeeId: String? { get }
    var employeeName: String? { get }
    var leaveTypeId: String { get }
    var leaveTypeName: String? { get }
    var startDate: String { get }
    var endDate: String { get }
    var workdays: Double { get }
    var status: Status { get }
    var reason: String? { get }
    var decisionNote: String? { get }
    var decidedAt: String? { get }
    var createdAt: String { get }
    var canDecide: Bool { get }
    func thread() throws -> [LeaveMessage]
}

extension Components.Schemas.LeaveRequestsResponse.dataPayload.itemsPayloadPayload: LeaveRow {
    func thread() throws -> [LeaveMessage] {
        try messages.map { try LeaveMessage(kind: $0.kind.rawValue, text: $0.text, sentAt: $0.createdAt) }
    }
}

extension LeaveRequest {
    init(_ row: some LeaveRow) throws {
        guard let status = LeaveStatus(rawValue: row.status.rawValue) else { throw APIProblem(.unreachable) }
        try self.init(
            id: employeeUUID(row.id), employeeID: row.employeeId.map(employeeUUID),
            employeeName: row.employeeName, typeID: employeeUUID(row.leaveTypeId),
            typeName: row.leaveTypeName, startDate: employeeDay(row.startDate),
            endDate: employeeDay(row.endDate), workdays: employeeAmount(row.workdays), status: status,
            reason: row.reason, decisionNote: row.decisionNote, decidedAt: row.decidedAt.map(employeeInstant),
            createdAt: employeeInstant(row.createdAt), canDecide: row.canDecide, messages: row.thread()
        )
    }
}

public extension LiveAPI {
    func leaveTypes(_ scope: SessionScope) async -> Result<[LeaveType], APIProblem> {
        await read(scope) { client in
            try await client.getLeaveTypes().ok.body.json.data.types.map { row in
                try LeaveType(
                    id: employeeUUID(row.id), name: employeeText(row.name), paid: row.paid,
                    daysPerYear: employeeAmount(row.daysPerYear)
                )
            }
        }
    }

    func leaveBalances(_ scope: SessionScope, year: Int) async -> Result<LeaveBalances, APIProblem> {
        await read(scope) { client in
            let data = try await client.getLeaveBalances(query: .init(year: String(year))).ok.body.json.data
            guard data.year == year else { throw APIProblem(.unreachable) }
            return try LeaveBalances(year: data.year, items: data.balances.map { row in
                try LeaveBalance(
                    typeID: employeeUUID(row.leaveTypeId), typeName: employeeText(row.leaveTypeName),
                    allowance: employeeAmount(row.allowance), used: employeeAmount(row.used),
                    pending: employeeAmount(row.pending), remaining: employeeAmount(row.remaining)
                )
            })
        }
    }

    /// Newest first as the server sends them. There is no paging. A nil status means all.
    func leaveRequests(
        _ scope: SessionScope, of owner: LeaveScope, status: LeaveStatus? = nil
    ) async -> Result<[LeaveRequest], APIProblem> {
        await read(scope) { client in
            let query = Operations.listLeaveRequests.Input.Query(
                scope: owner.rawValue, status: status?.rawValue ?? "all"
            )
            return try await client.listLeaveRequests(query: query).ok.body.json.data.items.map { try LeaveRequest($0) }
        }
    }

    func leaveWorkdays(
        _ scope: SessionScope, start: String, end: String
    ) async -> Result<LeaveWorkdays, APIProblem> {
        await read(scope) { client in
            let query = Operations.previewLeaveWorkdays.Input.Query(startDate: start, endDate: end)
            let data = try await client.previewLeaveWorkdays(query: query).ok.body.json.data
            guard data.startDate == start, data.endDate == end, data.workdays >= 0,
                  data.standardWeekendDays >= 0
            else { throw APIProblem(.unreachable) }
            return try LeaveWorkdays(
                startDate: data.startDate, endDate: data.endDate, workdays: data.workdays,
                revision: employeeText(data.revision), standardWeekendDays: data.standardWeekendDays
            )
        }
    }

    func createLeaveRequest(
        _ scope: SessionScope, key: UUID, _ submission: LeaveSubmission
    ) async -> Result<LeaveReceipt, APIProblem> {
        await write(scope, key: key) { client, header in
            let data = try await client.createLeaveRequest(
                headers: .init(Idempotency_hyphen_Key: header),
                body: .json(.init(
                    leaveTypeId: submission.typeID.uuidString.lowercased(), startDate: submission.startDate,
                    endDate: submission.endDate, reason: submission.reason, workdays: Double(submission.workdays),
                    revision: submission.revision
                ))
            ).ok.body.json.data
            guard let status = LeaveStatus(rawValue: data.status.rawValue) else { throw APIProblem(.unreachable) }
            return try LeaveReceipt(
                id: employeeUUID(data.id), status: status, workdays: employeeAmount(data.workdays)
            )
        }
    }

    /// Withdraws the person's own open request. Returns the id the server confirmed.
    func cancelLeaveRequest(_ scope: SessionScope, key: UUID, id: UUID) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, header in
            let data = try await client.cancelLeaveRequest(
                path: .init(id: id.uuidString.lowercased()), headers: .init(Idempotency_hyphen_Key: header)
            ).ok.body.json.data
            guard try employeeUUID(data.id) == id else { throw APIProblem(.unreachable) }
            return id
        }
    }
}

import CoreAuth
import Foundation

/// One colleague and what is left of each paid leave type.
public struct TeamMemberBalances: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let name: String
    /// The server's answer for this colleague: leave may be written down for them.
    public let canRecord: Bool
    public let balances: [LeaveBalance]
}

public struct TeamLeaveBalances: Sendable, Equatable {
    public let year: Int
    public let people: [TeamMemberBalances]

    /// The colleagues leave may be written down for.
    public var recordable: [TeamMemberBalances] {
        people.filter(\.canRecord)
    }

    /// One person's balances in the shape one's own come in.
    public func balances(of employee: UUID?) -> LeaveBalances {
        LeaveBalances(year: year, items: people.first { $0.id == employee }?.balances ?? [])
    }

    /// A missing or unrecordable colleague is not an authoritative empty balance.
    public func recordableBalances(of employee: UUID) -> LeaveBalances? {
        let rows = people.filter { $0.id == employee }
        guard rows.count == 1, let person = rows.first, person.canRecord,
              Set(person.balances.map(\.typeID)).count == person.balances.count else { return nil }
        return LeaveBalances(year: year, items: person.balances)
    }
}

/// Leave that HR writes down for somebody else. It waits for approval like any request.
public struct TeamLeaveRecord: Sendable, Equatable {
    public let employeeID: UUID
    public let leave: LeaveSubmission
    /// The reason for recording more than is left. Nil keeps to the balance.
    public let overrideNote: String?

    public init(employeeID: UUID, leave: LeaveSubmission, overrideNote: String?) {
        self.employeeID = employeeID
        self.leave = leave
        self.overrideNote = overrideNote
    }
}

public struct RecordedLeave: Sendable, Equatable {
    public let id: UUID
    public let status: LeaveStatus
    public let workdays: Decimal
    /// Paid months, as `yyyy-MM`, that need a payroll revision.
    public let payrollMonths: [String]
}

/// One request in a colleague's history.
public struct PastLeave: Sendable, Equatable, Identifiable {
    public let request: LeaveRequest
    /// The server's answer for this row: its approval can still be taken back.
    public let canUndo: Bool

    public var id: UUID {
        request.id
    }
}

public struct LeaveHistory: Sendable, Equatable {
    public let items: [PastLeave]
    public let hasMore: Bool

    /// The next page under this one. A row that moved between pages is kept once.
    public func adding(_ page: LeaveHistory) -> LeaveHistory {
        let shown = Set(items.map(\.id))
        return LeaveHistory(items: items + page.items.filter { !shown.contains($0.id) }, hasMore: page.hasMore)
    }
}

extension Components.Schemas.GetLeaveTeamEmployeesIdRequestsResponse.dataPayload.itemsPayloadPayload: LeaveRow {
    func thread() throws -> [LeaveMessage] {
        try messages.map { try LeaveMessage(kind: $0.kind.rawValue, text: $0.text, sentAt: $0.createdAt) }
    }
}

/// Taking an approval back. The note is required and the colleague reads it.
public struct LeaveUndo: Sendable, Equatable {
    public static let noteLimit = 1000

    public let id: UUID
    public let note: String

    public init(id: UUID, note: String) {
        self.id = id
        self.note = note
    }
}

public extension LiveAPI {
    /// The request goes to rejected. Returns the id the server confirmed.
    func undoLeaveApproval(_ scope: SessionScope, key: UUID, _ undo: LeaveUndo) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, header in
            let data = try await client.postLeaveRequestsIdUnapprove(
                path: .init(id: undo.id.uuidString.lowercased()), headers: .init(Idempotency_hyphen_Key: header),
                body: .json(.init(note: undo.note))
            ).ok.body.json.data
            guard try employeeUUID(data.id) == undo.id else { throw APIProblem(.unreachable) }
            return undo.id
        }
    }

    /// Newest first, a page at a time. Empty when the person may not read this colleague's leave.
    func employeeLeaveHistory(
        _ scope: SessionScope, employee: UUID, offset: Int
    ) async -> Result<LeaveHistory, APIProblem> {
        await read(scope) { client in
            let data = try await client.getLeaveTeamEmployeesIdRequests(
                path: .init(id: employee.uuidString.lowercased()), query: .init(offset: String(offset))
            ).ok.body.json.data
            let items = try data.items.map { try PastLeave(request: LeaveRequest($0), canUndo: $0.canUndo) }
            // A colleague's history cannot ever contain another employee's request (or an unbound own-list row).
            guard items.allSatisfy({ $0.request.employeeID == employee }), Set(items.map(\.id)).count == items.count,
                  items.count <= 50, !data.hasMore || !items.isEmpty
            else { throw APIProblem(.unreachable) }
            return LeaveHistory(items: items, hasMore: data.hasMore)
        }
    }

    /// The people whose leave the server lets this person record or cover.
    func teamLeaveBalances(_ scope: SessionScope, year: Int) async -> Result<TeamLeaveBalances, APIProblem> {
        await read(scope) { client in
            let response = try await client.getLeaveTeamBalances(query: .init(year: String(year))).ok.body.json
            let data = response.data
            guard response.ok, data.year == year else { throw APIProblem(.unreachable) }
            let people = try data.employees.map { person in
                try TeamMemberBalances(
                    id: employeeUUID(person.employeeId), name: person.employeeName, canRecord: person.canRecord,
                    balances: person.balances.map { row in
                        try LeaveBalance(
                            typeID: employeeUUID(row.leaveTypeId), typeName: employeeText(row.leaveTypeName),
                            allowance: employeeAmount(row.allowance), used: employeeAmount(row.used),
                            pending: employeeAmount(row.pending), remaining: employeeAmount(row.remaining)
                        )
                    }
                )
            }
            guard Set(people.map(\.id)).count == people.count,
                  people.allSatisfy({ Set($0.balances.map(\.typeID)).count == $0.balances.count })
            else { throw APIProblem(.unreachable) }
            return TeamLeaveBalances(year: data.year, people: people)
        }
    }

    func teamLeaveWorkdays(
        _ scope: SessionScope, employee: UUID, start: String, end: String
    ) async -> Result<LeaveWorkdays, APIProblem> {
        await read(scope) { client in
            let query = Operations.getLeaveTeamWorkdays.Input.Query(
                employeeId: employee.uuidString.lowercased(), startDate: start, endDate: end
            )
            let response = try await client.getLeaveTeamWorkdays(query: query).ok.body.json
            let data = response.data
            guard response.ok, data.startDate == start, data.endDate == end, data.workdays >= 0,
                  data.standardWeekendDays >= 0 else { throw APIProblem(.unreachable) }
            return try LeaveWorkdays(
                startDate: data.startDate, endDate: data.endDate, workdays: data.workdays,
                revision: employeeText(data.revision), standardWeekendDays: data.standardWeekendDays
            )
        }
    }

    func recordLeave(
        _ scope: SessionScope, key: UUID, _ record: TeamLeaveRecord,
        whileAdmitted: @escaping @MainActor @Sendable () -> Bool = { true }
    ) async -> Result<RecordedLeave, APIProblem> {
        await locallyAdmitted(whileAdmitted).write(scope, key: key) { client, header in
            let data = try await client.postLeaveTeamRequests(
                headers: .init(Idempotency_hyphen_Key: header),
                body: .json(.init(
                    employeeId: record.employeeID.uuidString.lowercased(),
                    leaveTypeId: record.leave.typeID.uuidString.lowercased(), startDate: record.leave.startDate,
                    endDate: record.leave.endDate, reason: record.leave.reason,
                    workdays: Double(record.leave.workdays), revision: record.leave.revision,
                    overrideBalance: record.overrideNote == nil ? nil : true, overrideNote: record.overrideNote
                ))
            ).ok.body.json.data
            guard let status = LeaveStatus(rawValue: data.status.rawValue) else { throw APIProblem(.unreachable) }
            return try RecordedLeave(
                id: employeeUUID(data.id), status: status, workdays: employeeAmount(data.workdays),
                payrollMonths: data.payrollRevisionPeriods
            )
        }
    }
}

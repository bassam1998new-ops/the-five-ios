import CoreAuth
import Foundation

public enum WeekDay: String, Sendable, CaseIterable {
    case sun, mon, tue, wed, thu, fri, sat
}

public enum WeekDayRule: String, Sendable, CaseIterable {
    case working, off
    /// Follows what applies above this company.
    case inherits
}

public struct WorkShift: Sendable, Equatable, Hashable, Identifiable {
    public let id: UUID
    public let name: String
    /// `HH:mm` at the workplace.
    public let start: String?
    public let end: String?
    public let days: [WeekDay]
    public let assigned: Int
}

public struct ShiftPerson: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let name: String
    public let assigned: Bool
}

public struct WorkdayCount: Sendable, Equatable, Identifiable {
    public var id: String {
        day
    }

    public let day: String
    public let working: Int
    public let off: Int
    public let onLeave: Int
}

public struct WorkingDays: Sendable, Equatable {
    public let week: [WeekDay: WeekDayRule]
    /// The coming days as the current week has them.
    public let coming: [WorkdayCount]
}

/// A change to who works when. It is previewed first, then applied with what the preview returned.
public enum ScheduleChange: Sendable, Equatable {
    case shift(UUID, employees: [UUID])
    case week([WeekDay: WeekDayRule])
}

public struct SchedulePerson: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let name: String
    public let changes: Bool
}

/// Things a preview found that HR should know before confirming.
public enum ScheduleFinding: String, Sendable, CaseIterable {
    case missingHours, leaveOverlap, lockedPayroll, unknownHours, unknownDays, protected, identityReview,
         restorationReview
}

public struct SchedulePreview: Sendable, Equatable {
    public let canApply: Bool
    /// The website's code for why it cannot be applied.
    public let reason: String?
    let token: String
    let requestHash: String
    /// The first 25 people; `targetCount` is the real total.
    public let people: [SchedulePerson]
    public let targetCount: Int
    public let affectedCount: Int
    /// People with their own schedule, which the change replaces only when HR accepts that.
    public let customCount: Int
    /// Later assignments the change replaces only when HR accepts that.
    public let futureCount: Int
    public let findings: [ScheduleFinding: Int]

    public func confirmation(
        of change: ScheduleChange, replacingCustom: Bool, replacingFuture: Bool
    ) -> ScheduleConfirmation? {
        guard canApply, customCount == 0 || replacingCustom, futureCount == 0 || replacingFuture else { return nil }
        return ScheduleConfirmation(
            change: change, token: token, requestHash: requestHash, customCount: customCount, futureCount: futureCount
        )
    }
}

/// Exactly what is sent to apply a previewed change. A retry sends the same one with the same key.
public struct ScheduleConfirmation: Sendable, Equatable {
    public let change: ScheduleChange
    let token: String
    let requestHash: String
    let customCount: Int
    let futureCount: Int
}

public extension LiveAPI {
    func workShifts(_ scope: SessionScope) async -> Result<[WorkShift], APIProblem> {
        await read(scope) { client in
            let data = try await client.getAttendanceShifts().ok.body.json.data
            return try data.shifts.map { shift in
                try WorkShift(
                    id: AttendanceWire.id(shift.id), name: shift.name, start: shift.start, end: shift.end,
                    days: shift.days.compactMap { WeekDay(rawValue: $0.rawValue) }, assigned: shift.assigned
                )
            }
        }
    }

    func shiftPeople(_ scope: SessionScope, shift: UUID) async -> Result<[ShiftPerson], APIProblem> {
        await read(scope) { client in
            let data = try await client.getAttendanceShiftsIdPeople(path: .init(id: shift.uuidString.lowercased()))
                .ok.body.json.data
            return try data.people.map { person in
                try ShiftPerson(
                    id: AttendanceWire.id(person.employeeId), name: person.name, assigned: person.assigned
                )
            }
        }
    }

    func workingDays(_ scope: SessionScope) async -> Result<WorkingDays, APIProblem> {
        await read(scope) { client in
            let data = try await client.getAttendanceWorkingdays().ok.body.json.data
            var week: [WeekDay: WeekDayRule] = [:]
            for (key, value) in data.week.additionalProperties {
                if let day = WeekDay(rawValue: key), let rule = WeekDayRule(rawValue: value.rawValue) {
                    week[day] = rule
                }
            }
            // A week that cannot be read in full must not be edited as if the rest were inherited.
            guard week.count == WeekDay.allCases.count else { throw APIProblem(.unreachable) }
            let coming = try data.preview.map { row in
                try WorkdayCount(
                    day: AttendanceWire.day(row.date), working: row.working, off: row.off, onLeave: row.onLeave
                )
            }
            return WorkingDays(week: week, coming: coming)
        }
    }

    /// Asks what a change would do. Nothing is changed.
    func previewSchedule(
        _ scope: SessionScope, _ change: ScheduleChange
    ) async -> Result<SchedulePreview, APIProblem> {
        await read(scope) { client in
            switch change {
            case let .shift(shift, employees):
                let data = try await client.postAttendanceShiftsIdAssignmentpreview(
                    path: .init(id: shift.uuidString.lowercased()),
                    body: .json(.init(employeeIds: employees.map { $0.uuidString.lowercased() }))
                ).ok.body.json.data
                let summary = data.summary
                return try SchedulePreview(
                    canApply: data.canApply, reason: data.reason, token: data.token, requestHash: data.requestHash,
                    people: data.people.map {
                        try SchedulePerson(
                            id: AttendanceWire.id($0.employeeId), name: $0.name, changes: $0.changed
                        )
                    },
                    targetCount: summary.targetCount, affectedCount: summary.affectedCount,
                    customCount: summary.customCount, futureCount: summary.supersededFutureCount,
                    findings: [
                        .missingHours: summary.missingHoursCount, .leaveOverlap: summary.leaveOverlapCount,
                        .lockedPayroll: summary.lockedPayrollCount, .unknownHours: summary.unknownAfterCount,
                        .restorationReview: summary.restorationReviewCount,
                    ].filter { $0.value > 0 }
                )
            case let .week(week):
                let data = try await client.postAttendanceWorkingdaysPreview(
                    body: .json(.init(week: .init(additionalProperties: AttendanceWire.week(week))))
                ).ok.body.json.data
                let summary = data.summary
                return try SchedulePreview(
                    canApply: data.canApply, reason: data.reason, token: data.token, requestHash: data.requestHash,
                    people: data.people.map {
                        try SchedulePerson(
                            id: AttendanceWire.id($0.employeeId), name: $0.name, changes: $0.changed
                        )
                    },
                    targetCount: summary.targetCount, affectedCount: summary.affectedCount,
                    customCount: summary.customCount, futureCount: 0,
                    findings: [
                        .missingHours: summary.missingHoursCount, .leaveOverlap: summary.leaveOverlapCount,
                        .lockedPayroll: summary.lockedPayrollCount, .unknownDays: summary.unknownCount,
                        .protected: summary.protectedCount, .identityReview: summary.identityReviewCount,
                    ].filter { $0.value > 0 }
                )
            }
        }
    }

    func applySchedule(
        _ scope: SessionScope, key: UUID, _ confirmed: ScheduleConfirmation
    ) async -> Result<Bool, APIProblem> {
        await write(scope, key: key) { client, header in
            switch confirmed.change {
            case let .shift(shift, employees):
                let response = try await client.postAttendanceShiftsIdAssignment(
                    path: .init(id: shift.uuidString.lowercased()),
                    headers: .init(Idempotency_hyphen_Key: header),
                    body: .json(.init(
                        employeeIds: employees.map { $0.uuidString.lowercased() }, token: confirmed.token,
                        requestHash: confirmed.requestHash, customCount: confirmed.customCount,
                        futureCount: confirmed.futureCount
                    ))
                ).ok.body.json
                guard response.ok, try AttendanceWire.id(response.data.shiftId) == shift
                else { throw APIProblem(.unreachable) }
            case let .week(week):
                let response = try await client.postAttendanceWorkingdays(
                    headers: .init(Idempotency_hyphen_Key: header),
                    body: .json(.init(
                        week: .init(additionalProperties: AttendanceWire.week(week)),
                        token: confirmed.token, requestHash: confirmed.requestHash, customCount: confirmed.customCount
                    ))
                ).ok.body.json
                let returned = response.data.week.additionalProperties
                guard response.ok, returned.count == week.count,
                      week.allSatisfy({ returned[$0.key.rawValue]?.rawValue == $0.value.rawValue })
                else { throw APIProblem(.unreachable) }
            }
            return true
        }
    }
}

extension AttendanceWire {
    /// The week as a generated request body wants it.
    static func week<Rule: RawRepresentable>(
        _ week: [WeekDay: WeekDayRule]
    ) -> [String: Rule] where Rule.RawValue == String {
        week.reduce(into: [:]) { wire, entry in
            wire[entry.key.rawValue] = Rule(rawValue: entry.value.rawValue)
        }
    }
}

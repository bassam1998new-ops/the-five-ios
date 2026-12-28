import CoreAuth
import Foundation

/// What a day was for one person, in the website's own words. A new word stays readable.
public enum TeamDayState: String, Sendable, CaseIterable {
    case present
    case late
    case absent
    case pending
    case onLeave = "on_leave"
    case expected
    case notScheduled = "not_scheduled"
    case notStarted = "not_started"
    case left
    case notApplicable = "not_applicable"
    case setupNeeded = "configuration_needed"
    case future
    case identityReview = "identity_review"
    case unknown

    init(word: String, lateMinutes: Int? = nil) {
        let state = Self(rawValue: word) ?? .unknown
        self = state == .present && (lateMinutes ?? 0) > 0 ? .late : state
    }
}

public struct TeamPerson: Sendable, Equatable, Hashable, Identifiable {
    public let id: UUID
    public let name: String
    public let position: String?

    public init(id: UUID, name: String, position: String? = nil) {
        self.id = id
        self.name = name
        self.position = position
    }
}

public struct TeamDayRow: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let name: String
    public let state: TeamDayState
    /// `HH:mm` at the workplace.
    public let firstIn: String?
    public let lastOut: String?
    public let lateMinutes: Int?
}

public struct TeamDayNumbers: Sendable, Equatable {
    public let present: Int
    public let late: Int
    public let absent: Int
    public let pending: Int
    public let onLeave: Int
}

public struct TeamDaySheet: Sendable, Equatable {
    public let day: String
    public let evaluatedForCairoDate: String
    /// Nil when the server cannot yet say who was absent.
    public let numbers: TeamDayNumbers?
    public let people: [TeamDayRow]
}

/// The authoritative selected day's single person, never the rest of the organization's row list.
public struct SelectedTeamDay: Sendable, Equatable {
    public let day: String
    public let evaluatedForCairoDate: String
    public let person: TeamDayRow
}

public struct PersonMonthDay: Sendable, Equatable, Identifiable {
    public var id: String {
        day
    }

    public let day: String
    public let state: TeamDayState
    public let firstIn: String?
    public let lastOut: String?
    public let minutes: Int?
    public let lateMinutes: Int?
}

public struct PersonMonth: Sendable, Equatable {
    public let month: String
    public let name: String
    /// Nil when the server's total cannot be trusted or read.
    public let workedMinutes: Int?
    public let days: [PersonMonthDay]
}

public extension LiveAPI {
    func teamPeople(_ scope: SessionScope) async -> Result<[TeamPerson], APIProblem> {
        await read(scope) { client in
            let response = try await client.getAttendanceTeamPeople().ok.body.json
            guard response.ok else { throw APIProblem(.unreachable) }
            let people = try response.data.people.map { person in
                try TeamPerson(id: AttendanceWire.id(person.employeeId), name: employeeText(person.name),
                               position: person.position)
            }
            guard Set(people.map(\.id)).count == people.count else { throw APIProblem(.unreachable) }
            return people
        }
    }

    func teamDay(_ scope: SessionScope, day: String) async -> Result<TeamDaySheet, APIProblem> {
        await read(scope) { client in
            let response = try await client.getAttendanceTeamDay(query: .init(date: day)).ok.body.json
            let data = response.data
            guard response.ok, data.date == day, ServerDate.isDay(day),
                  ServerDate.isDay(data.evaluatedForCairoDate) else { throw APIProblem(.unreachable) }
            let people = try data.people.map { row in
                try selectedDayRow(
                    id: row.employeeId, name: row.name, state: row.state,
                    readings: (row.firstIn, row.lastOut), lateMin: row.lateMin
                )
            }
            guard Set(people.map(\.id)).count == people.count else { throw APIProblem(.unreachable) }
            let numbers = try data.numbers.map {
                guard [$0.present, $0.late, $0.missing, $0.pending, $0.onLeave].allSatisfy({ $0 >= 0 })
                else { throw APIProblem(.unreachable) }
                return TeamDayNumbers(
                    present: $0.present, late: $0.late, absent: $0.missing, pending: $0.pending, onLeave: $0.onLeave
                )
            }
            return TeamDaySheet(day: data.date, evaluatedForCairoDate: data.evaluatedForCairoDate,
                                numbers: numbers, people: people)
        }
    }

    func selectedTeamDay(
        _ scope: SessionScope, person: UUID, date: String
    ) async -> Result<SelectedTeamDay, APIProblem> {
        guard ServerDate.isDay(date) else { return .failure(APIProblem(.invalid)) }
        return await read(scope) { client in
            let response = try await client.getAttendanceTeamDay(
                query: .init(date: date, employeeId: person.uuidString.lowercased())
            ).ok.body.json
            let data = response.data
            guard response.ok, data.date == date, ServerDate.isDay(data.evaluatedForCairoDate)
            else { throw APIProblem(.unreachable) }
            guard let selected = data.person else { throw APIProblem(.notFound) }
            let row = try selectedDayRow(
                id: selected.employeeId, name: selected.name, state: selected.state,
                readings: (selected.firstIn, selected.lastOut), lateMin: selected.lateMin
            )
            guard row.id == person else { throw APIProblem(.unreachable) }
            // This route can also return the all-org projection. Never retain it for the selected person.
            return SelectedTeamDay(day: date, evaluatedForCairoDate: data.evaluatedForCairoDate, person: row)
        }
    }

    func personMonth(_ scope: SessionScope, person: UUID, month: String) async -> Result<PersonMonth, APIProblem> {
        await read(scope) { client in
            let response = try await client.getAttendanceTeamPeopleIdMonth(
                path: .init(id: person.uuidString.lowercased()), query: .init(month: month)
            ).ok.body.json
            let data = response.data
            guard response.ok, data.month == month, try AttendanceWire.id(data.person.employeeId) == person else {
                throw APIProblem(.unreachable)
            }
            let days = try data.days.map { row in
                let late = try checkedLateMinutes(row.lateMin)
                return try PersonMonthDay(
                    day: AttendanceWire.day(row.date), state: TeamDayState(word: row.state, lateMinutes: late),
                    firstIn: AttendanceWire.clock(row.firstIn), lastOut: AttendanceWire.clock(row.lastOut),
                    minutes: row.minutes, lateMinutes: late
                )
            }
            guard days.allSatisfy({ $0.day.hasPrefix(month + "-") }),
                  Set(days.map(\.day)).count == days.count else { throw APIProblem(.unreachable) }
            return try PersonMonth(
                month: data.month, name: employeeText(data.person.name),
                workedMinutes: AttendanceWire.workedMinutes(data.summary.hours, days: days), days: days
            )
        }
    }
}

private func checkedLateMinutes(_ value: Double?) throws -> Int? {
    guard let value else { return nil }
    guard value.isFinite, value >= 0, value.rounded() < Double(Int.max)
    else { throw APIProblem(.unreachable) }
    return Int(value.rounded())
}

private func selectedDayRow(
    id: String, name: String, state: String, readings: (firstIn: String?, lastOut: String?), lateMin: Double?
) throws -> TeamDayRow {
    let late = try checkedLateMinutes(lateMin)
    return try TeamDayRow(
        id: AttendanceWire.id(id), name: employeeText(name),
        state: TeamDayState(word: state, lateMinutes: late),
        firstIn: AttendanceWire.clock(readings.firstIn), lastOut: AttendanceWire.clock(readings.lastOut),
        lateMinutes: late
    )
}

extension AttendanceWire {
    /// The server sends a clock reading either as `HH:mm` or as an instant.
    static func clock(_ text: String?) -> String? {
        text.map { ServerDate.instant($0).map(WorkplaceTime.clock(of:)) ?? $0 }
    }

    /// Reads "12h 5m". A zero total beside days that have both readings was never added up.
    static func workedMinutes(_ text: String, days: [PersonMonthDay]) -> Int? {
        let parts = text.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard parts.count == 2, parts[0] <= (Int.max - parts[1]) / 60 else { return nil }
        let total = parts[0] * 60 + parts[1]
        let uncounted = days.contains { $0.minutes == nil && $0.firstIn != nil && $0.lastOut != nil }
        return total == 0 && uncounted ? nil : total
    }
}

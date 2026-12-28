import CoreAuth
import Foundation

/// The server's current Cairo schedule, independent of recorded attendance and permission to punch.
public struct OwnWorkday: Equatable, Sendable {
    public enum State: String, Equatable, Sendable {
        case working, off, unknown
        case notApplicable = "not_applicable"
    }

    public enum Source: String, Equatable, Sendable {
        case none
        case personShift = "person_shift"
        case payrollShift = "payroll_shift"
        case orgDefault = "org_default"
        case payrollDefault = "payroll_default"
        case personOverride = "person_override"
        case defaultOverride = "default_override"
    }

    public struct Hours: Equatable, Sendable {
        public let start: String
        public let end: String?
        public let dailyHours: Double
    }

    public let day: String
    public let state: State
    public let source: Source
    public let hours: Hours?
    public let name: String?
}

public extension LiveAPI {
    /// The endpoint takes no date or employee selector. Check its returned current date against
    /// the caller's expected Cairo day rather than relabelling a schedule received at midnight.
    func ownWorkday(_ scope: SessionScope, expectedDay: String) async -> Result<OwnWorkday, APIProblem> {
        guard ServerDate.isDay(expectedDay) else { return .failure(APIProblem(.invalid)) }
        return await read(scope) { client in
            let response = try await client.getAttendanceMeWorkday().ok.body.json
            let data = response.data
            guard response.ok, data.date == expectedDay,
                  let state = OwnWorkday.State(rawValue: data.schedule.state.rawValue),
                  let source = OwnWorkday.Source(rawValue: data.schedule.source.rawValue)
            else {
                throw APIProblem(.unreachable)
            }
            let hours = try data.schedule.hours.map { hours in
                guard Self.isWallClock(hours.start), hours.end.map(Self.isWallClock) ?? true,
                      hours.dailyHours.isFinite, hours.dailyHours > 0, hours.dailyHours <= 24
                else {
                    throw APIProblem(.unreachable)
                }
                return OwnWorkday.Hours(start: hours.start, end: hours.end, dailyHours: hours.dailyHours)
            }
            return OwnWorkday(day: data.date, state: state, source: source, hours: hours, name: data.schedule.name)
        }
    }

    private static func isWallClock(_ value: String) -> Bool {
        value.range(of: #"^([01]\d|2[0-3]):[0-5]\d$"#, options: .regularExpression) != nil
    }
}

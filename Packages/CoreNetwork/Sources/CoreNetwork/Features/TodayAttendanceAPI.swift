import CoreAuth
import Foundation

/// The signed-in person's own punches today. Only what the server recorded is set.
public struct TodayAttendance: Equatable, Sendable {
    /// `present` or `late`. Nil when the server sends no word the app knows.
    public let state: AttendanceState?
    public let checkedInAt: Date?
    public let checkedOutAt: Date?
}

public extension LiveAPI {
    /// Nil means the server holds nothing for today.
    func todayAttendance(_ scope: SessionScope, employeeID: UUID) async -> Result<TodayAttendance?, APIProblem> {
        await read(scope) { client in
            let data = try await client.getHomeDashboard().ok.body.json.data
            guard let today = data.todayAttendance else { return nil }
            // Never show punches that belong to another record.
            guard try data.viewer.employeeId.map({ try AttendanceWire.id($0) }) == employeeID else {
                throw APIProblem(.unreachable)
            }
            let state: AttendanceState? = switch today.status {
            case "present": .present
            case "late": .late
            default: nil
            }
            let value = try TodayAttendance(
                state: state, checkedInAt: AttendanceWire.instant(ifPresent: today.checkedInAt),
                checkedOutAt: AttendanceWire.instant(ifPresent: today.checkedOutAt)
            )
            return value.state == nil && value.checkedInAt == nil && value.checkedOutAt == nil ? nil : value
        }
    }
}

import CoreAuth
import Foundation

/// A selected record's server-evaluated review fact, never a write grant, adjustment or receipt.
public struct ManualAttendanceEligibility: Sendable, Equatable {
    public let employeeID: UUID
    public let date: String
    public let evaluatedForCairoDate: String
    public let reviewEligible: Bool

    public init?(employeeID: UUID, date: String, evaluatedForCairoDate: String, reviewEligible: Bool) {
        guard Self.isReviewDate(date, evaluatedOn: evaluatedForCairoDate) else { return nil }
        self.employeeID = employeeID
        self.date = date
        self.evaluatedForCairoDate = evaluatedForCairoDate
        self.reviewEligible = reviewEligible
    }

    /// The existing server calendar window. Matching it is only a date check, never eligibility.
    public static func isReviewDate(_ date: String, evaluatedOn today: String) -> Bool {
        guard ServerDate.isDay(date), ServerDate.isDay(today),
              let oldest = WorkplaceTime.day(today, adding: -366)
        else { return false }
        return date >= oldest && date < today
    }
}

public extension LiveAPI {
    /// Local draft only: the server's selected review fact does not perform manual attendance.
    func manualAttendanceEligibility(
        _ scope: SessionScope, employee: UUID, date: String
    ) async -> Result<ManualAttendanceEligibility, APIProblem> {
        guard ServerDate.isDay(date) else { return .failure(.init(.invalid)) }
        return await read(scope) { client in
            let payload = try await client.getAttendanceTeamPeopleIdManualentryeligibility(
                path: .init(id: employee.uuidString.lowercased()), query: .init(date: date)
            ).ok.body.json
            guard payload.ok else { throw APIProblem(.unreachable) }
            let data = payload.data
            guard try AttendanceWire.id(data.employeeId) == employee, data.date == date,
                  let fact = ManualAttendanceEligibility(employeeID: employee, date: data.date,
                                                         evaluatedForCairoDate: data.evaluatedForCairoDate,
                                                         reviewEligible: data.reviewEligible)
            else { throw APIProblem(.unreachable) }
            return fact
        }
    }
}

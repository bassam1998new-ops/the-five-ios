import CoreAuth
import Foundation

/// The signed-in person's home figures from the server.
public struct ManagementDashboard: Equatable, Sendable {
    public struct Activity: Equatable, Sendable, Identifiable {
        public let id: String
        public let title: String
        public let occurredAt: Date
    }

    public let daysPresent: Int
    public let daysLate: Int
    public let daysAbsent: Int
    public let workedMinutes: Int
    public let pendingApprovals: Int
    public let unreadNotifications: Int
    public let activity: [Activity]
}

public extension LiveAPI {
    func managementDashboard(_ scope: SessionScope) async -> Result<ManagementDashboard, APIProblem> {
        await read(scope) { client in
            let data = try await client.getHomeDashboard().ok.body.json.data
            let week = data.weekSummary
            let counts = [
                week.daysPresent, week.daysLate, week.daysAbsent, week.totalMinutes,
                data.pendingApprovalsCount, data.unreadNotificationsCount,
            ]
            guard counts.allSatisfy({ $0 >= 0 }) else { throw APIProblem(.unreachable) }
            let activity = try data.recentActivity.map { row in
                let plain = Date.ISO8601FormatStyle()
                let precise = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
                guard let date = (try? precise.parse(row.occurredAt)) ?? (try? plain.parse(row.occurredAt))
                else { throw APIProblem(.unreachable) }
                return ManagementDashboard.Activity(id: row.id, title: row.title, occurredAt: date)
            }
            return ManagementDashboard(
                daysPresent: week.daysPresent, daysLate: week.daysLate, daysAbsent: week.daysAbsent,
                workedMinutes: week.totalMinutes, pendingApprovals: data.pendingApprovalsCount,
                unreadNotifications: data.unreadNotificationsCount, activity: activity
            )
        }
    }
}

import CoreAuth
import Foundation

/// The signed-in person's home figures from the server.
public struct ManagementDashboard: Equatable, Sendable {
    public struct Activity: Equatable, Sendable, Identifiable {
        public let id: String
        public let title: String
        public let occurredAt: Date
    }

    /// The viewer may see the week, but the server has no honest number for it.
    public let weekNotCounted: Bool
    /// Nil when this viewer may not see attendance, or the week is not counted.
    public let daysPresent: Int?
    public let daysLate: Int?
    /// Nil when this viewer decides nothing.
    public let pendingApprovals: Int?
    public let unreadNotifications: Int
    public let activity: [Activity]
}

public extension LiveAPI {
    func managementDashboard(_ scope: SessionScope) async -> Result<ManagementDashboard, APIProblem> {
        await read(scope) { client in
            let response = try await client.getHomeDashboard().ok.body.json
            guard response.ok,
                  response.data.viewer.userId.lowercased() == scope.userID.lowercased(),
                  response.data.viewer.orgId.lowercased() == scope.organizationID.lowercased()
            else { throw APIProblem(.unreachable) }
            let data = response.data
            let week = data.weekSummary
            let counts = [
                week?.daysPresent, week?.daysLate, data.pendingApprovalsCount, data.unreadNotificationsCount,
            ]
            guard counts.compactMap(\.self).allSatisfy({ $0 >= 0 }) else { throw APIProblem(.unreachable) }
            let activity = try data.recentActivity.map { row in
                let plain = Date.ISO8601FormatStyle()
                let precise = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
                guard let date = (try? precise.parse(row.occurredAt)) ?? (try? plain.parse(row.occurredAt))
                else { throw APIProblem(.unreachable) }
                return ManagementDashboard.Activity(id: row.id, title: row.title, occurredAt: date)
            }
            return ManagementDashboard(
                weekNotCounted: data.weekNotCounted == true,
                daysPresent: week?.daysPresent, daysLate: week?.daysLate,
                pendingApprovals: data.pendingApprovalsCount,
                unreadNotifications: data.unreadNotificationsCount, activity: activity
            )
        }
    }
}

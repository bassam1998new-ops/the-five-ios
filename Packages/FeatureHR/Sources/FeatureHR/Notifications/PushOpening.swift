import CoreContracts
import CoreNetwork

/// Where a tapped push message leads.
public enum PushOpening: Equatable, Sendable {
    case page(HRSpaceDestination)
    /// Shows the notification list. `refused` when the app has the page but this person may not see it.
    case notificationList(refused: Bool)

    /// The same pages and the same permission check as a tapped row in the notification list.
    /// - Parameter allowed: the pages this person may open, in any space.
    public init(_ kind: PushPayload.Kind, features: Set<String>, allowed: (HRSpaceDestination) -> Bool) {
        var refused = false
        for link in Self.links(kind) {
            switch NotificationRouting.target(for: link, features: features, allowed: allowed) {
            case let .page(destination):
                self = .page(destination)
                return
            case .refused:
                refused = true
            case .nothing:
                break
            }
        }
        self = .notificationList(refused: refused)
    }

    /// The website paths the server puts on the matching notification, tried in order.
    private static func links(_ kind: PushPayload.Kind) -> [String] {
        switch kind {
        case .leaveRequested, .leaveWithdrawn, .leaveReplied: ["/leaves"]
        case .leaveApproved, .leaveRejected, .leaveQuestion: ["/leave-mine"]
        // A decision or a question on an attendance correction links home.
        case .attendanceApproved, .attendanceRejected, .attendanceQuestion: ["/home"]
        case .hiring: ["/pipeline", "/candidates"]
        case .payroll: ["/payroll/run"]
        // Too broad to name one page. A permission change is silent and is never tapped.
        case .leave, .attendance, .approval, .permissionsUpdated, .other: []
        }
    }
}

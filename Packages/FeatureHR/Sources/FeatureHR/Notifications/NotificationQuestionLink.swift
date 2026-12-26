import CoreContracts
import Foundation

/// The web bell names two different subjects. A management request UUID is not a payslip item UUID.
/// Only the exact authenticated paths are accepted; malformed question links never open a generic page.
enum NotificationQuestionLink: Hashable, Sendable {
    case management(UUID)
    case employee(UUID)

    enum Match: Equatable {
        case unrelated
        case invalid
        case question(NotificationQuestionLink)
    }

    static func match(_ section: String?) -> Match {
        guard let section else { return .unrelated }
        for (prefix, management) in [("/requests/payroll", true), ("/payslips-mine/help", false)] {
            guard section == prefix || section.hasPrefix(prefix + "/")
                || section.hasPrefix(prefix + "?") || section.hasPrefix(prefix + "#") else { continue }
            guard section.hasPrefix(prefix + "/") else { return .invalid }
            let tail = String(section.dropFirst(prefix.count + 1))
            guard tail.count == 36, let id = UUID(uuidString: tail) else { return .invalid }
            return .question(management ? .management(id) : .employee(id))
        }
        return .unrelated
    }

    func isAllowed(features: Set<HRServerFeature>, allowed: (HRSpaceDestination) -> Bool) -> Bool {
        switch self {
        case .management:
            // This is a preliminary screen gate only. The detail API independently enforces
            // payroll management, salary visibility, subject and current session authority.
            features.contains(.payroll) && allowed(.management(.requests)) && allowed(.management(.payrollOverview))
        case .employee:
            features.contains(.payslips) && allowed(.employee(.payslips))
        }
    }
}

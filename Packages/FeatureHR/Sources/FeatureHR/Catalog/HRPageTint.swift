import CoreContracts
import DesignSystem
import SwiftUI

/// The colour of a page's icon. Pages about the same thing share one colour in both spaces.
public extension HRSpaceDestination {
    var tint: Color {
        switch self {
        case let .management(page): page.tint
        case let .employee(page): page.tint
        }
    }
}

private extension EmployeeSpaceDestination {
    var tint: Color {
        switch self {
        case .home, .me: Color.five.moduleAccentFinance
        case .leave: Color.five.moduleAccentLeave
        case .payslips: Color.five.moduleAccentPayroll
        case .attendance, .checkIn: Color.five.moduleAccentAttendance
        case .documents: Color.five.moduleAccentPolicies
        case .requests: Color.five.moduleAccentRequests
        }
    }
}

private extension ManagementSpaceDestination {
    var tint: Color {
        switch self {
        case .home, .finance, .reports, .profile: Color.five.moduleAccentFinance
        case .requests, .tasks, .support: Color.five.moduleAccentRequests
        case .leaves, .calendar: Color.five.moduleAccentLeave
        case .attendance: Color.five.moduleAccentAttendance
        case .workplaces, .projects, .assets, .updates: Color.five.moduleAccentWorkplace
        case .people, .hiringPipeline, .candidates, .roles, .hiringLinks: Color.five.moduleAccentTeam
        case .documents: Color.five.moduleAccentPolicies
        case .payrollOverview, .payrollEmployees, .payrollRuns, .payrollHistory, .payrollSettings:
            Color.five.moduleAccentPayroll
        case .dina, .automations: Color.five.primaryAction
        case .audit, .settings: Color.five.inkTertiary
        }
    }
}

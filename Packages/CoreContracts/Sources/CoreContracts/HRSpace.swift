/// Presentation spaces within HR, not additional products or permission names.
public enum HRSpace: CaseIterable, Hashable, Sendable {
    case management
    case employee
}

/// The web Employee navigation and its own check-in flow.
public enum EmployeeSpaceDestination: CaseIterable, Hashable, Sendable {
    case home
    case attendance
    case payslips
    case leave
    case documents
    case me
    case checkIn

    public var requiresVerifiedEmployee: Bool {
        switch self {
        case .home, .me: false
        case .attendance, .payslips, .leave, .documents, .checkIn: true
        }
    }
}

/// Native identifiers for reviewed management surfaces, not wire capability keys.
/// A destination remains hidden until implemented and independently granted.
public enum ManagementSpaceDestination: CaseIterable, Hashable, Sendable {
    case home
    case people
    case documents
    case assets
    case leaves
    case projects
    case checkIn
    case workplaces
    case attendance
    case requests
    case hiringPipeline
    case candidates
    case roles
    case hiringLinks
    case calendar
    case imports
    case archive
    case payrollOverview
    case payrollEmployees
    case payrollRuns
    case payrollHistory
    case payrollSettings
    case finance
    case reports
    case organizationOverview
    case audit
    case developer
    case dina
    case automations
    case tasks
    case settings
    case profile
    case updates
    case support
}

/// A Home in one space is never interchangeable with the other Home.
public enum HRSpaceDestination: Hashable, Sendable {
    case management(ManagementSpaceDestination)
    case employee(EmployeeSpaceDestination)

    public var space: HRSpace {
        switch self {
        case .management: .management
        case .employee: .employee
        }
    }

    public var requiresVerifiedEmployee: Bool {
        if case let .employee(destination) = self {
            return destination.requiresVerifiedEmployee
        }
        return false
    }

    public static func ordered(for space: HRSpace) -> [Self] {
        switch space {
        case .management: ManagementSpaceDestination.allCases.map(management)
        case .employee: EmployeeSpaceDestination.allCases.map(employee)
        }
    }
}

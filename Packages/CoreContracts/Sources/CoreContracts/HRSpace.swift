/// Presentation spaces within HR, not additional products or permission names.
public enum HRSpace: CaseIterable, Hashable, Sendable {
    case management
    case employee
}

/// The pages of a person's own space, in the order lists show them.
public enum EmployeeSpaceDestination: CaseIterable, Hashable, Sendable {
    case home
    case leave
    case payslips
    case attendance
    case checkIn
    case documents
    case requests
    case me
}

/// The pages of the management space, in the order lists show them. A page is added here together
/// with its screen, never before it.
public enum ManagementSpaceDestination: CaseIterable, Hashable, Sendable {
    case home
    case requests
    case people
    case leaves
    case attendance
    case workplaces
    case projects
    case documents
    case assets
    case tasks
    case hiringPipeline
    case candidates
    case roles
    case hiringLinks
    case calendar
    case payrollOverview
    case payrollEmployees
    case payrollRuns
    case payrollHistory
    case payrollSettings
    case finance
    case reports
    case audit
    case dina
    case automations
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

    public static func ordered(for space: HRSpace) -> [Self] {
        switch space {
        case .management: ManagementSpaceDestination.allCases.map(management)
        case .employee: EmployeeSpaceDestination.allCases.map(employee)
        }
    }
}

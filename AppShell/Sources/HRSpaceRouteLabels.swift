import CoreContracts

/// Native tab roots mirror the reviewed web space grouping; no unimplemented leaf makes a tab.
enum HRSpaceTab: Hashable, Sendable {
    case home
    case attendance
    case payslips
    case leave
    case me
    case people
    case hiring
    case payroll
    case more

    static func ordered(for space: HRSpace) -> [Self] {
        switch space {
        case .employee: [.home, .attendance, .payslips, .leave, .me]
        case .management: [.home, .people, .hiring, .payroll, .more]
        }
    }

    var titleKey: String {
        switch self {
        case .home: "shell.home"
        case .attendance: "space.route.attendance"
        case .payslips: "space.route.payslips"
        case .leave: "shell.leave"
        case .me: "space.me"
        case .people: "space.route.people"
        case .hiring: "space.route.hiring"
        case .payroll: "space.route.payroll"
        case .more: "space.route.more"
        }
    }

    var symbol: String {
        switch self {
        case .home: "house"
        case .attendance: "clock"
        case .payslips: "doc.text"
        case .leave: "calendar"
        case .me: "person.crop.circle"
        case .people: "person.2"
        case .hiring: "person.badge.plus"
        case .payroll: "creditcard"
        case .more: "ellipsis.circle"
        }
    }
}

extension HRSpaceDestination {
    var shellTab: HRSpaceTab {
        switch self {
        case let .employee(destination):
            switch destination {
            case .home, .documents, .checkIn: .home
            case .attendance: .attendance
            case .payslips: .payslips
            case .leave: .leave
            case .me: .me
            }
        case let .management(destination):
            switch destination {
            case .home, .requests: .home
            case .people, .documents, .assets, .leaves, .projects, .checkIn, .workplaces, .attendance: .people
            case .hiringPipeline, .candidates, .roles, .hiringLinks, .calendar, .imports, .archive: .hiring
            case .payrollOverview, .payrollEmployees, .payrollRuns, .payrollHistory, .payrollSettings: .payroll
            case .finance, .reports, .organizationOverview, .audit, .developer, .dina, .automations, .tasks,
                 .settings, .profile, .updates, .support: .more
            }
        }
    }

    var shellTitleKey: String {
        switch self {
        case let .employee(destination):
            switch destination {
            case .home: "shell.home"
            case .attendance: "space.route.attendance"
            case .payslips: "space.route.payslips"
            case .leave: "shell.leave"
            case .documents: "space.route.documents"
            case .me: "space.me"
            case .checkIn: "space.route.checkIn"
            }
        case let .management(destination):
            switch destination {
            case .home: "shell.home"
            case .people: "space.route.people"
            case .documents: "space.route.documents"
            case .assets: "space.route.assets"
            case .leaves: "shell.leave"
            case .projects: "space.route.projects"
            case .checkIn: "space.route.checkIn"
            case .workplaces: "space.route.workplaces"
            case .attendance: "space.route.attendance"
            case .requests: "space.route.requests"
            case .hiringPipeline: "space.route.pipeline"
            case .candidates: "space.route.candidates"
            case .roles: "space.route.roles"
            case .hiringLinks: "space.route.hiringLinks"
            case .calendar: "space.route.calendar"
            case .imports: "space.route.import"
            case .archive: "space.route.archive"
            case .payrollOverview: "space.route.payroll"
            case .payrollEmployees: "space.route.payrollEmployees"
            case .payrollRuns: "space.route.payrollRuns"
            case .payrollHistory: "space.route.payrollHistory"
            case .payrollSettings: "space.route.payrollSettings"
            case .finance: "space.route.finance"
            case .reports: "space.route.reports"
            case .organizationOverview: "space.route.organizationOverview"
            case .audit: "space.route.audit"
            case .developer: "space.route.developer"
            case .dina: "space.route.dina"
            case .automations: "space.route.automations"
            case .tasks: "space.route.tasks"
            case .settings: "space.route.settings"
            case .profile: "space.route.profile"
            case .updates: "space.route.updates"
            case .support: "space.route.support"
            }
        }
    }
}

extension HRSpaceDestination {
    /// The icon beside this page's name in a list of pages.
    var symbol: String {
        guard case let .management(destination) = self else { return shellTab.symbol }
        return switch destination {
        case .home: "house"
        case .people: "person.2"
        case .documents: "folder"
        case .assets: "laptopcomputer"
        case .leaves, .calendar: "calendar"
        case .projects: "square.stack.3d.up"
        case .checkIn: "location"
        case .workplaces: "building.2"
        case .attendance: "clock"
        case .requests: "tray"
        case .hiringPipeline: "rectangle.split.3x1"
        case .candidates: "person.crop.rectangle.stack"
        case .roles: "briefcase"
        case .hiringLinks: "link"
        case .imports: "square.and.arrow.down"
        case .archive: "archivebox"
        case .payrollOverview: "creditcard"
        case .payrollEmployees: "person.text.rectangle"
        case .payrollRuns: "play.rectangle"
        case .payrollHistory: "clock.arrow.circlepath"
        case .payrollSettings: "slider.horizontal.3"
        case .finance: "banknote"
        case .reports: "chart.bar"
        case .organizationOverview: "rectangle.3.group"
        case .audit: "list.bullet.rectangle"
        case .developer: "chevron.left.forwardslash.chevron.right"
        case .dina: "sparkles"
        case .automations: "bolt"
        case .tasks: "checklist"
        case .settings: "gearshape"
        case .profile: "person.crop.circle"
        case .updates: "megaphone"
        case .support: "questionmark.circle"
        }
    }
}

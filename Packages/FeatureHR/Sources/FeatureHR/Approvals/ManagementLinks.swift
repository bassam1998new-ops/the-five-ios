import CoreContracts

/// The other management pages, grouped for the home page. Titles are the shell's own page names.
enum ManagementLinks {
    struct Group: Equatable {
        let titleKey: String
        let pages: [ManagementSpaceDestination]
    }

    private static let all: [Group] = [
        Group(titleKey: "home.group.work", pages: [
            .people, .leaves, .attendance, .checkIn, .workplaces, .projects, .documents, .assets, .tasks,
        ]),
        Group(titleKey: "home.group.hiring", pages: [
            .hiringPipeline, .candidates, .roles, .hiringLinks, .calendar, .imports, .archive,
        ]),
        Group(titleKey: "home.group.payroll", pages: [
            .payrollOverview, .payrollEmployees, .payrollRuns, .payrollHistory, .payrollSettings,
        ]),
        Group(titleKey: "home.group.company", pages: [
            .finance, .reports, .organizationOverview, .audit, .developer, .dina, .automations, .settings,
        ]),
        Group(titleKey: "home.group.you", pages: [.profile, .updates, .support]),
    ]

    /// Only pages this person may open. Requests has its own place at the top of home.
    static func groups(_ permitted: Set<HRSpaceDestination>) -> [Group] {
        all.compactMap { group in
            let pages = group.pages.filter { permitted.contains(.management($0)) }
            return pages.isEmpty ? nil : Group(titleKey: group.titleKey, pages: pages)
        }
    }

    static func titleKey(_ page: ManagementSpaceDestination) -> String {
        switch page {
        case .home: "shell.home"
        case .leaves: "shell.leave"
        case .hiringPipeline: "space.route.pipeline"
        case .imports: "space.route.import"
        case .payrollOverview: "space.route.payroll"
        default: "space.route.\(page)"
        }
    }

    static func symbol(_ page: ManagementSpaceDestination) -> String {
        switch page {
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

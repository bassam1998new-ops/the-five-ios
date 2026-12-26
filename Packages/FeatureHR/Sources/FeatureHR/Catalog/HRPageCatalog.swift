import CoreContracts

/// Everything the app knows about one page besides its screen.
public struct HRPageEntry: Sendable {
    public let titleKey: String
    public let symbol: String
    public let tab: HRSpaceTab
    /// Where the management home page lists it. Nil when it is not in that list.
    let group: HRHomeGroup?
    /// The server feature it needs. Nil needs none.
    let feature: HRServerFeature?
    /// Narrow extra feature gates where a page depends on more than one available service.
    let additionalFeatures: Set<HRServerFeature>
    let need: HRPageNeed

    /// A short name for screen tests.
    var testName: String {
        titleKey.split(separator: ".").last.map(String.init) ?? titleKey
    }

    fileprivate init(
        _ titleKey: String, _ symbol: String, tab: HRSpaceTab, group: HRHomeGroup? = nil,
        feature: HRServerFeature? = nil, additionalFeatures: Set<HRServerFeature> = [], need: HRPageNeed
    ) {
        self.titleKey = titleKey
        self.symbol = symbol
        self.tab = tab
        self.group = group
        self.feature = feature
        self.additionalFeatures = additionalFeatures
        self.need = need
    }
}

/// The feature catalogue: the one list of pages, with each page's name, icon, place, server feature
/// and permission. Its screen is in `HRFeaturePages`, and website links are in `HRLinks`.
///
/// To add a page, add its case in `CoreContracts`; the compiler then asks for its entry and its screen.
/// A page never checks its own feature or permission again: it exists only when both hold.
public extension HRSpaceDestination {
    var entry: HRPageEntry {
        switch self {
        case let .management(page): page.entry
        case let .employee(page): page.entry
        }
    }
}

private extension EmployeeSpaceDestination {
    var entry: HRPageEntry {
        switch self {
        case .home:
            HRPageEntry("shell.home", "house", tab: .home, need: .nothing)
        case .leave:
            HRPageEntry("shell.leave", "calendar", tab: .leave, feature: .leave, need: .employeeRecord)
        case .payslips:
            HRPageEntry(
                "space.route.payslips", "banknote", tab: .payslips, feature: .payslips, need: .employeeRecord
            )
        // Corrections work without the attendance month, so this page needs no server feature.
        case .attendance:
            HRPageEntry("space.route.attendance", "clock", tab: .attendance, need: .employeeRecord)
        case .checkIn:
            HRPageEntry(
                "space.route.checkIn", "location", tab: .home, feature: .checkin, need: .employeeRecord
            )
        case .documents:
            HRPageEntry(
                "space.route.documents", "doc.text", tab: .home, feature: .documents, need: .employeeRecord
            )
        // The server has no switch for these requests.
        case .requests:
            HRPageEntry("space.route.myRequests", "paperplane", tab: .home, need: .employeeRecord)
        case .me:
            HRPageEntry("space.me", "person.crop.circle", tab: .me, need: .nothing)
        }
    }
}

private extension ManagementSpaceDestination {
    var entry: HRPageEntry {
        switch self {
        case .home:
            HRPageEntry("shell.home", "house", tab: .home, need: .nothing)
        case .requests:
            HRPageEntry(
                "space.route.requests", "tray", tab: .home, feature: .leave,
                need: .beyondSelf([.leaves, .attendance, .people])
            )
        case .people:
            HRPageEntry(
                "space.route.people", "person.2", tab: .people, group: .work, feature: .people,
                need: .beyondSelf([.people])
            )
        case .leaves:
            HRPageEntry(
                "shell.leave", "calendar", tab: .people, group: .work, feature: .leave, need: .beyondSelf([.leaves])
            )
        // The server refuses a team reach for everyone's records and the company's places.
        case .attendance:
            HRPageEntry(
                "space.route.attendance", "clock", tab: .people, group: .work, feature: .attendanceTeam,
                need: .everyone(.attendance)
            )
        case .workplaces:
            HRPageEntry(
                "space.route.workplaces", "building.2", tab: .people, group: .work, feature: .attendanceTeam,
                need: .everyone(.attendance)
            )
        case .projects:
            HRPageEntry(
                "space.route.projects", "square.stack.3d.up", tab: .people, group: .work, feature: .projects,
                need: .beyondSelf([.projects])
            )
        case .documents:
            HRPageEntry(
                "space.route.documents", "folder", tab: .people, group: .work, feature: .documents,
                need: .beyondSelf([.documents])
            )
        case .assets:
            HRPageEntry(
                "space.route.assets", "laptopcomputer", tab: .people, group: .work, feature: .assets,
                need: .beyondSelf([.assets])
            )
        case .tasks:
            HRPageEntry(
                "space.route.tasks", "checklist", tab: .more, group: .work, feature: .tasks, need: .any(.tasks)
            )
        case .hiringPipeline:
            HRPageEntry(
                "space.route.pipeline", "rectangle.split.3x1", tab: .hiring, group: .hiring, feature: .hiring,
                need: .beyondSelf([.pipeline])
            )
        case .candidates:
            HRPageEntry(
                "space.route.candidates", "person.crop.rectangle.stack", tab: .hiring, group: .hiring, feature: .hiring,
                need: .beyondSelf([.candidates])
            )
        case .roles:
            HRPageEntry(
                "space.route.roles", "briefcase", tab: .hiring, group: .hiring, feature: .hiring,
                need: .beyondSelf([.roles])
            )
        case .hiringLinks:
            HRPageEntry(
                "space.route.hiringLinks", "link", tab: .hiring, group: .hiring, feature: .hiring,
                need: .beyondSelf([.roles])
            )
        case .calendar:
            HRPageEntry(
                "space.route.calendar", "calendar", tab: .hiring, group: .hiring, feature: .calendar,
                need: .beyondSelf([.calendar])
            )
        case .payrollOverview:
            HRPageEntry(
                "space.route.payroll", "creditcard", tab: .payroll, group: .payroll, feature: .payroll,
                need: .beyondSelf([.payroll])
            )
        case .payrollEmployees:
            HRPageEntry(
                "space.route.payrollEmployees", "person.text.rectangle", tab: .payroll, group: .payroll,
                feature: .payroll, need: .beyondSelf([.payroll])
            )
        case .payrollRuns:
            HRPageEntry(
                "space.route.payrollRuns", "play.rectangle", tab: .payroll, group: .payroll, feature: .payroll,
                need: .beyondSelf([.payroll])
            )
        case .payrollHistory:
            HRPageEntry(
                "space.route.payrollHistory", "clock.arrow.circlepath", tab: .payroll, group: .payroll,
                feature: .payroll, need: .beyondSelf([.payroll])
            )
        case .payrollSettings:
            HRPageEntry(
                "space.route.payrollSettings", "slider.horizontal.3", tab: .payroll, group: .payroll, feature: .payroll,
                need: .beyondSelf([.payroll])
            )
        case .finance:
            HRPageEntry(
                "space.route.finance", "banknote", tab: .more, group: .company, feature: .finance,
                additionalFeatures: [.payroll, .reportCharts], need: .everyoneIn([.finance, .payroll])
            )
        case .reports:
            HRPageEntry(
                "space.route.reports", "chart.bar", tab: .more, group: .company, feature: .reports,
                need: .beyondSelf([.reports])
            )
        case .audit:
            HRPageEntry(
                "space.route.audit", "list.bullet.rectangle", tab: .more, group: .company, feature: .audit,
                need: .beyondSelf([.audit])
            )
        case .dina:
            HRPageEntry(
                "space.route.dina", "sparkles", tab: .more, group: .company, feature: .dina, need: .beyondSelf([.dina])
            )
        case .automations:
            HRPageEntry(
                "space.route.automations", "bolt", tab: .more, group: .company, feature: .dina,
                need: .beyondSelf([.dina])
            )
        case .settings:
            HRPageEntry(
                "space.route.settings", "gearshape", tab: .more, group: .company, feature: .company,
                need: .beyondSelf([.settings])
            )
        case .profile:
            HRPageEntry("space.route.profile", "person.crop.circle", tab: .more, group: .you, need: .nothing)
        case .updates:
            HRPageEntry(
                "space.route.updates", "megaphone", tab: .more, group: .you, feature: .releaseNotes, need: .nothing
            )
        case .support:
            HRPageEntry(
                "space.route.support", "questionmark.circle", tab: .more, group: .you, feature: .support, need: .nothing
            )
        }
    }
}

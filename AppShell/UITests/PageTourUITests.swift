import XCTest

/// Opens every page a person can reach, in both languages, and fails on one that does not load.
final class PageTourUITests: XCTestCase {
    @MainActor func testManagementPagesEN() {
        tour("en", person: "owner", space: "management", tabs: TourTab.management)
    }

    @MainActor func testManagementPagesAR() {
        tour("ar", person: "owner", space: "management", tabs: TourTab.management)
    }

    @MainActor func testEmployeePagesEN() {
        tour("en", person: "employee", space: "employee", tabs: TourTab.employee)
    }

    @MainActor func testEmployeePagesAR() {
        tour("ar", person: "employee", space: "employee", tabs: TourTab.employee)
    }

    /// The largest text size must keep every main page usable, with no clipped or unnamed control.
    @MainActor func testLargestTextAndAccessibility() throws {
        let journey = AppJourney(
            self, "en", person: "employee", features: AppJourney.everyFeature,
            extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        )
        let bar = journey.app.tabBars.firstMatch
        guard checkTabs(TourTab.employee, in: bar, language: journey.language) else { return }
        for tab in TourTab.employee {
            guard open(tab, in: bar, journey: journey) else { return }
            journey.capture("largest-\(tab.root.name)")
            try journey.app.performAccessibilityAudit(for: [.sufficientElementDescription, .trait])
        }
    }

    @MainActor
    private func tour(_ language: String, person: String, space: String, tabs: [TourTab]) {
        let journey = AppJourney(self, language, person: person, features: AppJourney.everyFeature)
        let bar = journey.app.tabBars.firstMatch
        guard checkTabs(tabs, in: bar, language: language) else { return }
        for tab in tabs {
            guard open(tab, in: bar, journey: journey) else { return }
            let prefix = "\(space)-\(tab.root.name)"
            journey.capture(prefix)
            guard openRows(tab, journey: journey, prefix: prefix) else { return }
        }
    }

    /// One collection of element-bound native buttons, not a count followed by independently
    /// re-evaluated, index-bound queries. Sorting preserves duplicates and works in either direction.
    @MainActor
    private func checkTabs(_ tabs: [TourTab], in bar: XCUIElement, language: String) -> Bool {
        guard exists(bar, "native tab bar") else { return false }
        let buttons = bar.buttons.allElementsBoundByAccessibilityElement
        let actual = buttons.map { "\($0.identifier):\($0.label)" }.sorted()
        let expected = tabs.map { "\($0.symbol):\($0.root.title(language))" }.sorted()
        XCTAssertEqual(actual, expected, "Exact native tab identities and localized labels")
        return actual == expected
    }

    @MainActor
    private func open(_ tab: TourTab, in bar: XCUIElement, journey: AppJourney) -> Bool {
        let button = bar.buttons.matching(NSPredicate(
            format: "identifier == %@ AND label == %@", tab.symbol, tab.root.title(journey.language)
        )).firstMatch
        guard exists(button, tab.root.name) else { return false }
        button.tap()
        guard ready(tab.root, journey: journey) else { return false }
        let selected = button.isSelected
        XCTAssertTrue(selected, "The \(tab.root.name) tab must be selected")
        return selected
    }

    /// The expected catalogue rows are independent of which lazy list rows the first snapshot creates.
    @MainActor
    private func openRows(_ tab: TourTab, journey: AppJourney, prefix: String) -> Bool {
        for page in tab.pages {
            let row = journey.reach(page.rowID)
            guard exists(row, page.rowID) else { return false }
            XCTAssertEqual(row.label, page.title(journey.language), "Localized destination \(page.name)")
            row.tap()
            guard ready(page, journey: journey) else { return false }
            journey.capture("\(prefix)-\(page.name)")
            let back = navigationBar(page, journey: journey).buttons.matching(identifier: "BackButton").firstMatch
            guard exists(back, "back from \(page.name)") else { return false }
            back.tap()
            guard exists(navigationBar(tab.root, journey: journey), "back to \(tab.root.name)"),
                  exists(journey.button(page.rowID), "back to \(page.name) row") else { return false }
        }
        return true
    }

    @MainActor
    private func navigationBar(_ page: TourPage, journey: AppJourney) -> XCUIElement {
        journey.app.navigationBars.matching(NSPredicate(
            format: "identifier IN %@", argumentArray: [page.navigationTitles(journey.language)]
        )).firstMatch
    }

    /// Prove the destination and its own content appeared first; an absent generic spinner alone
    /// can describe the previous page or intermediate navigation frame. The same loading/problem
    /// policy still applies, without retrying a failed accessibility snapshot at the deadline.
    @MainActor
    private func ready(_ page: TourPage, journey: AppJourney) -> Bool {
        guard exists(navigationBar(page, journey: journey), "navigation to \(page.name)") else { return false }
        let content = journey.app.descendants(matching: .any).matching(page.anchor.predicate(journey.language))
        guard exists(content.firstMatch, "content on \(page.name)") else { return false }
        let blocked = journey.app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier IN %@",
            argumentArray: [["live-loading", "live-problem"] + page.anchor.additionalBlockers]
        )).firstMatch
        let settled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: blocked)
        let result = XCTWaiter.wait(for: [settled], timeout: 15)
        XCTAssertEqual(result, .completed, "\(page.name) still loading, showing a problem, or not queryable")
        return result == .completed
    }

    @MainActor
    private func exists(_ element: XCUIElement, _ note: String) -> Bool {
        let found = element.waitForExistence(timeout: 15)
        XCTAssertTrue(found, "Missing \(note)")
        return found
    }
}

/// Existing page-specific content (or the static navigation root), never a new test-only product view.
private enum TourAnchor: Sendable {
    case ids([String])
    case teamLeave
    case calendar
    case payrollSummary

    func predicate(_ language: String) -> NSPredicate {
        switch self {
        case let .ids(ids): NSPredicate(format: "identifier IN %@", argumentArray: [ids])
        case .teamLeave:
            NSPredicate(format: "identifier BEGINSWITH %@ OR identifier == %@", "approval-row-lv-", "approvals-empty")
        case .calendar:
            NSPredicate(
                format: "identifier IN %@ OR identifier MATCHES %@",
                argumentArray: [
                    ["calendar-row", "calendar-empty", "calendar-date-menu"], "calendar-day-[0-9]{4}-[0-9]{2}-[0-9]{2}",
                ]
            )
        case .payrollSummary:
            NSPredicate(format: "label ==[c] %@", language == "ar" ? "ملخص" : "Summary")
        }
    }

    var additionalBlockers: [String] {
        switch self {
        case .calendar: ["calendar-day-loading"]
        case let .ids(ids) where ids.contains("candidate-row") || ids.contains("pipeline-row"): ["pipeline-loading"]
        default: []
        }
    }
}

private struct TourPage: Sendable {
    let key: String
    let english: String
    let arabic: String
    let anchor: TourAnchor

    init(_ key: String, _ english: String, _ arabic: String, _ anchor: TourAnchor) {
        self.key = key
        self.english = english
        self.arabic = arabic
        self.anchor = anchor
    }

    var name: String { String(key.split(separator: ".").last ?? "") }
    var rowID: String { "hr-space-page-\(key)" }

    func title(_ language: String) -> String {
        language == "ar" ? arabic : english
    }

    func navigationTitles(_ language: String) -> [String] {
        // PayrollEmployeesListPage also supplies its own localized title inside the catalogue page.
        if key == "space.route.payrollEmployees" {
            return [title(language), language == "ar" ? "ملفات الرواتب" : "Payroll profiles"]
        }
        return [title(language)]
    }
}

private struct TourTab: Sendable {
    let symbol: String
    let root: TourPage
    let pages: [TourPage]

    init(_ symbol: String, _ root: TourPage, pages: [TourPage] = []) {
        self.symbol = symbol
        self.root = root
        self.pages = pages
    }

    static let employee: [TourTab] = [
        .init("house", .init("shell.home", "Home", "الرئيسية", .ids(["home-greeting"]))),
        .init("clock", .init("space.route.attendance", "Attendance", "الحضور", .ids([
            "attendance-correction-row", "attendance-corrections-empty",
        ]))),
        .init("doc.text", .init("space.route.payslips", "Payslips", "قسائم الرواتب", .ids([
            "payslip-row", "payslips-empty",
        ]))),
        .init("calendar", .init("shell.leave", "Leave", "الإجازات", .ids(["leave-balance-row"]))),
        .init("person.crop.circle", .init("space.me", "Me", "أنا", .ids(["profile-header"]))),
    ]

    static let management: [TourTab] = [
        .init("house", .init("shell.home", "Home", "الرئيسية", .ids(["management-needs-you-count"]))),
        .init("person.2", .init("space.route.people", "People", "الأشخاص", .ids(["hr-space-page-space.route.people"])),
              pages: people),
        .init("person.badge.plus", .init("space.route.hiring", "Hiring", "التوظيف", .ids([
            "hr-space-page-space.route.pipeline",
        ])), pages: hiring),
        .init("creditcard", .init("space.route.payroll", "Payroll", "الرواتب", .ids([
            "hr-space-page-space.route.payroll",
        ])), pages: payroll),
        .init("ellipsis.circle", .init("space.route.more", "More", "المزيد", .ids(["hr-space-page-space.route.tasks"])),
              pages: more),
    ]

    private static let people: [TourPage] = [
        .init("space.route.people", "People", "الأشخاص", .ids(["people-row", "people-empty"])),
        .init("shell.leave", "Leave", "الإجازات", .teamLeave),
        .init("space.route.attendance", "Attendance", "الحضور", .ids([
            "team-attendance-pending", "team-attendance-numbers-unknown", "team-attendance-filter",
        ])),
        .init(
            "space.route.workplaces",
            "Workplaces",
            "مواقع العمل",
            .ids(["places-row", "places-empty", "places-add"])
        ),
        .init("space.route.projects", "Projects", "المشاريع", .ids(["projects-row", "projects-empty"])),
        .init("space.route.documents", "Documents", "المستندات", .ids(["documents-row", "documents-empty"])),
        .init("space.route.assets", "Assets", "الأصول", .ids(["assets-row", "assets-empty"])),
    ]

    private static let hiring: [TourPage] = [
        .init("space.route.pipeline", "Pipeline", "مراحل التوظيف", .ids(["pipeline-row", "pipeline-empty"])),
        .init("space.route.candidates", "Candidates", "المرشحون", .ids(["candidate-row", "candidates-empty"])),
        .init("space.route.roles", "Roles", "الوظائف", .ids(["role-row", "roles-empty"])),
        .init("space.route.hiringLinks", "Hiring links", "روابط التوظيف", .ids(["link-row", "links-empty"])),
        .init("space.route.calendar", "Calendar", "التقويم", .calendar),
    ]

    private static let payroll: [TourPage] = [
        .init("space.route.payroll", "Payroll", "الرواتب", .payrollSummary),
        .init("space.route.payrollEmployees", "Payroll employees", "موظفو الرواتب", .ids(["payroll-roster-filter"])),
        .init(
            "space.route.payrollRuns",
            "Payroll runs",
            "دورات الرواتب",
            .ids(["payroll-run-row", "payroll-runs-empty"])
        ),
        .init("space.route.payrollHistory", "Payroll history", "سجل الرواتب", .ids([
            "payroll-run-row", "payroll-runs-empty",
        ])),
        .init("space.route.payrollSettings", "Payroll settings", "إعدادات الرواتب", .ids(["payroll-pay-day"])),
    ]

    private static let more: [TourPage] = [
        .init("space.route.tasks", "Tasks", "المهام", .ids(["tasks-row", "tasks-empty"])),
        .init("space.route.finance", "Paid payroll", "الرواتب المدفوعة", .ids([
            "finance-payroll-currency", "finance-payroll-empty", "finance-payroll-hidden",
        ])),
        .init("space.route.reports", "Reports", "التقارير", .ids(["reports-row", "reports-empty"])),
        .init("space.route.audit", "Audit log", "سجل التدقيق", .ids(["audit-row", "audit-empty"])),
        .init("space.route.dina", "Dina", "دينا", .ids(["dina-chat-row", "dina-chats-empty"])),
        .init("space.route.automations", "Automations", "الأتمتة", .ids([
            "automations-pause", "automations-empty", "automations-read-only",
        ])),
        .init("space.route.settings", "Settings", "الإعدادات", .ids(["company-name", "company-read-only"])),
        .init("space.route.profile", "Profile", "الملف الشخصي", .ids(["profile-header"])),
        .init("space.route.updates", "Updates", "التحديثات", .ids(["release-note", "release-notes-empty"])),
        .init("space.route.support", "Support", "الدعم", .ids(["support-row", "support-empty"])),
    ]
}

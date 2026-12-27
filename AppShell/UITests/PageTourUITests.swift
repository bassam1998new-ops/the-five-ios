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
        for tab in TourTab.employee {
            guard open(tab, among: TourTab.employee, journey: journey) else { return }
            journey.capture("largest-\(tab.root.name)")
            try journey.app.performAccessibilityAudit(for: [.sufficientElementDescription, .trait])
        }
    }
}

@MainActor
private extension PageTourUITests {
    func tour(_ language: String, person: String, space: String, tabs: [TourTab]) {
        let journey = AppJourney(self, language, person: person, features: AppJourney.everyFeature)
        let management = space == "management"
        for tab in tabs {
            guard open(tab, among: tabs, journey: journey, management: management) else { return }
            let prefix = "\(space)-\(tab.root.name)"
            journey.capture(prefix)
            guard openRows(tab, journey: journey, prefix: prefix, management: management) else { return }
        }
    }

    /// The first match is used only to wait for the UI, not to admit one of several visible bars.
    func tabBar(_ journey: AppJourney) -> XCUIElement? {
        let query = journey.app.tabBars
        guard exists(query.firstMatch, "native tab bar") else { return nil }
        let bars = visibleElements(query, in: journey.app.frame)
        return oneHittable(bars, note: "visible native tab bar")
    }

    /// One element-bound collection prior to each tab tap. Sorting preserves duplicate identities;
    /// the actual matching button, not a newly evaluated index or first match, receives the tap.
    func tabButton(
        _ tab: TourTab, among tabs: [TourTab], bar: XCUIElement, journey: AppJourney, management: Bool
    ) -> XCUIElement? {
        let buttons = bar.buttons.allElementsBoundByAccessibilityElement.map {
            (element: $0, identity: journey.nativeTabIdentity($0, management: management))
        }
        let actual = buttons.reduce(into: [String]()) { $0.append($1.identity) }.sorted()
        let expected = tabs.map { "\($0.symbol):\($0.root.title(journey.language))" }.sorted()
        guard actual == expected else {
            XCTFail("Expected exact native tab identities \(expected), got \(actual)")
            return nil
        }
        let matches = buttons.filter { $0.identity == "\(tab.symbol):\(tab.root.title(journey.language))" }
        guard matches.count == 1, let button = matches.first?.element,
              button.isHittable, button.frame.intersects(bar.frame)
        else {
            XCTFail("Missing or ambiguous hittable tab \(tab.root.name)")
            return nil
        }
        return button
    }

    func open(_ tab: TourTab, among tabs: [TourTab], journey: AppJourney, management: Bool = false) -> Bool {
        guard let bar = tabBar(journey),
              let button = tabButton(tab, among: tabs, bar: bar, journey: journey, management: management)
        else { return false }
        button.tap()
        return ready(tab.root, tab: tab, journey: journey, management: management)
    }

    /// The expected catalogue rows are independent of which lazy list rows the first snapshot creates.
    func openRows(_ tab: TourTab, journey: AppJourney, prefix: String, management: Bool) -> Bool {
        for page in tab.pages {
            guard openRow(page, journey: journey),
                  ready(page, tab: tab, journey: journey, management: management) else { return false }
            journey.capture("\(prefix)-\(page.name)")
            guard goBack(from: page, to: tab.root, journey: journey) else { return false }
        }
        return true
    }

    func openRow(_ page: TourPage, journey: AppJourney) -> Bool {
        journey.reach(page.rowID)
        let query = journey.app.buttons.matching(identifier: page.rowID)
        guard let row = uniqueButton(query, note: page.rowID) else { return false }
        let label = row.label
        guard label == page.title(journey.language) else {
            XCTFail("Wrong localized destination \(page.name): \(label)")
            return false
        }
        row.tap()
        return true
    }

    func goBack(from page: TourPage, to root: TourPage, journey: AppJourney) -> Bool {
        guard let nav = navigationBar(page, journey: journey),
              let back = uniqueButton(nav.buttons.matching(identifier: "BackButton"), note: "back from \(page.name)")
        else { return false }
        back.tap()
        guard exists(navigationQuery(root, journey: journey).firstMatch, "back to \(root.name)"),
              navigationBar(root, journey: journey) != nil else { return false }
        return exists(journey.button(page.rowID), "back to \(page.name) row")
    }

    func uniqueButton(_ query: XCUIElementQuery, note: String) -> XCUIElement? {
        guard exists(query.firstMatch, note) else { return nil }
        return oneHittable(query.allElementsBoundByAccessibilityElement, note: note)
    }

    func oneHittable(_ matches: [XCUIElement], note: String) -> XCUIElement? {
        guard matches.count == 1, let element = matches.first, element.isHittable else {
            XCTFail("Expected one hittable \(note); found \(matches.count)")
            return nil
        }
        return element
    }

    func navigationQuery(_ page: TourPage, journey: AppJourney) -> XCUIElementQuery {
        journey.app.navigationBars.matching(NSPredicate(
            format: "identifier IN %@", argumentArray: [page.navigationTitles(journey.language)]
        ))
    }

    func navigationBar(_ page: TourPage, journey: AppJourney) -> XCUIElement? {
        // Inspect all current visible native bars, including those whose title does not match.
        let bars = visibleElements(journey.app.navigationBars, in: journey.app.frame)
        guard bars.count == 1, let nav = bars.first, page.navigationTitles(journey.language).contains(nav.identifier)
        else {
            XCTFail("Expected only the visible navigation bar for \(page.name)")
            return nil
        }
        return nav
    }

    /// Wait for actual content before the old loading/problem gate; validate the active page afterward.
    func ready(_ page: TourPage, tab: TourTab, journey: AppJourney, management: Bool) -> Bool {
        guard exists(navigationQuery(page, journey: journey).firstMatch, "navigation to \(page.name)") else {
            return false
        }
        let content = journey.app.descendants(matching: .any).matching(page.anchor.predicate(journey.language))
        guard exists(content.firstMatch, "content on \(page.name)"),
              settled(page, journey: journey) else { return false }
        // A first-match wait is not acceptance: check the actual active view now.
        guard let bars = activeBars(page, tab: tab, journey: journey, management: management) else { return false }
        if management, page.key == "space.route.attendance", tab.symbol == "person.2" {
            // The actual EN capture shows the fifth summary row behind the glass tab bar.
            // AR found that same loaded row but it was outside the viewport. Reveal the existing
            // data with one ordinary List scroll, never substitute an easier existence-only marker.
            var visible = teamAttendanceVisible(page, nav: bars.nav, bar: bars.bar, journey: journey)
            if !visible {
                journey.app.swipeUp(velocity: .slow)
                guard settled(page, journey: journey),
                      let refreshed = activeBars(page, tab: tab, journey: journey, management: management)
                else { return false }
                visible = teamAttendanceVisible(page, nav: refreshed.nav, bar: refreshed.bar, journey: journey)
            }
            XCTAssertTrue(visible, "Missing on-screen content for attendance in its current page viewport")
            return visible
        }
        return visibleContent(page, nav: bars.nav, bar: bars.bar, journey: journey)
    }

    func activeBars(
        _ page: TourPage, tab: TourTab, journey: AppJourney, management: Bool
    ) -> (nav: XCUIElement, bar: XCUIElement)? {
        guard let bar = tabBar(journey), let nav = navigationBar(page, journey: journey) else { return nil }
        let selectedMatches = bar.buttons.allElementsBoundByAccessibilityElement.filter {
            journey.nativeTabIdentity($0, management: management) == "\(tab.symbol):\(tab.root.title(journey.language))"
        }
        guard let selected = oneHittable(selectedMatches, note: tab.root.name), selected.isSelected else {
            XCTFail("The \(tab.root.name) tab must be selected while viewing \(page.name)")
            return nil
        }
        return (nav, bar)
    }

    /// The same three Attendance anchors, whose center must really be above the native tab bar.
    func teamAttendanceVisible(
        _ page: TourPage, nav: XCUIElement, bar: XCUIElement, journey: AppJourney
    ) -> Bool {
        let viewport = pageViewport(nav: nav, bar: bar, journey: journey)
        guard !viewport.isEmpty else { return false }
        return page.anchor.visiblePredicates(journey.language).allSatisfy { predicate in
            let matches = journey.app.descendants(matching: .any).matching(predicate)
                .allElementsBoundByAccessibilityElement
            return matches.contains {
                let frame = $0.frame
                return !frame.isEmpty && !frame.isNull && !frame.isInfinite
                    && viewport.contains(CGPoint(x: frame.midX, y: frame.midY))
            }
        }
    }

    func settled(_ page: TourPage, journey: AppJourney) -> Bool {
        let blocked = journey.app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier IN %@",
            argumentArray: [["live-loading", "live-problem"] + page.anchor.additionalBlockers]
        )).firstMatch
        let settled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: blocked)
        let result = XCTWaiter.wait(for: [settled], timeout: 15)
        XCTAssertEqual(result, .completed, "\(page.name) still loading, showing a problem, or not queryable")
        return result == .completed
    }

    func visibleContent(
        _ page: TourPage, nav: XCUIElement, bar: XCUIElement, journey: AppJourney
    ) -> Bool {
        let viewport = pageViewport(nav: nav, bar: bar, journey: journey)
        XCTAssertFalse(viewport.isEmpty, "Empty current page viewport on \(page.name)")
        guard !viewport.isEmpty,
              let root = contentRoot(page, viewport: viewport, journey: journey) else { return false }
        let predicates = page.anchor.visiblePredicates(journey.language)
        let visible = predicates.allSatisfy {
            !visibleElements(root.descendants(matching: .any).matching($0), in: viewport).isEmpty
        }
        XCTAssertTrue(visible, "Missing on-screen content for \(page.name) in its current page viewport")
        return visible
    }

    func pageViewport(nav: XCUIElement, bar: XCUIElement, journey: AppJourney) -> CGRect {
        let screen = journey.app.frame
        let top = max(screen.minY, nav.frame.maxY)
        let bottom = min(screen.maxY, bar.frame.minY)
        return CGRect(x: screen.minX, y: top, width: screen.width, height: max(0, bottom - top))
    }

    func contentRoot(_ page: TourPage, viewport: CGRect, journey: AppJourney) -> XCUIElement? {
        // Leave/Payslips share row IDs with Home: require their own unambiguous visible ScrollView.
        guard page.anchor.needsVisibleLoadedContent else { return journey.app }
        let scrolls = visibleElements(journey.app.scrollViews, in: viewport)
        guard scrolls.count == 1, let scroll = scrolls.first else {
            XCTFail("Expected one visible scroll view for \(page.name)")
            return nil
        }
        return scroll
    }

    func visibleElements(_ query: XCUIElementQuery, in viewport: CGRect) -> [XCUIElement] {
        query.allElementsBoundByAccessibilityElement.filter { element in
            let frame = element.frame
            return !frame.isEmpty && !frame.isNull && !frame.isInfinite && frame.intersects(viewport)
        }
    }

    func exists(_ element: XCUIElement, _ note: String) -> Bool {
        let found = element.waitForExistence(timeout: 15)
        XCTAssertTrue(found, "Missing \(note)")
        return found
    }
}

/// Existing page-specific content (or the static navigation root), never a new test-only product view.
private enum TourAnchor: Sendable {
    case ids([String], visible: [String]? = nil, scopedToScroll: Bool = false)
    case teamLeave
    case calendar
    case payrollSummary

    func predicate(_ language: String) -> NSPredicate {
        switch self {
        case let .ids(ids, _, _): NSPredicate(format: "identifier IN %@", argumentArray: [ids])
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

    func visiblePredicates(_ language: String) -> [NSPredicate] {
        switch self {
        case let .ids(_, visible?, scoped):
            let marker = NSPredicate(format: "identifier IN %@", argumentArray: [visible])
            return scoped ? [marker, predicate(language)] : [marker]
        case .teamLeave: return [NSPredicate(format: "identifier == %@", "team-leave-away")]
        default: return [predicate(language)]
        }
    }

    var needsVisibleLoadedContent: Bool {
        if case let .ids(_, _, scoped) = self { return scoped }
        return false
    }

    var additionalBlockers: [String] {
        switch self {
        case .calendar: ["calendar-day-loading"]
        case let .ids(ids, _, _)
            where ids.contains("candidate-row") || ids.contains("pipeline-row"): ["pipeline-loading"]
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
        let expected = title(language)
        return key == "space.route.payrollEmployees"
            ? [expected, language == "ar" ? "ملفات الرواتب" : "Payroll profiles"] : [expected]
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

    private init(_ symbol: String, _ key: String, _ en: String, _ ar: String, pages: [TourPage]) {
        self.init(symbol, .init(key, en, ar, .ids(pages.prefix(1).map(\.rowID))), pages: pages)
    }

    static let employee: [TourTab] = [
        .init("house", .init("shell.home", "Home", "الرئيسية", .ids(["home-greeting"]))),
        .init("clock", .init("space.route.attendance", "Attendance", "الحضور", .ids([
            "attendance-correction-row", "attendance-corrections-empty",
        ]))),
        .init("doc.text", .init("space.route.payslips", "Payslips", "قسائم الرواتب", .ids([
            "payslip-row", "payslips-empty",
        ], scopedToScroll: true))),
        .init("calendar", .init("shell.leave", "Leave", "الإجازات", .ids([
            "leave-balance-row",
        ], visible: ["leave-year"], scopedToScroll: true))),
        .init("person.crop.circle", .init("space.me", "Me", "أنا", .ids(["profile-header"]))),
    ]

    static let management: [TourTab] = [
        .init("house", .init("shell.home", "Home", "الرئيسية", .ids(["management-needs-you-count"]))),
        .init("person.2", "space.route.people", "People", "الأشخاص", pages: people),
        .init("person.badge.plus", "space.route.hiring", "Hiring", "التوظيف", pages: hiring),
        .init("creditcard", "space.route.payroll", "Payroll", "الرواتب", pages: payroll),
        .init("ellipsis.circle", "space.route.more", "More", "المزيد", pages: more),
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
            .ids(["payroll-run-row", "payroll-runs-empty"], visible: ["payroll-runs"])
        ),
        .init("space.route.payrollHistory", "Payroll history", "سجل الرواتب", .ids([
            "payroll-run-row", "payroll-runs-empty",
        ], visible: ["payroll-history"])),
        .init("space.route.payrollSettings", "Payroll settings", "إعدادات الرواتب", .ids(["payroll-pay-day"])),
    ]

    private static let more: [TourPage] = [
        .init("space.route.tasks", "Tasks", "المهام", .ids(["tasks-row", "tasks-empty"])),
        .init("space.route.finance", "Paid payroll", "الرواتب المدفوعة", .ids([
            "finance-payroll-currency", "finance-payroll-empty", "finance-payroll-hidden",
        ], visible: ["finance-page"])),
        .init("space.route.reports", "Reports", "التقارير", .ids([
            "reports-row", "reports-empty",
        ], visible: ["report-attendance", "report-funnel", "report-open-roles", "reports-row", "reports-empty"])),
        .init("space.route.audit", "Audit log", "سجل التدقيق", .ids(["audit-row", "audit-empty"])),
        .init("space.route.dina", "Dina", "دينا", .ids([
            "dina-chat-row", "dina-chats-empty",
        ], visible: ["dina-new-chat"])),
        .init("space.route.automations", "Automations", "الأتمتة", .ids([
            "automations-pause", "automations-empty", "automations-read-only",
        ])),
        .init("space.route.settings", "Settings", "الإعدادات", .ids(["company-name", "company-read-only"])),
        .init("space.route.profile", "Profile", "الملف الشخصي", .ids(["profile-header"])),
        .init("space.route.updates", "Updates", "التحديثات", .ids(["release-note", "release-notes-empty"])),
        .init("space.route.support", "Support", "الدعم", .ids(["support-row", "support-empty"])),
    ]
}

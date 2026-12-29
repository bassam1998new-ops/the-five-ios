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

    func tabTarget(
        _ tab: TourTab, among tabs: [TourTab], journey: AppJourney, management: Bool
    ) -> AppJourney.NativeTabTarget? {
        let expected = tabs.map { "\($0.symbol):\($0.root.title(journey.language))" }.sorted()
        return journey.nativeTabTarget(
            symbol: tab.symbol, label: tab.root.title(journey.language), expected: expected, management: management
        )
    }

    func open(_ tab: TourTab, among tabs: [TourTab], journey: AppJourney, management: Bool = false) -> Bool {
        guard let target = tabTarget(tab, among: tabs, journey: journey, management: management)
        else { return false }
        target.button.tap()
        return ready(tab.root, tab: tab, journey: journey, management: management)
    }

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
        if page.name == "dina" {
            guard let back = uniqueButton(journey.app.buttons.matching(identifier: "dina-back-to-hr"),
                                          note: "Dina's back to HR") else { return false }
            back.tap()
            guard let original = TourTab.management.first(where: { $0.root.name == root.name }),
                  let target = tabTarget(original, among: TourTab.management, journey: journey, management: true),
                  target.button.isSelected
            else {
                XCTFail("HR's original native tab did not restore selected")
                return false
            }
        } else {
            guard let nav = navigationBar(page, journey: journey),
                  let back = uniqueButton(
                      nav.buttons.matching(identifier: "BackButton"), note: "back from \(page.name)"
                  )
            else { return false }
            back.tap()
        }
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
        let bars = visibleElements(journey.app.navigationBars, in: journey.app.frame)
        guard bars.count == 1, let nav = bars.first, page.navigationTitles(journey.language).contains(nav.identifier)
        else {
            XCTFail("Expected only the visible navigation bar for \(page.name)")
            return nil
        }
        return nav
    }

    func ready(_ page: TourPage, tab: TourTab, journey: AppJourney, management: Bool) -> Bool {
        if page.name == "dina" {
            return DinaTourValidation.ready(journey, title: page.title(journey.language))
        }
        guard exists(navigationQuery(page, journey: journey).firstMatch, "navigation to \(page.name)") else {
            return false
        }
        let content = journey.app.descendants(matching: .any).matching(page.anchor.predicate(journey.language))
        let employeeAttendance = !management && page.key == "space.route.attendance"
        if employeeAttendance, journey.app.launchArguments.contains("UICTContentSizeCategoryAccessibilityXXXL") {
            guard let bars = activeBars(page, tab: tab, journey: journey, management: false),
                  let list = oneHittable(journey.app.collectionViews.allElementsBoundByAccessibilityElement,
                                         note: "Attendance list"),
                  exists(list.buttons["attendance-request-correction"], "correction controls in Attendance list")
            else { return false }
            let viewport = pageViewport(nav: bars.nav, bar: bars.bar, journey: journey)
            for _ in 0 ..< 8 where visibleElements(content, in: viewport).isEmpty {
                list.swipeUp(velocity: .slow)
            }
        }
        guard exists(content.firstMatch, "content on \(page.name)"), settled(page, journey: journey),
              let bars = activeBars(page, tab: tab, journey: journey, management: management)
        else { return false }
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
        let tabs = management ? TourTab.management : TourTab.employee
        guard let target = tabTarget(tab, among: tabs, journey: journey, management: management),
              let nav = navigationBar(page, journey: journey)
        else { return nil }
        let identity = "\(tab.symbol):\(tab.root.title(journey.language))"
        guard target.button.exists, target.button.isHittable,
              journey.nativeTabIdentity(target.button, management: management) == identity,
              target.button.isSelected
        else {
            XCTFail("The \(tab.root.name) tab must be selected while viewing \(page.name)")
            return nil
        }
        return (nav, target.bar)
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
            "dina-chat-empty",
        ], visible: ["dina-new-chat", "dina-input"])),
        .init("space.route.automations", "Automations", "الأتمتة", .ids([
            "automations-pause", "automations-empty", "automations-read-only",
        ])),
        .init("space.route.settings", "Settings", "الإعدادات", .ids(["company-name", "company-read-only"])),
        .init("space.route.profile", "Profile", "الملف الشخصي", .ids(["profile-header"])),
        .init("space.route.updates", "Updates", "التحديثات", .ids(["release-note", "release-notes-empty"])),
        .init("space.route.support", "Support", "الدعم", .ids(["support-row", "support-empty"])),
    ]
}

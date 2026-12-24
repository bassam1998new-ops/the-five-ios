import XCTest

/// Opens every page a person can reach, in both languages, and fails on one that does not load.
final class PageTourUITests: XCTestCase {
    private static let management = ["home", "people", "hiring", "payroll", "more"]
    private static let employee = ["home", "attendance", "payslips", "leave", "me"]

    @MainActor func testManagementPagesEN() {
        tour("en", person: "owner", space: "management", tabs: Self.management)
    }

    @MainActor func testManagementPagesAR() {
        tour("ar", person: "owner", space: "management", tabs: Self.management)
    }

    @MainActor func testEmployeePagesEN() {
        tour("en", person: "employee", space: "employee", tabs: Self.employee)
    }

    @MainActor func testEmployeePagesAR() {
        tour("ar", person: "employee", space: "employee", tabs: Self.employee)
    }

    /// The largest text size must keep every main page usable, with no clipped or unnamed control.
    @MainActor func testLargestTextAndAccessibility() throws {
        let journey = AppJourney(
            self, "en", person: "employee", features: AppJourney.everyFeature,
            extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        )
        let bar = journey.app.tabBars.firstMatch
        journey.expect(bar)
        for (index, tab) in Self.employee.enumerated() {
            bar.buttons.element(boundBy: index).tap()
            journey.settle(tab)
            journey.capture("largest-\(tab)")
            try journey.app.performAccessibilityAudit(for: [.sufficientElementDescription, .trait])
        }
    }

    @MainActor
    private func tour(_ language: String, person: String, space: String, tabs: [String]) {
        let journey = AppJourney(self, language, person: person, features: AppJourney.everyFeature)
        let bar = journey.app.tabBars.firstMatch
        journey.expect(bar)
        XCTAssertEqual(bar.buttons.count, tabs.count, "Tabs: \(bar.buttons.allElementsBoundByIndex.map(\.label))")
        for (index, tab) in tabs.enumerated() {
            bar.buttons.element(boundBy: index).tap()
            journey.settle(tab)
            journey.capture("\(space)-\(tab)")
            openRows(journey, prefix: "\(space)-\(tab)")
        }
    }

    /// A tab with several pages lists them; each must open, load and lead back.
    @MainActor
    private func openRows(_ journey: AppJourney, prefix: String) {
        let match = NSPredicate(format: "identifier BEGINSWITH %@", "hr-space-page-")
        let ids = journey.app.buttons.matching(match).allElementsBoundByIndex.map(\.identifier)
        for id in ids {
            journey.tap(id)
            let page = String(id.split(separator: ".").last ?? "")
            journey.settle("\(prefix)-\(page)")
            journey.capture("\(prefix)-\(page)")
            journey.app.navigationBars.buttons.element(boundBy: 0).tap()
            journey.expect(journey.button(id), "after going back from \(page)")
        }
    }
}

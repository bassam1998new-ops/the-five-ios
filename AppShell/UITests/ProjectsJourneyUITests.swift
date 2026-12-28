import XCTest

/// The owner putting a person on a project and taking one off.
final class ProjectsJourneyUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor func testProjectPeopleEN() {
        people("en")
    }

    @MainActor func testProjectPeopleAR() {
        people("ar")
    }

    @MainActor
    private func people(_ language: String) {
        let journey = AppJourney(self, language, person: "owner", features: AppJourney.everyFeature)
        let bar = journey.app.tabBars.firstMatch
        journey.expect(bar)
        bar.buttons.element(boundBy: 1).tap()
        journey.tap("hr-space-page-space.route.projects")
        journey.settle("projects")
        journey.tap("projects-row")
        journey.tap("project-member-add")
        journey.expect(journey.element("project-member-person"))
        journey.capture("project-member-form")
        journey.tap("project-member-cancel")
        journey.tap("project-member-remove")
        journey.confirm(language == "ar" ? "إزالة من المشروع" : "Remove from project")
        journey.expect(journey.element("project-member-add"))
        journey.capture("project-team")
    }
}

import XCTest

/// HR looking after a colleague's record from the phone.
final class PeopleJourneyUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor func testInviteAColleagueEN() {
        invite("en")
    }

    @MainActor func testInviteAColleagueAR() {
        invite("ar")
    }

    @MainActor
    private func invite(_ language: String) {
        let journey = AppJourney(self, language, person: "owner", features: AppJourney.everyFeature)
        let bar = journey.app.tabBars.firstMatch
        journey.expect(bar)
        bar.buttons.element(boundBy: 1).tap()
        journey.tap("hr-space-page-space.route.people")
        journey.settle("people")
        // Karim has never been invited.
        let search = journey.app.searchFields.firstMatch
        journey.expect(search)
        search.tap()
        search.typeText("Karim")
        journey.tap("people-row")
        journey.tap("person-invite-email")
        journey.expect(journey.element("person-invite-result"))
        journey.capture("person-invite")
    }
}

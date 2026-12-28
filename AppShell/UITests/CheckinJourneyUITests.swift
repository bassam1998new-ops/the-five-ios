import XCTest

/// Check-in from Home to the server's answer, with the sample server and the stand-in phone.
final class CheckinJourneyUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor func testCheckInEN() {
        checkIn("en")
    }

    @MainActor func testCheckInAR() {
        checkIn("ar")
    }

    @MainActor
    private func checkIn(_ language: String) {
        let journey = AppJourney(self, language, person: "employee", features: ["home", "attendance", "checkin"])
        journey.tap("home-link-checkIn")
        journey.expect(journey.element("checkin-page"))
        journey.capture("checkin")
        journey.tap("checkin-in")
        journey.tap("sample-face-finish")
        journey.expect(journey.element("checkin-done"))
        journey.capture("checkin-done")
        journey.app.navigationBars.buttons.element(boundBy: 0).tap()
        journey.expect(journey.element("home-today"))
    }
}

import XCTest

/// The account page: the screen lock keeps the page under it, and the look can be changed.
final class AccountJourneyUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor func testScreenLockKeepsThePage() {
        let journey = openAccount(extra: ["--preview-unlock"])
        let toggle = journey.reach("screen-lock-toggle")
        journey.expect(toggle)
        // The switch sits at the trailing end of its row.
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        journey.tap("screen-lock-delay-0")
        XCUIDevice.shared.press(.home)
        journey.app.activate()
        journey.expect(journey.button("screen-lock-unlock"))
        journey.capture("screen-lock")
        journey.tap("screen-lock-unlock")
        journey.expect(journey.element("screen-lock-delay-0"))
        XCTAssertFalse(journey.button("screen-lock-unlock").exists)
    }

    @MainActor func testDarkAppearance() {
        let journey = openAccount()
        journey.tap("appearance-dark")
        XCTAssertTrue(journey.button("appearance-dark").isSelected)
        journey.capture("appearance-dark")
    }

    @MainActor
    private func openAccount(extra: [String] = []) -> AppJourney {
        let journey = AppJourney(self, "en", person: "employee", extra: extra)
        journey.openLastTab()
        journey.expect(journey.element("account-page"))
        return journey
    }
}

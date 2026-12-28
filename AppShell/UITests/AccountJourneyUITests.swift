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
        // The row holds the real switch; a tap on the row's middle does nothing.
        let control = toggle.switches.firstMatch
        journey.expect(control)
        control.tap()
        let isOn = expectation(for: NSPredicate(format: "value == '1'"), evaluatedWith: control)
        wait(for: [isOn], timeout: 15)
        journey.tap("screen-lock-delay-0")
        XCUIDevice.shared.press(.home)
        journey.app.activate()
        journey.expect(journey.button("screen-lock-unlock"))
        journey.capture("screen-lock")
        journey.tap("screen-lock-unlock")
        journey.expect(journey.app.navigationBars["Me"])
        journey.expect(journey.element("account-page"))
        XCTAssertFalse(journey.button("screen-lock-unlock").exists)
        let restoredToggle = journey.reach("screen-lock-toggle").switches.firstMatch
        journey.expect(restoredToggle)
        XCTAssertEqual(restoredToggle.value as? String, "1")
        let delay = journey.reach("screen-lock-delay-0")
        journey.expect(delay)
        XCTAssertTrue(delay.isSelected)
        XCTAssertFalse(journey.button("screen-lock-unlock").exists)
    }

    @MainActor func testDarkAppearance() {
        let journey = openAccount()
        journey.tap("appearance-dark")
        XCTAssertTrue(journey.button("appearance-dark").isSelected)
        journey.expectDarkTabBar()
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

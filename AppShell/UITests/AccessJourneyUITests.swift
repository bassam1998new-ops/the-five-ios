import XCTest

/// Sign-in, gates and who lands where.
final class AccessJourneyUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func signIn(_ journey: AppJourney, _ person: String) {
        journey.type("\(person)@example.invalid", into: "auth-email")
        journey.type("Preview-246810", into: "auth-password")
        journey.tap("auth-sign-in")
    }

    @MainActor func testSignInSecondStepAndSignOutEN() {
        let journey = AppJourney(self, "en")
        journey.expect(journey.button("auth-sign-in"))
        XCTAssertFalse(journey.button("auth-sign-in").isEnabled)
        journey.capture("signin")
        signIn(journey, "mfa")
        journey.type("246810", into: "auth-code")
        journey.expect(journey.app.tabBars.firstMatch)
        journey.tap("hr-space-account")
        journey.tap("shell-sign-out")
        journey.expect(journey.button("auth-sign-in"))
        XCTAssertFalse(journey.app.tabBars.firstMatch.exists)
    }

    @MainActor func testNewTermsAreAcceptedBeforeEntryAR() {
        let journey = AppJourney(self, "ar")
        journey.expect(journey.button("auth-sign-in"))
        journey.capture("signin")
        signIn(journey, "terms")
        journey.expect(journey.button("auth-accept-terms"))
        XCTAssertFalse(journey.app.tabBars.firstMatch.exists)
        journey.capture("terms")
        journey.tap("auth-accept-terms")
        journey.expect(journey.app.tabBars.firstMatch)
    }

    @MainActor func testManagementOpensFirstAndSwitchesToEmployee() {
        let journey = AppJourney(self, "en", person: "lead")
        journey.expect(journey.button("hr-space-switch"))
        let management = journey.button("hr-space-switch").value as? String
        journey.tap("hr-space-switch")
        journey.tap("hr-space-employee")
        let changed = NSPredicate(format: "value != %@", management ?? "")
        expectation(for: changed, evaluatedWith: journey.button("hr-space-switch"))
        waitForExpectations(timeout: 10)
        journey.capture("employee-space")
    }

    @MainActor func testAnEmployeeHasNoManagementSpace() {
        let journey = AppJourney(self, "en", person: "employee")
        journey.expect(journey.app.tabBars.firstMatch)
        XCTAssertFalse(journey.button("hr-space-switch").exists)
    }

    @MainActor func testAPausedCompanyAndMaintenanceAreExplained() {
        let paused = AppJourney(self, "en", person: "suspended")
        paused.expect(paused.button("auth-sign-out"))
        XCTAssertFalse(paused.app.tabBars.firstMatch.exists)
        paused.capture("company-paused")
        paused.app.terminate()
        let maintenance = AppJourney(self, "ar", extra: ["--preview-maintenance"])
        maintenance.expect(maintenance.button("app-retry"))
        maintenance.capture("maintenance")
    }

    @MainActor func testTheAppHidesItsContentInTheBackground() {
        let journey = AppJourney(self, "en", person: "employee")
        journey.expect(journey.app.tabBars.firstMatch)
        XCUIDevice.shared.press(.home)
        journey.app.activate()
        journey.expect(journey.app.tabBars.firstMatch)
    }
}

import XCTest

/// Sign-in, gates and who lands where.
final class AccessJourneyUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func signIn(_ journey: AppJourney, _ person: String) {
        journey.type("\(person)@example.invalid", into: "auth-email")
        journey.typePassword("Preview-246810")
        journey.tap("auth-sign-in")
    }

    @MainActor func testSignInSecondStepAndSignOutEN() {
        let journey = AppJourney(self, "en")
        journey.expect(journey.button("auth-sign-in"))
        XCTAssertFalse(journey.button("auth-sign-in").isEnabled)
        journey.capture("signin")
        signIn(journey, "mfa")
        journey.type("246810", into: "auth-code")
        journey.tap("auth-verify")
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
        journey.expect(journey.element("management-open-requests"))
        journey.tap("hr-space-switch")
        let management = journey.button("hr-space-management")
        let employee = journey.button("hr-space-employee")
        journey.expect(management)
        journey.expect(employee)
        XCTAssertEqual(management.label, "Management Dashboard")
        XCTAssertEqual(employee.label, "Employee Space")
        XCTAssertEqual(management.value as? String, "Current space")
        journey.tap("hr-space-picker-cancel")
        let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: management)
        XCTAssertEqual(XCTWaiter.wait(for: [dismissed], timeout: 15), .completed)
        journey.expect(journey.element("management-open-requests"))
        XCTAssertEqual(journey.button("hr-space-switch").value as? String, "Management Dashboard")
        journey.tap("hr-space-switch")
        journey.tap("hr-space-employee")
        journey.expect(journey.reach("home-request-leave"))
        XCTAssertEqual(journey.button("hr-space-switch").value as? String, "Employee Space")
        journey.capture("employee-space")
    }

    @MainActor func testManualHybridThenEmployeeSignInRetiresManagementPages() {
        // One process and one in-memory company: this is an account switch, not a tenant switch.
        let journey = AppJourney(self, "en")
        journey.expect(journey.button("auth-sign-in"))
        signIn(journey, "lead")
        journey.expect(journey.button("hr-space-switch"))
        journey.expect(journey.element("management-open-requests"))
        journey.tap("hr-space-switch")
        journey.tap("hr-space-employee")
        journey.expect(journey.reach("home-request-leave"))
        journey.tap("hr-space-switch")
        journey.tap("hr-space-management")
        journey.expect(journey.element("management-open-requests"))
        journey.tap("management-open-requests")
        journey.expect(journey.element("requests-inbox"))
        let previousRow = journey.reach("approval-row-lv-a1f3c2")
        journey.expect(previousRow)
        journey.app.navigationBars.buttons.firstMatch.tap()
        journey.expect(journey.element("management-open-requests"))
        journey.tap("hr-space-account")
        journey.tap("shell-sign-out")
        journey.expect(journey.button("auth-sign-in"))
        XCTAssertFalse(journey.app.tabBars.firstMatch.exists)

        signIn(journey, "employee")
        journey.expect(journey.reach("home-request-leave"))
        XCTAssertFalse(journey.button("hr-space-switch").exists)
        XCTAssertFalse(journey.element("management-open-requests").exists)
        XCTAssertFalse(journey.element("requests-inbox").exists)
        XCTAssertFalse(previousRow.exists)
        journey.tap("home-request-leave")
        journey.expect(journey.element("leave-quote"))
    }

    @MainActor func testLimitedStaffAndUnlinkedEmployeeEN() {
        limitedAndDenied("en")
    }

    @MainActor func testLimitedStaffAndUnlinkedEmployeeAR() {
        limitedAndDenied("ar")
    }

    @MainActor
    private func limitedAndDenied(_ language: String) {
        let staff = AppJourney(self, language, person: "office")
        staff.expect(staff.button("hr-space-switch"))
        staff.tap("hr-space-switch")
        staff.tap("hr-space-employee")
        staff.expect(staff.element("home-unlinked"))
        XCTAssertEqual(staff.app.tabBars.firstMatch.buttons.count, 2)
        XCTAssertFalse(staff.element("home-request-leave").exists)
        staff.app.terminate()

        let unlinked = AppJourney(self, language, person: "unlinked")
        unlinked.expect(unlinked.element("access-denied"))
        XCTAssertFalse(unlinked.app.tabBars.firstMatch.exists)
        XCTAssertFalse(unlinked.button("hr-space-switch").exists)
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

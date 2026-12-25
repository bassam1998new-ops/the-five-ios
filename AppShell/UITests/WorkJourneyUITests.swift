import XCTest

/// The main daily jobs, from the first tap to the server's receipt.
final class WorkJourneyUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor func testRequestLeaveEN() {
        requestLeave("en")
    }

    @MainActor func testRequestLeaveAR() {
        requestLeave("ar")
    }

    @MainActor
    private func requestLeave(_ language: String) {
        let journey = AppJourney(self, language, person: "employee")
        journey.tap("home-request-leave")
        journey.expect(journey.element("leave-quote"))
        journey.type("Family trip", into: "leave-note")
        journey.capture("leave-form")
        journey.tap("leave-send")
        journey.confirm(language == "ar" ? "إرسال الطلب" : "Send request")
        journey.expect(journey.element("leave-receipt"))
        journey.capture("leave-receipt")
    }

    @MainActor func testApproveAndRejectEN() {
        let journey = AppJourney(self, "en", person: "owner")
        journey.tap("management-open-requests")
        journey.expect(journey.element("requests-inbox"))
        journey.capture("requests")
        let rows = journey.app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'approval-row-lv'"))
        journey.expect(rows.firstMatch)
        rows.firstMatch.tap()
        journey.expect(journey.element("approval-detail"))
        journey.capture("request-detail")
        journey.tap("approval-reject")
        XCTAssertFalse(journey.button("approval-reject-confirm").isEnabled, "A reason is required")
        journey.type("Team is short that week", into: "approval-reject-reason")
        journey.tap("approval-reject-confirm")
        journey.expect(journey.element("approvals-decided"))
    }

    @MainActor func testOpenThePayslipPDF() {
        let journey = AppJourney(self, "en", person: "employee", features: AppJourney.everyFeature)
        let bar = journey.app.tabBars.firstMatch
        journey.expect(bar)
        bar.buttons.element(boundBy: 2).tap()
        journey.tap("payslip-row")
        journey.tap("payslip-pdf")
        // The system viewer titles the page with the file's name.
        let title = NSPredicate(format: "identifier BEGINSWITH 'payslip-2' OR label BEGINSWITH 'payslip-2'")
        journey.expect(journey.app.descendants(matching: .any).matching(title).firstMatch)
        journey.capture("payslip-pdf")
    }

    @MainActor func testDeleteAccountNeedsTheWordAndGivesAReceipt() {
        let journey = AppJourney(self, "en", person: "employee")
        journey.openLastTab()
        journey.tap("account-delete")
        journey.expect(journey.element("delete-keep"))
        journey.expect(journey.reach("delete-submit"))
        XCTAssertFalse(journey.button("delete-submit").isEnabled)
        journey.type("DELETE", into: "delete-confirm-field")
        journey.capture("delete-account")
        journey.tap("delete-submit")
        journey.confirm("Delete my account")
        journey.expect(journey.element("delete-done"))
        journey.tap("delete-sign-out")
        journey.expect(journey.button("auth-sign-in"))
    }
}

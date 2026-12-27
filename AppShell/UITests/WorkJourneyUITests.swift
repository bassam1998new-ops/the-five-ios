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

    @MainActor func testApproveSeededLeaveAndReadTheSameRecord() {
        // This is an existing management seed, not a request created by the employee test.
        let journey = AppJourney(self, "en", person: "owner", features: AppJourney.everyFeature)
        let rowID = "approval-row-lv-a1f3c2"
        journey.tap("management-open-requests")
        journey.expect(journey.element("requests-inbox"))
        journey.tap(rowID)
        journey.expect(journey.element("approval-detail"))
        journey.tap("approval-approve")
        journey.confirm("Confirm approve")
        let receipt = journey.app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier == %@ AND label == %@", "approvals-decided", "Leave approved")
        ).firstMatch
        journey.expect(receipt, "Exact Leave approved receipt")
        XCTAssertEqual(receipt.label, "Leave approved")
        journey.expect(journey.element("requests-inbox"))
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: journey.element(rowID))
        wait(for: [gone], timeout: 15)

        // Read the same record through the separate team leave screen, not just the decision toast.
        let bar = journey.app.tabBars.firstMatch
        journey.expect(bar)
        bar.buttons.element(boundBy: 1).tap()
        journey.tap("hr-space-page-shell.leave")
        journey.expect(journey.element("team-leave"))
        journey.tap("approvals-status-filter")
        journey.confirm("Approved")
        journey.settle("approved team leave")
        let approved = journey.reach(rowID)
        journey.expect(approved)
        XCTAssertTrue(approved.label.contains("Approved"))
        journey.tap(rowID)
        journey.expect(journey.element("approval-detail"))
        XCTAssertFalse(journey.button("approval-approve").exists)
    }

    @MainActor func testOpenThePayslipPDF() throws {
        let journey = AppJourney(self, "en", person: "employee", features: AppJourney.everyFeature)
        let bar = journey.app.tabBars.firstMatch
        journey.expect(bar)
        bar.buttons.element(boundBy: 2).tap()
        journey.tap("payslip-row")

        // Use the selected detail's month, not a date hardcoded into the test fixture.
        let month = journey.app.staticTexts.matching(NSPredicate(
            format: "identifier == %@ AND label MATCHES %@", "payslip-detail", "[A-Za-z]+ [0-9]{4}"
        )).firstMatch
        journey.expect(month, "selected payslip month")
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .gmt
        formatter.setLocalizedDateFormatFromTemplate("MMMM y")
        let date = try XCTUnwrap(formatter.date(from: month.label), "The selected payslip must show its month")
        formatter.dateFormat = "yyyy-MM"
        let title = "payslip-\(formatter.string(from: date))"
        journey.tap("payslip-pdf")

        // The slow Mac's failure hierarchy showed Quick Look after the generic title wait expired.
        // Bound only this modal's readiness; keep other screens' wait unchanged.
        let close = journey.button("QLOverlayDoneButtonAccessibilityIdentifier")
        XCTAssertTrue(close.waitForExistence(timeout: 60) || close.exists, "Quick Look did not open")
        journey.expect(journey.app.navigationBars.matching(identifier: title).firstMatch, "selected payslip title")
        let pdf = journey.app.otherElements.matching(identifier: "QLPDFViewControllerViewAccessibilityIdentifier")
        journey.expect(pdf.firstMatch, "Quick Look PDF viewer")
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

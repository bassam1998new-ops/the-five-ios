import XCTest

/// Asking People HR for something, and HR writing down a colleague's leave.
final class RequestsJourneyUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor func testSendAndCancelMyRequestEN() {
        sendAndCancel("en")
    }

    @MainActor func testSendAndCancelMyRequestAR() {
        sendAndCancel("ar")
    }

    @MainActor func testRecordLeaveForAColleagueEN() {
        recordLeave("en")
    }

    @MainActor func testRecordLeaveForAColleagueAR() {
        recordLeave("ar")
    }

    @MainActor
    private func sendAndCancel(_ language: String) {
        let journey = AppJourney(self, language, person: "employee", features: AppJourney.everyFeature)
        journey.tap("home-link-myRequests")
        journey.tap("requests-ask-details")
        journey.type("0100 000 0000", into: "requests-details-value")
        journey.tap("requests-details-send")
        journey.expect(journey.element("requests-details-done"))
        journey.tap("requests-details-close")
        // Only a request that still waits can be cancelled.
        let cancel = journey.button("requests-details-row-cancel")
        journey.expect(journey.reach("requests-details-row-cancel"))
        journey.capture("my-requests")
        cancel.tap()
        journey.confirm(language == "ar" ? "إلغاء الطلب" : "Cancel request")
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: cancel)
        wait(for: [gone], timeout: 15)
    }

    @MainActor
    private func recordLeave(_ language: String) {
        let journey = AppJourney(self, language, person: "owner", features: AppJourney.everyFeature)
        let bar = journey.app.tabBars.firstMatch
        journey.expect(bar)
        bar.buttons.element(boundBy: 1).tap()
        journey.tap("hr-space-page-shell.leave")
        journey.tap("team-leave-record")
        journey.tap("record-leave-person")
        journey.app.buttons["Mona Sample"].firstMatch.tap()
        // The button waits for the server's count of working days.
        let send = journey.reach("record-leave-send")
        let ready = expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: send)
        wait(for: [ready], timeout: 15)
        send.tap()
        journey.confirm(language == "ar" ? "تسجيل الإجازة" : "Record leave")
        journey.expect(journey.element("record-leave-receipt"))
        journey.capture("record-leave-receipt")
    }
}

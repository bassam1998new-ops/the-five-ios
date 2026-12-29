import XCTest

/// HR asks for more information and the employee answers, one journey per flow on the sample server.
final class QuestionsJourneyUITests: XCTestCase {
    private static let attendanceTab = 1
    private static let leaveTab = 3

    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor func testAskAboutALeaveRequestEN() {
        let journey = AppJourney(self, "en", person: "owner")
        journey.tap("management-open-requests")
        let rows = journey.app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'approval-row-lv'"))
        journey.expect(rows.firstMatch)
        rows.firstMatch.tap()
        journey.tap("approval-ask")
        journey.type("Who covers your work?", into: "approval-ask-text")
        journey.tap("approval-ask-send")
        journey.expect(journey.element("approvals-asked"))
        journey.expect(journey.element("approval-waits-for-answer"))
        journey.capture("leave-asked")
    }

    @MainActor func testOpenThePhotoSentForACorrectionEN() {
        let journey = AppJourney(self, "en", person: "owner", features: AppJourney.everyFeature)
        guard AppJourney.openLoadedManagementRequests(journey) else { return }
        journey.expect(journey.element("requests-inbox"))
        journey.tap("approval-row-req-3c4d5e")
        journey.tap("approval-proof-image")
        journey.expectPicture("approval-proof-photo-shown")
        journey.capture("proof-photo")
        journey.tap("approval-proof-close")
    }

    @MainActor func testReplyAboutLeaveAR() {
        let journey = employee("ar", tab: Self.leaveTab)
        let waiting = NSPredicate(format: "identifier == 'leave-request-row' AND label CONTAINS %@", "مطلوب ردك")
        let row = journey.app.buttons.matching(waiting).firstMatch
        journey.expect(row)
        row.tap()
        journey.type("نعم، زيارة عائلية", into: "leave-reply-field")
        journey.tap("leave-reply-send")
        journey.expect(journey.element("leave-message-reply"))
        journey.capture("leave-replied")
    }

    @MainActor func testSendTheLocationHRAskedForEN() {
        let journey = employee("en", tab: Self.attendanceTab)
        journey.tap("attendance-proof-gps")
        let location = journey.button("attendance-proof-gps")
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: location)
        wait(for: [gone], timeout: 15)
        journey.expect(journey.button("attendance-proof-photo"))
        journey.capture("proof-location-sent")
    }

    @MainActor
    private func employee(_ language: String, tab: Int) -> AppJourney {
        let journey = AppJourney(self, language, person: "employee", features: AppJourney.everyFeature)
        let bar = journey.app.tabBars.firstMatch
        journey.expect(bar)
        bar.buttons.element(boundBy: tab).tap()
        return journey
    }
}

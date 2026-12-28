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
        guard openLoadedManagementRequests(journey) else { return }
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
        returnToApprovedInbox(journey)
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

    @MainActor func testOwnPayslipPDFOpensFromArabicEmployeeSpace() throws {
        let journey = AppJourney(self, "ar", person: "employee", features: AppJourney.everyFeature)
        let bar = journey.app.tabBars.firstMatch
        journey.expect(bar)
        bar.buttons.element(boundBy: 2).tap()
        journey.tap("payslip-row")
        journey.expect(journey.element("payslip-detail"))
        journey.expect(journey.button("payslip-pdf"))

        // Match the displayed Gregorian month in the app's Arabic locale with Western digits.
        var locale = Locale.Components(locale: Locale(identifier: "ar"))
        locale.numberingSystem = Locale.NumberingSystem("latn")
        let formatter = DateFormatter()
        formatter.locale = Locale(components: locale)
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .gmt
        formatter.setLocalizedDateFormatFromTemplate("MMMM y")
        let monthLabels = journey.app.staticTexts.matching(identifier: "payslip-detail")
            .allElementsBoundByAccessibilityElement.map(\.label)
        let dates = monthLabels.compactMap { label -> Date? in
            guard let date = formatter.date(from: label), formatter.string(from: date) == label else { return nil }
            return date
        }
        XCTAssertEqual(dates.count, 1, "The selected detail must show one Arabic month")
        let date = try XCTUnwrap(dates.first)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM"
        let title = "payslip-\(formatter.string(from: date))"
        let close = journey.button("QLOverlayDoneButtonAccessibilityIdentifier")
        let preview = journey.app.navigationBars.matching(identifier: title).firstMatch
        let pdf = journey.app.otherElements.matching(identifier: "QLPDFViewControllerViewAccessibilityIdentifier")
            .firstMatch
        journey.tap("payslip-pdf")
        XCTAssertTrue(close.waitForExistence(timeout: 60) || close.exists, "Quick Look did not open")
        journey.expect(preview, "selected Arabic payslip title")
        journey.expect(pdf, "Quick Look PDF viewer")

        XCUIDevice.shared.press(.home)
        journey.app.activate()
        let closed = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: preview)
        if XCTWaiter.wait(for: [closed], timeout: 15) != .completed {
            XCTAssertFalse(preview.exists, "A private preview must not survive backgrounding")
        }
        XCTAssertFalse(close.exists, "Quick Look must close on background")
        XCTAssertFalse(pdf.exists, "The private viewer must retire")
        journey.expect(journey.button("payslip-pdf"))
        journey.tap("payslip-pdf")
        XCTAssertTrue(close.waitForExistence(timeout: 60) || close.exists, "Quick Look did not reopen")
        journey.expect(preview, "same selected Arabic payslip title")
        journey.expect(pdf, "Quick Look PDF viewer")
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

private extension WorkJourneyUITests {
    /// Home lays out the requests button before the asynchronous list and dashboard settle.
    /// Do not query hittability on the transient invalid frame or use an unbound fallback element.
    @MainActor
    func openLoadedManagementRequests(_ journey: AppJourney) -> Bool {
        let app = journey.app
        let buttons = app.buttons.matching(NSPredicate(
            format: "identifier == %@ AND label == %@", "management-open-requests", "See all requests"
        ))
        let deadline = Date().addingTimeInterval(30)
        var scrolled = false
        var lastObservation = "No settled Management Home viewport"
        while Date() < deadline {
            if let viewport = loadedManagementViewport(journey, requireCount: !scrolled) {
                let matches = buttons.allElementsBoundByAccessibilityElement
                lastObservation = "Exact button candidates: \(matches.count), viewport: \(viewport)"
                if matches.count == 1, let button = matches.first, button.exists {
                    let frame = button.frame
                    lastObservation += ", frame: \(frame)"
                    if usable(frame), viewport.contains(CGPoint(x: frame.midX, y: frame.midY)) {
                        // A real qualified frame can arrive at the deadline after slow AX queries.
                        // Confirm it once now instead of requiring another full polling iteration.
                        if let confirmed = confirmLoadedManagementRequests(
                            journey, buttons: buttons, frame: frame, requireCount: !scrolled
                        ) {
                            confirmed.tap()
                            return true
                        }
                        lastObservation += ", second exact visible/hittable frame not established"
                    } else if usable(frame), frame.midY >= viewport.maxY, !scrolled {
                        app.swipeUp(velocity: .slow)
                        scrolled = true
                    }
                } else if matches.isEmpty, !scrolled {
                    app.swipeUp(velocity: .slow)
                    scrolled = true
                }
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        XCTFail(
            "The loaded Management Home must expose one visible, hittable See all requests button. \(lastObservation)"
        )
        return false
    }

    @MainActor
    func confirmLoadedManagementRequests(
        _ journey: AppJourney, buttons: XCUIElementQuery, frame: CGRect, requireCount: Bool
    ) -> XCUIElement? {
        RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        // Re-establish the same loaded/selected Home and exact unique button, never a fallback.
        guard let viewport = loadedManagementViewport(journey, requireCount: requireCount) else { return nil }
        let matches = buttons.allElementsBoundByAccessibilityElement
        guard matches.count == 1, let button = matches.first, button.exists else { return nil }
        let currentFrame = button.frame
        guard usable(currentFrame), currentFrame == frame,
              viewport.contains(CGPoint(x: currentFrame.midX, y: currentFrame.midY)),
              button.isHittable else { return nil }
        return button
    }

    @MainActor
    func loadedManagementViewport(_ journey: AppJourney, requireCount: Bool) -> CGRect? {
        let app = journey.app
        // After the single scroll, the already-observed count may be virtualized offscreen.
        guard journey.element("management-home").exists,
              !requireCount || journey.element("management-needs-you-count").exists,
              !journey.element("live-loading").exists, !journey.element("live-problem").exists else { return nil }
        let navs = app.navigationBars.matching(identifier: "Home").allElementsBoundByAccessibilityElement
        let bars = app.tabBars.allElementsBoundByAccessibilityElement
        guard navs.count == 1, let nav = navs.first, bars.count == 1, let bar = bars.first else { return nil }
        let home = bar.buttons.matching(NSPredicate(format: "identifier == %@ AND label == %@", "house", "Home"))
            .allElementsBoundByAccessibilityElement
        guard home.count == 1, home.first?.isSelected == true else { return nil }
        let screen = app.frame
        let navFrame = nav.frame
        let barFrame = bar.frame
        guard usable(screen), usable(navFrame), usable(barFrame), screen.intersects(navFrame),
              screen.intersects(barFrame) else { return nil }
        let top = max(screen.minY, navFrame.maxY)
        var bottom = min(screen.maxY, barFrame.minY - 20)
        let keyboard = app.keyboards.firstMatch
        if keyboard.exists, usable(keyboard.frame) {
            bottom = min(bottom, keyboard.frame.minY - 44)
        }
        let viewport = CGRect(x: screen.minX, y: top, width: screen.width, height: max(0, bottom - top))
        return usable(viewport) ? viewport : nil
    }

    func usable(_ frame: CGRect) -> Bool {
        !frame.isNull && !frame.isInfinite && !frame.isEmpty &&
            frame.minX.isFinite && frame.minY.isFinite && frame.maxX.isFinite && frame.maxY.isFinite
    }

    @MainActor
    func returnToApprovedInbox(_ journey: AppJourney) {
        // The page attempts an automatic return on decision, but the native run retained the
        // detail with its receipt and gone state. Functional QA does not establish auto-return.
        let receipt = NSPredicate(format: "identifier == %@ AND label == %@", "approvals-decided", "Leave approved")
        let requestsBar = journey.app.navigationBars.matching(identifier: "Requests").firstMatch
        let inbox = journey.element("requests-inbox")
        let detailBar = journey.app.navigationBars.matching(identifier: "Request details").firstMatch
        let detail = journey.element("approval-detail")
        let detailReceipt = detail.descendants(matching: .any).matching(receipt).firstMatch
        let gone = detail.staticTexts.matching(NSPredicate(
            format: "identifier == %@ AND label == %@", "approval-gone", "This request is no longer waiting."
        )).firstMatch
        let approve = detail.buttons.matching(identifier: "approval-approve").firstMatch

        func atInbox() -> Bool {
            requestsBar.exists && inbox.exists && !detailBar.exists
        }

        func backFromDecidedDetail() -> Bool {
            guard detailBar.exists, detail.exists, detailReceipt.exists, gone.exists, !approve.exists else {
                return false
            }
            // Check the live route again; the detail may have popped while its decision state was queried.
            guard !atInbox(), detailBar.exists else { return false }
            let backs = detailBar.buttons.matching(NSPredicate(
                format: "identifier == %@ AND label == %@", "BackButton", "Requests"
            )).allElementsBoundByAccessibilityElement
            guard backs.count == 1, let back = backs.first, back.isHittable else { return false }
            back.tap()
            return true
        }

        // Wait for either a genuinely returned inbox or an exact decided detail with one usable Back.
        let deadline = Date().addingTimeInterval(15)
        var returnedOrTapped = false
        while Date() < deadline {
            if atInbox() || backFromDecidedDetail() {
                returnedOrTapped = true
                break
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        XCTAssertTrue(returnedOrTapped || atInbox(), "Neither the Requests inbox nor a decided detail was ready")
        journey.expect(requestsBar, "Requests navigation")
        journey.expect(inbox)
        let dismissed = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: detailBar)
        wait(for: [dismissed], timeout: 15)
        XCTAssertTrue(atInbox(), "The Requests inbox must be current")
        journey.expect(inbox.descendants(matching: .any).matching(receipt).firstMatch, "receipt in inbox")
        journey.settle("inbox after approval")
    }
}

import XCTest

/// The main management jobs behind server features: approve pay, add a task, ask Dina.
final class ManagementJourneyUITests: XCTestCase {
    private static let peopleTab = 1
    private static let hiringTab = 2
    private static let payrollTab = 3
    private static let moreTab = 4

    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor func testApprovePayrollShowsTheFiguresFirst() {
        let journey = open("en", tab: Self.payrollTab, page: "payrollRuns")
        let waiting = journey.app.buttons.matching(identifier: "payroll-run-row").element(boundBy: 1)
        journey.expect(waiting)
        waiting.tap()
        journey.settle("payroll run")
        journey.capture("payroll-run")
        journey.tap("payroll-action-approve")
        journey.expect(journey.button("payroll-confirm"))
        journey.capture("payroll-confirm")
        journey.tap("payroll-confirm")
        journey.expect(journey.element("payroll-step-done"))
    }

    @MainActor func testPutAReviewedRunBackToDraft() {
        let journey = open("en", tab: Self.payrollTab, page: "payrollRuns")
        let reviewed = journey.app.buttons.matching(identifier: "payroll-run-row").element(boundBy: 1)
        journey.expect(reviewed)
        reviewed.tap()
        journey.settle("payroll run")
        journey.tap("payroll-reopen")
        journey.confirm("Back to draft")
        journey.expect(journey.element("payroll-change-done"))
    }

    @MainActor func testAddTask() {
        let journey = open("en", tab: Self.moreTab, page: "tasks")
        journey.tap("tasks-add")
        journey.type("Call the insurance office", into: "task-form-title")
        journey.capture("task-form")
        journey.tap("task-form-save")
        journey.expect(journey.element("tasks-row"))
        XCTAssertFalse(journey.element("task-form-title").exists, "The form closes once the task is saved")
    }

    @MainActor func testAskDinaAR() {
        let journey = open("ar", tab: Self.moreTab, page: "dina")
        journey.tap("dina-new-chat")
        journey.type("How many people are on leave today?", into: "dina-input")
        XCTAssertTrue(journey.app.keyboards.firstMatch.waitForExistence(timeout: 15))
        XCTAssertFalse(journey.button("dina-tab-home").exists, "The dock hides while the actual keyboard is open")
        journey.tap("dina-send")
        journey.expect(journey.element("dina-message-answer"))
        journey.capture("dina-answer")
    }

    @MainActor func testDinaMemoryCenterEN() {
        memoryCenter("en")
    }

    @MainActor func testDinaMemoryCenterAR() {
        memoryCenter("ar")
    }

    @MainActor
    private func memoryCenter(_ language: String) {
        let journey = open(language, tab: Self.moreTab, page: "dina")
        journey.tap("dina-tab-more")
        journey.tap("dina-memory-link")
        journey.settle("Dina memories")
        journey.tap("dina-memory-scope")
        let company = journey.app.buttons[language == "ar" ? "الشركة" : "Company"].firstMatch
        journey.expect(company)
        company.tap()
        journey.settle("company memories")
        let row = journey.app.staticTexts.matching(identifier: "dina-memory-row")
            .matching(NSPredicate(format: "label == %@", "The work week starts on Sunday.")).firstMatch
        journey.expect(row)
        XCTAssertFalse(journey.element("dina-memory-input").exists)
        XCTAssertFalse(journey.button("dina-memory-forget").exists)

        journey.tap("dina-memory-scope")
        let personal = journey.app.buttons[language == "ar" ? "الشخصية" : "Personal"].firstMatch
        journey.expect(personal)
        personal.tap()
        journey.settle("personal memories")
        let instruction = "Prefer short QA reports"
        journey.type(instruction, into: "dina-memory-input")
        journey.tap("dina-memory-add")
        let reviewed = journey.element("dina-memory-reviewed-text")
        journey.expect(reviewed)
        XCTAssertEqual(reviewed.label, instruction)
        journey.tap("dina-memory-add-confirm")
        let notice = journey.app.staticTexts.matching(NSPredicate(
            format: "identifier == %@ AND label == %@",
            "dina-memory-notice", language == "ar" ? "تمت إضافة الذكرى." : "Memory added."
        )).firstMatch
        // This exact notice requires a fresh read of the saved personal memory; it is not a button to reach.
        XCTAssertTrue(notice.waitForExistence(timeout: 15), "Missing verified memory addition notice")
    }

    @MainActor func testReportChartsEN() {
        reportCharts("en")
    }

    @MainActor func testReportChartsAR() {
        reportCharts("ar")
    }

    @MainActor
    private func reportCharts(_ language: String) {
        let journey = open(language, tab: Self.moreTab, page: "reports")
        journey.expect(journey.element("report-attendance"))
        journey.capture("report-charts")
        journey.expect(journey.reach("report-payroll-EGP"))
        journey.capture("report-payroll")
        journey.app.navigationBars.buttons.firstMatch.tap()
        journey.tap("hr-space-page-space.route.finance")
        journey.settle("finance")
        journey.expect(journey.element("finance-page"))
        // The synthetic current month is empty, not a fabricated zero or a previous month's totals.
        journey.expect(journey.element("finance-payroll-empty"))
        XCTAssertFalse(journey.element("paid-payroll-unavailable").exists)
    }

    @MainActor func testEveryonesAttendanceOpensAPersonsMonth() {
        let journey = open("en", tab: Self.peopleTab, page: "attendance")
        let day = journey.app.segmentedControls["team-attendance-view"].buttons["Day"]
        journey.expect(day)
        XCTAssertTrue(day.isSelected)
        let title = journey.element("team-attendance-day-title")
        journey.expect(title)
        let selectedDay = title.label
        XCTAssertFalse(selectedDay.isEmpty)
        _ = journey.reach("team-attendance-row")
        let predicate = NSPredicate(
            format: "identifier == %@ AND label BEGINSWITH %@", "team-attendance-row", "Mona Sample,"
        )
        let cells = journey.app.cells.containing(predicate)
        XCTAssertEqual(cells.count, 1)
        let cell = cells.element
        XCTAssertFalse(cell.buttons.matching(identifier: "team-attendance-filter").firstMatch.exists)
        let rows = cell.buttons.matching(predicate)
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(journey.app.buttons.matching(predicate).count, 1)
        let row = rows.element
        XCTAssertTrue(row.exists && row.isHittable)
        XCTAssertTrue(cell.frame.contains(row.frame))
        XCTAssertTrue(journey.app.frame.contains(row.frame))
        XCTAssertEqual(title.label, selectedDay)
        row.tap()
        journey.expect(journey.element("team-person-month-title"))
        journey.expect(journey.app.navigationBars["Mona Sample"])
        let date = journey.element("team-selected-day-date")
        journey.expect(date)
        XCTAssertEqual(date.label, selectedDay)
        let record = journey.element("team-selected-day-record")
        journey.expect(record)
        XCTAssertTrue(record.label.hasPrefix("Mona Sample"))
        journey.expect(journey.element("team-person-day-row"))
    }

    @MainActor func testDeletingAPlaceInUseSaysWhy() {
        let journey = open("en", tab: Self.peopleTab, page: "workplaces")
        journey.tap("places-row")
        journey.tap("place-delete")
        journey.confirm("Delete place")
        journey.expect(journey.element("place-refused"))
    }

    @MainActor func testChangingTheWorkingWeekIsPreviewedFirst() {
        let journey = open("en", tab: Self.peopleTab, page: "attendance")
        journey.tap("team-week")
        journey.tap("week-sat")
        journey.app.buttons["Working"].firstMatch.tap()
        journey.tap("week-preview")
        journey.expect(journey.element("schedule-target-count"))
        journey.tap("schedule-confirm")
        journey.expect(journey.element("schedule-saved"))
    }

    @MainActor func testWhoIsAwayOpensFromTeamLeave() {
        let journey = open("en", tab: Self.peopleTab, page: "leaves", route: "shell.leave")
        journey.tap("team-leave-away")
        journey.expect(journey.element("away-row"))
    }

    @MainActor func testEditingACandidate() {
        let journey = openFirstCandidate()
        journey.tap("candidate-edit")
        journey.type(" Lead", into: "candidate-edit-title")
        journey.capture("candidate-edit")
        journey.tap("candidate-edit-save")
        journey.expect(journey.element("candidate-edit"))
        XCTAssertFalse(journey.element("candidate-edit-title").exists, "The form closes once the change is saved")
    }

    @MainActor func testArchivingThenRestoringACandidate() {
        let journey = openFirstCandidate()
        journey.tap("candidate-archive")
        journey.confirm("Archive candidate")
        journey.expect(journey.element("candidate-restore"))
        journey.app.navigationBars.buttons.firstMatch.tap()
        journey.tap("candidate-archived-filter")
        journey.app.buttons["Archived"].firstMatch.tap()
        journey.settle("archived candidates")
        journey.capture("candidates-archived")
        journey.tap("candidate-row")
        journey.tap("candidate-restore")
        journey.confirm("Restore candidate")
        journey.expect(journey.element("candidate-archive"))
    }

    @MainActor func testSendingAScorecard() {
        let journey = openFirstCandidate()
        journey.tap("candidate-scorecards")
        journey.tap("scorecard-add")
        journey.tap("scorecard-template-picker")
        journey.app.buttons["Sample interview"].firstMatch.tap()
        journey.tap("scorecard-score-communication")
        journey.app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "4")).firstMatch.tap()
        journey.capture("scorecard-form")
        journey.tap("scorecard-send")
        journey.confirm("Send scorecard")
        let receipt = journey.app.staticTexts.matching(NSPredicate(
            format: "identifier == %@ AND label == %@",
            "scorecard-receipt-verified", "Scorecard saved and found on this application."
        )).firstMatch
        // The receipt can appear while a busy simulator is finishing its first accessibility query.
        XCTAssertTrue(receipt.waitForExistence(timeout: 45) || receipt.exists,
                      "Missing verified scorecard receipt. On screen:\n\(journey.app.debugDescription)")
        journey.expect(journey.element("scorecard-add"))
        XCTAssertFalse(journey.element("scorecard-send").exists, "The form closes once the card is sent")
    }

    @MainActor
    private func openFirstCandidate() -> AppJourney {
        let journey = open("en", tab: Self.hiringTab, page: "candidates")
        journey.tap("candidate-row")
        journey.settle("candidate")
        return journey
    }

    @MainActor
    private func open(_ language: String, tab: Int, page: String, route: String? = nil) -> AppJourney {
        let journey = AppJourney(self, language, person: "owner", features: AppJourney.everyFeature)
        let bar = journey.app.tabBars.firstMatch
        journey.expect(bar)
        bar.buttons.element(boundBy: tab).tap()
        journey.tap("hr-space-page-\(route ?? "space.route.\(page)")")
        journey.settle(page)
        return journey
    }
}

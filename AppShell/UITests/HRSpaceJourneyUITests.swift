import XCTest

/// Explicit DEBUG synthetic route/admission fixtures, not live accounts.
final class HRSpaceJourneyUITests: XCTestCase {
    @MainActor
    func testLinkedManagementFirstAndEmployeeOnlyIsolationEN() throws {
        let app = launch(arabic: false)
        try signIn(app, account: "linked")
        try verifyLinkedManagementAndLeave(app)
        try signOut(app)

        try signIn(app, account: "employee")
        try verifyEmployeeOnly(app)
        try signOut(app)

        try signIn(app, account: "management")
        try require(app.staticTexts["management-workspace-name"], visible: true)
        XCTAssertFalse(identified(app, "hr-space-switch").exists)
        XCTAssertFalse(app.tabBars.buttons["Leave"].exists)
        XCTAssertFalse(app.staticTexts["Sample employee only"].exists)
        app.terminate()
    }

    @MainActor
    func testLimitedWorkSpaceAndNoGrantedSpaceAR() throws {
        let app = launch(arabic: true)
        let leave = "\u{0627}\u{0644}\u{0625}\u{062C}\u{0627}\u{0632}\u{0627}\u{062A}"
        try signIn(app, account: "limited")
        try require(app.staticTexts["management-workspace-name"], visible: true)
        XCTAssertFalse(app.buttons["management-open-requests"].exists)
        XCTAssertFalse(app.buttons["management-open-people"].exists)
        try switchSpace(app, identifier: "hr-space-employee")
        try require(app.staticTexts["hr-space-limited-home"], visible: true)
        XCTAssertEqual(app.tabBars.buttons.count, 2)
        XCTAssertFalse(app.tabBars.buttons[leave].exists)
        XCTAssertFalse(app.buttons["employee-leave-row"].exists)
        XCTAssertFalse(app.staticTexts["Sample linked employee"].exists)
        try NativeJourneyCapture.capture(self, app: app, name: "hr-space-ar-01-limited-workspace")
        try tap(app.tabBars.buttons["\u{0623}\u{0646}\u{0627}"])
        try require(app.descendants(matching: .any)["employee-self-profile-identity"], visible: true)
        XCTAssertFalse(app.staticTexts["Sample specialist"].exists)
        XCTAssertFalse(app.staticTexts["Sample team"].exists)
        try switchSpace(app, identifier: "hr-space-management")
        try require(app.staticTexts["management-workspace-name"], visible: true)
        try signOut(app, myDayUnavailable: true)

        try signIn(app, account: "work")
        try require(app.staticTexts["hr-space-limited-home"], visible: true)
        XCTAssertFalse(identified(app, "hr-space-switch").exists)
        XCTAssertFalse(app.tabBars.buttons[leave].exists)
        try signOut(app)

        try signIn(app, account: "denied")
        try require(app.staticTexts["hr-space-unavailable"], visible: true)
        XCTAssertFalse(identified(app, "hr-space-switch").exists)
        XCTAssertFalse(app.staticTexts["management-workspace-name"].exists)
        XCTAssertFalse(app.staticTexts["hr-space-limited-home"].exists)
        try tap(app.buttons["shell-sign-out"])
        try require(app.buttons["auth-sign-in"], visible: true)

        try signIn(app, account: "management")
        try verifyArabicManagementPersonDetail(app)
        app.terminate()
    }

    @MainActor
    func testGroupedManagementReadRoutesEN() throws {
        let app = launch(arabic: false)
        try signIn(app, account: "management")
        try require(app.staticTexts["management-workspace-name"], visible: true)
        try verifyRequestFilterAndDetail(app)
        try verifyPeopleSearch(app)
        try verifyHiringDetail(app)

        try tap(app.tabBars.buttons["Payroll"])
        try require(app.staticTexts["business-synthetic-review"], visible: true)
        try tap(app.tabBars.buttons["More"])
        try require(app.staticTexts["business-synthetic-review"], visible: true)
        try verifyManagementDina(app)
        try openPage(app, key: "space.route.settings")
        try require(app.staticTexts["business-synthetic-review"], visible: true)
        try tap(app.buttons["business-open-billing"])
        try require(app.navigationBars["Billing"])
        try require(app.staticTexts["business-synthetic-review"], visible: true)
        XCTAssertFalse(app.buttons["Checkout"].exists)
        try tap(app.navigationBars["Billing"].buttons.firstMatch)
        try require(app.navigationBars["Settings"])
        try require(app.buttons["business-open-billing"], visible: true)
        try tap(app.tabBars.buttons["Home"])
        try require(app.staticTexts["management-workspace-name"], visible: true)
        XCTAssertFalse(app.buttons["dina-review-history-row"].exists)
        XCTAssertFalse(app.buttons["hwt-open-record"].exists)
        try tap(identified(app, "hr-space-account"))
        try tap(identified(app, "hr-space-my-day"))
        try require(app.buttons["hwt-open-record"].firstMatch, visible: true)
        try tap(app.tabBars.buttons["Home"])
        try require(app.staticTexts["management-workspace-name"], visible: true)
        app.terminate()
    }

    @MainActor
    private func openPage(_ app: XCUIApplication, key: String) throws {
        try tap(identified(app, "hr-space-pages"))
        try tap(identified(app, "hr-space-page-\(key)"))
    }

    @MainActor
    private func launch(arabic: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        let language = arabic ? "ar" : "en"
        continueAfterFailure = false
        app.launchArguments = [
            "--hr-space-journey-fixture", "--locale", language, "--appearance", arabic ? "dark" : "light",
            "-AppleLanguages", "(\(language))", "-AppleLocale", arabic ? "ar_SA" : "en_US",
        ]
        app.launch()
        return app
    }

    @MainActor
    private func signIn(_ app: XCUIApplication, account: String) throws {
        let email = app.textFields["auth-email"]
        try require(email, visible: true)
        email.tap()
        email.typeText("space-\(account)@example.invalid")
        let password = app.secureTextFields["auth-password"]
        try require(password, visible: true)
        password.tap()
        password.typeText("246810")
        let signIn = app.buttons["auth-sign-in"]
        try require(signIn)
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: signIn)
        guard XCTWaiter.wait(for: [enabled], timeout: 10) == .completed else {
            XCTFail("Sign-in did not become enabled")
            throw SpaceCheckpointError.notReady
        }
        if signIn.isHittable {
            signIn.tap()
        } else {
            password.typeText("\n")
        }
    }

    @MainActor
    private func switchSpace(_ app: XCUIApplication, identifier: String) throws {
        try tap(identified(app, "hr-space-switch"))
        try tap(identified(app, identifier))
    }

    @MainActor
    private func signOut(_ app: XCUIApplication, myDayUnavailable: Bool = false) throws {
        try tap(identified(app, "hr-space-account"))
        if myDayUnavailable {
            XCTAssertFalse(identified(app, "hr-space-my-day").exists)
        }
        try tap(app.buttons["shell-sign-out"].firstMatch)
        try require(app.buttons["auth-sign-in"], visible: true)
        XCTAssertFalse(app.buttons["auth-sign-in"].isEnabled)
    }

    @MainActor
    private func identified(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @MainActor
    private func tap(
        _ element: XCUIElement,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        try require(element, visible: true, file: file, line: line)
        element.tap()
    }

    @MainActor
    private func require(
        _ element: XCUIElement,
        visible: Bool = false,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        guard element.waitForExistence(timeout: 20) else {
            XCTFail("Expected native space checkpoint is missing", file: file, line: line)
            throw SpaceCheckpointError.notReady
        }
        if visible {
            let expectation = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "hittable == true"),
                object: element
            )
            guard XCTWaiter.wait(for: [expectation], timeout: 10) == .completed else {
                XCTFail("Native space checkpoint is not hittable", file: file, line: line)
                throw SpaceCheckpointError.notReady
            }
        }
    }

    private enum SpaceCheckpointError: Error {
        case notReady
    }
}

private extension HRSpaceJourneyUITests {
    @MainActor
    func verifyLinkedManagementAndLeave(_ app: XCUIApplication) throws {
        try require(app.staticTexts["management-workspace-name"], visible: true)
        for label in ["Home", "People", "Hiring", "Payroll", "More"] {
            try require(app.tabBars.buttons[label], visible: true)
        }
        XCTAssertFalse(app.buttons["dina-review-history-row"].exists)
        XCTAssertFalse(app.buttons["hwt-open-record"].exists)
        XCTAssertFalse(app.staticTexts["Sample linked employee"].exists)
        try NativeJourneyCapture.capture(self, app: app, name: "hr-space-en-01-linked-management")
        try tap(app.tabBars.buttons["More"])
        try openPage(app, key: "space.route.dina")
        try require(app.buttons["dina-review-history-row"].firstMatch, visible: true)
        try require(dinaSection(app, key: "chat", label: "Chats"), visible: true)
        try require(dinaSection(app, key: "files", label: "Files"), visible: true)
        XCTAssertFalse(dinaSection(app, key: "approvals", label: "Approvals").exists)
        XCTAssertFalse(app.buttons["dina-review-section-approvals"].exists)
        try tap(app.tabBars.buttons["Home"])
        try require(app.staticTexts["management-workspace-name"], visible: true)
        try switchSpace(app, identifier: "hr-space-employee")
        try require(app.staticTexts["Sample linked employee"], visible: true)
        try tap(app.tabBars.buttons["Leave"])
        let row = app.buttons["employee-leave-row"].firstMatch
        try require(row, visible: true)
        XCTAssertTrue(row.label.contains("Sample linked leave"))
        try tap(row)
        try require(app.buttons["employee-leave-close"], visible: true)
        try require(app.staticTexts["Workdays unavailable"])
        XCTAssertFalse(app.buttons["Approve"].exists)
        XCTAssertFalse(app.buttons["Reject"].exists)
        try NativeJourneyCapture.capture(self, app: app, name: "hr-space-en-02-linked-leave-detail")
        // Foreground admission discards the personal stack before fresh Management-first admission.
        XCUIDevice.shared.press(.home)
        app.activate()
        try require(app.staticTexts["management-workspace-name"], visible: true)
        XCTAssertFalse(app.buttons["employee-leave-close"].exists)
        XCTAssertFalse(row.exists)
        try switchSpace(app, identifier: "hr-space-employee")
        try require(app.staticTexts["Sample linked employee"], visible: true)
        XCTAssertFalse(row.exists)
        try switchSpace(app, identifier: "hr-space-management")
        try require(app.staticTexts["management-workspace-name"], visible: true)
        XCTAssertFalse(app.staticTexts["Sample linked employee"].exists)
    }

    @MainActor
    func verifyEmployeeOnly(_ app: XCUIApplication) throws {
        try require(app.staticTexts["Sample employee only"], visible: true)
        XCTAssertFalse(identified(app, "hr-space-switch").exists)
        XCTAssertFalse(app.staticTexts["Sample linked employee"].exists)
        try tap(app.tabBars.buttons["Leave"])
        let row = app.buttons["employee-leave-row"].firstMatch
        try require(row, visible: true)
        XCTAssertTrue(row.label.contains("Sample employee leave"))
        try tap(app.tabBars.buttons["Attendance"])
        try require(app.descendants(matching: .any)["employee-attendance-day-row"].firstMatch, visible: true)
        try NativeJourneyCapture.capture(self, app: app, name: "hr-space-en-03-employee-attendance")
        try tap(app.tabBars.buttons["Payslips"])
        try require(app.descendants(matching: .any)["employee-payslip-row"].firstMatch, visible: true)
        try tap(app.tabBars.buttons["Home"])
        try openPage(app, key: "space.route.documents")
        try require(app.staticTexts["Sample employment document"], visible: true)
        try tap(app.tabBars.buttons["Me"])
        try require(app.descendants(matching: .any)["employee-self-profile-identity"], visible: true)
        try require(app.staticTexts["Sample specialist"])
    }

    @MainActor
    func verifyRequestFilterAndDetail(_ app: XCUIApplication) throws {
        try tap(app.buttons["management-open-requests"])
        let row = app.buttons["management-request-row"].firstMatch
        try require(row, visible: true)
        try tap(identified(app, "management-request-status"))
        let option = identified(app, "management-request-status-approved")
        // Native Picker options can be exposed as menu items instead of buttons.
        if option.waitForExistence(timeout: 5) {
            try tap(option)
        } else {
            try tap(app.menuItems.matching(NSPredicate(format: "label == %@", "Approved")).firstMatch)
        }
        try require(row, visible: true)
        let filtered = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS %@", "Sample medical leave B"),
            object: row
        )
        XCTAssertEqual(XCTWaiter.wait(for: [filtered], timeout: 10), .completed)
        XCTAssertTrue(row.label.contains("Sample medical leave B"))
        XCTAssertTrue(row.label.contains("Approved"))
        XCTAssertEqual(app.buttons.matching(identifier: "management-request-row").count, 1)
        try tap(row)
        let close = app.buttons["management-detail-close"]
        try require(close, visible: true)
        try require(app.staticTexts["Read only"], visible: true)
        XCTAssertFalse(app.buttons["Approve"].exists)
        XCTAssertFalse(app.buttons["Reject"].exists)
        let detailTitle = app.staticTexts["Sample medical leave B"].firstMatch
        if !detailTitle.isHittable {
            app.swipeUp()
        }
        try require(detailTitle, visible: true)
        try NativeJourneyCapture.capture(self, app: app, name: "hr-space-en-04-management-request-detail")
        try tap(close)
        try require(row, visible: true)
        XCTAssertTrue(row.label.contains("Sample medical leave B"))
    }

    @MainActor
    func verifyPeopleSearch(_ app: XCUIApplication) throws {
        try tap(app.tabBars.buttons["People"])
        let allowed = app.buttons["management-person-row"].firstMatch
        try require(allowed, visible: true)
        let search = app.searchFields.firstMatch
        if !search.exists || !search.isHittable {
            app.swipeDown()
        }
        try require(search, visible: true)
        search.tap()
        search.typeText("Sample employee B")
        let readOnly = app.descendants(matching: .any)["management-person-readonly-row"].firstMatch
        try require(readOnly, visible: true)
        XCTAssertTrue(readOnly.label.contains("Sample employee B"))
        XCTAssertFalse(allowed.exists)
        try tap(app.buttons["Cancel"].firstMatch)
        try require(allowed, visible: true)
    }

    @MainActor
    func verifyHiringDetail(_ app: XCUIApplication) throws {
        try tap(app.tabBars.buttons["Hiring"])
        let row = app.buttons["hwt-open-record"].firstMatch
        try require(row, visible: true)
        try tap(row)
        try require(app.descendants(matching: .any)["hwt-record-detail"].firstMatch)
        try require(app.navigationBars["Details"])
        let done = app.buttons["Done"].firstMatch
        try require(done, visible: true)
        XCTAssertFalse(app.buttons["Edit"].exists)
        XCTAssertFalse(app.buttons["Hire"].exists)
        try NativeJourneyCapture.capture(self, app: app, name: "hr-space-en-05-management-hiring-detail")
        try tap(done)
        try require(row, visible: true)
    }

    @MainActor
    func verifyManagementDina(_ app: XCUIApplication) throws {
        try openPage(app, key: "space.route.dina")
        let row = app.buttons["dina-review-history-row"].firstMatch
        try require(row, visible: true)
        let approvals = dinaSection(app, key: "approvals", label: "Approvals")
        try require(approvals, visible: true)
        try tap(row)
        try require(app.staticTexts["dina-review-thread-title"], visible: true)
        let send = app.buttons["Sending is unavailable"].firstMatch
        try require(send, visible: true)
        XCTAssertFalse(send.isEnabled)
        try NativeJourneyCapture.capture(self, app: app, name: "hr-space-en-06-management-dina-thread")
        try tap(app.buttons["dina-review-thread-back"])
        try require(row, visible: true)
        try tap(approvals)
        try require(app.descendants(matching: .any)["dina-review-record-row"].firstMatch, visible: true)
        XCTAssertFalse(app.buttons["Approve"].exists)
        XCTAssertFalse(app.buttons["Reject"].exists)
    }

    @MainActor
    func verifyArabicManagementPersonDetail(_ app: XCUIApplication) throws {
        try require(app.staticTexts["management-workspace-name"], visible: true)
        try tap(app.buttons["management-open-people"])
        let row = app.buttons["management-person-row"].firstMatch
        try require(row, visible: true)
        try tap(row)
        let close = app.buttons["management-detail-close"]
        try require(close, visible: true)
        try require(
            app.staticTexts["\u{0644}\u{0644}\u{0642}\u{0631}\u{0627}\u{0621}\u{0629} \u{0641}\u{0642}\u{0637}"],
            visible: true
        )
        XCTAssertFalse(app.buttons["\u{062a}\u{0639}\u{062f}\u{064a}\u{0644}"].exists)
        try require(app.staticTexts["Sample employee A"].firstMatch, visible: true)
        try NativeJourneyCapture.capture(self, app: app, name: "hr-space-ar-02-management-person-detail")
        try tap(close)
        try require(row, visible: true)
    }

    @MainActor
    func dinaSection(_ app: XCUIApplication, key: String, label: String) -> XCUIElement {
        let identified = app.buttons["dina-review-section-\(key)"].firstMatch
        if identified.exists {
            return identified
        }
        let picker = app.segmentedControls["dina-review-section"].firstMatch
        return picker.exists ? picker.buttons[label].firstMatch : app.segmentedControls.firstMatch.buttons[label]
            .firstMatch
    }
}

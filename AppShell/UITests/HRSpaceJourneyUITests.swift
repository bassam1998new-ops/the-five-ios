import XCTest

/// Explicit DEBUG synthetic route/admission fixtures, not live accounts.
final class HRSpaceJourneyUITests: XCTestCase {
    @MainActor
    func testLinkedManagementFirstAndEmployeeOnlyIsolationEN() throws {
        let app = launch(arabic: false)
        try signIn(app, account: "linked")
        try require(app.staticTexts["hr-space-management-home"], visible: true)
        XCTAssertFalse(app.staticTexts["Sample linked employee"].exists)
        try switchSpace(app, identifier: "hr-space-employee")
        try require(app.staticTexts["Sample linked employee"], visible: true)
        try tap(app.tabBars.buttons["Leave"])
        let row = app.buttons["employee-leave-row"].firstMatch
        try require(row, visible: true)
        XCTAssertTrue(row.label.contains("Sample linked leave"))
        try tap(row)
        try require(app.buttons["employee-leave-close"], visible: true)
        // Foreground admission discards the personal stack before fresh Management-first admission.
        XCUIDevice.shared.press(.home)
        app.activate()
        try require(app.staticTexts["hr-space-management-home"], visible: true)
        XCTAssertFalse(app.buttons["employee-leave-close"].exists)
        XCTAssertFalse(row.exists)
        try switchSpace(app, identifier: "hr-space-employee")
        try require(app.staticTexts["Sample linked employee"], visible: true)
        XCTAssertFalse(row.exists)
        try switchSpace(app, identifier: "hr-space-management")
        try require(app.staticTexts["hr-space-management-home"], visible: true)
        XCTAssertFalse(app.staticTexts["Sample linked employee"].exists)
        try signOut(app)

        try signIn(app, account: "employee")
        try require(app.staticTexts["Sample employee only"], visible: true)
        XCTAssertFalse(app.buttons["hr-space-switch"].exists)
        XCTAssertFalse(app.staticTexts["Sample linked employee"].exists)
        try tap(app.tabBars.buttons["Leave"])
        try require(row, visible: true)
        XCTAssertTrue(row.label.contains("Sample employee leave"))
        try signOut(app)

        try signIn(app, account: "management")
        try require(app.staticTexts["hr-space-management-home"], visible: true)
        XCTAssertFalse(app.buttons["hr-space-switch"].exists)
        XCTAssertFalse(app.tabBars.buttons["Leave"].exists)
        XCTAssertFalse(app.staticTexts["Sample employee only"].exists)
        app.terminate()
    }

    @MainActor
    func testLimitedWorkSpaceAndNoGrantedSpaceAR() throws {
        let app = launch(arabic: true)
        let leave = "\u{0627}\u{0644}\u{0625}\u{062C}\u{0627}\u{0632}\u{0627}\u{062A}"
        try signIn(app, account: "limited")
        try require(app.staticTexts["hr-space-management-home"], visible: true)
        try switchSpace(app, identifier: "hr-space-employee")
        try require(app.staticTexts["hr-space-limited-home"], visible: true)
        XCTAssertFalse(app.tabBars.buttons[leave].exists)
        XCTAssertFalse(app.buttons["employee-leave-row"].exists)
        XCTAssertFalse(app.staticTexts["Sample linked employee"].exists)
        try tap(app.tabBars.buttons["\u{0623}\u{0646}\u{0627}"])
        try require(app.staticTexts["hr-space-me-state"])
        try switchSpace(app, identifier: "hr-space-management")
        try require(app.staticTexts["hr-space-management-home"], visible: true)
        try signOut(app)

        try signIn(app, account: "work")
        try require(app.staticTexts["hr-space-limited-home"], visible: true)
        XCTAssertFalse(app.buttons["hr-space-switch"].exists)
        XCTAssertFalse(app.tabBars.buttons[leave].exists)
        try signOut(app)

        try signIn(app, account: "denied")
        try require(app.staticTexts["hr-space-unavailable"], visible: true)
        XCTAssertFalse(app.buttons["hr-space-switch"].exists)
        XCTAssertFalse(app.staticTexts["hr-space-management-home"].exists)
        XCTAssertFalse(app.staticTexts["hr-space-limited-home"].exists)
        try tap(app.buttons["shell-sign-out"])
        try require(app.buttons["auth-sign-in"], visible: true)
        app.terminate()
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
        try tap(app.buttons["hr-space-switch"])
        try tap(app.buttons[identifier])
    }

    @MainActor
    private func signOut(_ app: XCUIApplication) throws {
        try tap(app.buttons["hr-space-account"])
        try tap(app.buttons["shell-sign-out"].firstMatch)
        try require(app.buttons["auth-sign-in"], visible: true)
        XCTAssertFalse(app.buttons["auth-sign-in"].isEnabled)
    }

    @MainActor
    private func tap(_ element: XCUIElement) throws {
        try require(element, visible: true)
        element.tap()
    }

    @MainActor
    private func require(_ element: XCUIElement, visible: Bool = false) throws {
        guard element.waitForExistence(timeout: 20) else {
            XCTFail("Expected space checkpoint: \(element.identifier)")
            throw SpaceCheckpointError.notReady
        }
        if visible {
            let expectation = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "hittable == true"),
                object: element
            )
            guard XCTWaiter.wait(for: [expectation], timeout: 10) == .completed else {
                XCTFail("Space checkpoint not hittable: \(element.identifier)")
                throw SpaceCheckpointError.notReady
            }
        }
    }

    private enum SpaceCheckpointError: Error {
        case notReady
    }
}

import XCTest

/// Exercises the real feature composition via disposable in-process transports.
final class EmployeeJourneyUITests: XCTestCase {
    @MainActor
    func testEmployeeJourneyEN() throws {
        try journey(arabic: false)
    }

    @MainActor
    func testEmployeeJourneyAR() throws {
        try journey(arabic: true)
    }

    @MainActor
    private func journey(arabic: Bool) throws {
        let app = XCUIApplication()
        continueAfterFailure = false
        let language = arabic ? "ar" : "en"
        app.launchArguments = [
            "--employee-journey-fixture", "--locale", language, "--appearance", arabic ? "dark" : "light",
            "-AppleLanguages", "(\(language))", "-AppleLocale", arabic ? "ar_SA" : "en_US",
        ]
        app.launch()
        try require(app.staticTexts["employee-fixture-label"], visible: true)
        let signIn = app.buttons["auth-sign-in"]
        try require(signIn, visible: true)
        capture(app, name: "employee-\(language)-01-signin")

        try authenticate(app, employee: "a")
        try verifyMFA(app, language: language)
        try verifyHomeAndLeave(app, arabic: arabic, language: language)
        try switchLanguageAndBack(app, arabic: arabic)
        try verifyAccountIsolation(app, arabic: arabic, language: language)
        app.terminate()
    }

    @MainActor
    private func verifyMFA(_ app: XCUIApplication, language: String) throws {
        let code = app.textFields["auth-code"]
        try require(code)
        code.tap()
        let arabicDigits = Array("٢٤٦٨١٠")
        for (index, digit) in "246810".enumerated() {
            let western = app.keyboards.keys[String(digit)]
            let native = app.keyboards.keys[String(arabicDigits[index])]
            if western.exists {
                western.tap()
            } else {
                try require(native)
                native.tap()
            }
        }
        let verify = app.buttons["auth-verify"]
        try requireEnabled(verify)
        capture(app, name: "employee-\(language)-02-mfa")
        if !verify.isHittable, app.scrollViews.firstMatch.exists {
            app.scrollViews.firstMatch.swipeUp()
        }
        try tap(verify)
    }

    @MainActor
    private func verifyHomeAndLeave(_ app: XCUIApplication, arabic: Bool, language: String) throws {
        try require(app.staticTexts["Sample employee A"], visible: true)
        try require(app.staticTexts[arabic ? "بيانات لوحة المعلومات غير متاحة." : "Dashboard figures are unavailable."])
        XCTAssertFalse(app.staticTexts["Sample employee B"].exists)
        capture(app, name: "employee-\(language)-03-home")

        let leave = arabic ? "الإجازات" : "Leave"
        try tap(app.tabBars.buttons[leave])
        let row = app.buttons["employee-leave-row"].firstMatch
        try require(row, visible: true)
        XCTAssertTrue(row.label.contains("Sample annual leave A"))
        try require(app.staticTexts[arabic ? "رصيد الإجازات غير متاح" : "Leave balance unavailable"])
        try require(app.staticTexts["employee-leave-limited"])
        capture(app, name: "employee-\(language)-04-leave")
        try tap(row)
        try require(app.staticTexts["Sample note A"], visible: true)
        try require(app.staticTexts[arabic ? "أيام العمل غير متاحة" : "Workdays unavailable"])
        for title in arabic ? ["موافقة", "رفض", "طلب إجازة"] : ["Approve", "Reject", "Request leave"] {
            XCTAssertFalse(app.buttons[title].exists)
        }
        capture(app, name: "employee-\(language)-05-detail")
        try tap(app.buttons["employee-leave-close"])
        try require(row, visible: true)
    }

    @MainActor
    private func switchLanguageAndBack(_ app: XCUIApplication, arabic: Bool) throws {
        let originalAccount = arabic ? "الحساب" : "Account"
        let otherAccount = arabic ? "Account" : "الحساب"
        let otherLeave = arabic ? "Leave" : "الإجازات"
        try tap(app.tabBars.buttons[originalAccount])
        try tap(app.buttons["shell-language"])
        try tap(app.buttons[arabic ? "English" : "العربية"].firstMatch)
        try tap(app.tabBars.buttons[otherLeave])
        let row = app.buttons["employee-leave-row"].firstMatch
        try require(row, visible: true)
        XCTAssertTrue(row.label.contains("Sample annual leave A"))
        try tap(app.tabBars.buttons[otherAccount])
        try tap(app.buttons["shell-language"])
        try tap(app.buttons[arabic ? "العربية" : "English"].firstMatch)
        try require(app.tabBars.buttons[originalAccount], visible: true)
    }

    @MainActor
    private func verifyAccountIsolation(_ app: XCUIApplication, arabic: Bool, language: String) throws {
        let leave = arabic ? "الإجازات" : "Leave"
        try tap(app.buttons["shell-sign-out"])
        try require(app.buttons["auth-sign-in"], visible: true)
        XCTAssertFalse(app.staticTexts["Sample employee A"].exists)
        XCTAssertFalse(app.tabBars.buttons[leave].exists)

        try authenticate(app, employee: "b")
        try require(app.staticTexts["Sample employee B"], visible: true)
        XCTAssertFalse(app.staticTexts["Sample employee A"].exists)
        XCTAssertFalse(app.tabBars.buttons[leave].exists)
        XCTAssertFalse(app.buttons["employee-leave-row"].exists)
        XCTAssertFalse(app.staticTexts["Sample note A"].exists)
        XCTAssertFalse(app.buttons["five-product-switcher"].exists && app.buttons["five-product-switcher"].isEnabled)
        capture(app, name: "employee-\(language)-06-second-account")
    }

    @MainActor
    private func authenticate(_ app: XCUIApplication, employee: String) throws {
        let email = app.textFields["auth-email"]
        let address = "employee-\(employee)@example.invalid"
        try require(email, visible: true)
        email.tap()
        email.typeText(address)
        XCTAssertEqual(email.value as? String, address)
        let password = app.secureTextFields["auth-password"]
        try require(password, visible: true)
        password.tap()
        password.typeText("246810")
        let signIn = app.buttons["auth-sign-in"]
        try requireEnabled(signIn)
        if signIn.isHittable {
            signIn.tap()
        } else {
            // Use the real keyboard submit action if the CTA is occluded.
            password.typeText("\n")
        }
    }

    @MainActor
    private func require(_ element: XCUIElement, visible: Bool = false) throws {
        guard element.waitForExistence(timeout: 20) else {
            XCTFail("Expected synthetic checkpoint: \(element.identifier) / \(element.elementType)")
            throw CheckpointError.notReady
        }
        if visible {
            let expectation = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "hittable == true"),
                object: element
            )
            guard XCTWaiter.wait(for: [expectation], timeout: 10) == .completed else {
                XCTFail("Checkpoint not hittable: \(element.identifier)")
                throw CheckpointError.notReady
            }
        }
    }

    @MainActor
    private func requireEnabled(_ element: XCUIElement) throws {
        try require(element)
        let predicate = NSPredicate(format: "enabled == true")
        let result = XCTWaiter.wait(
            for: [XCTNSPredicateExpectation(predicate: predicate, object: element)],
            timeout: 10
        )
        guard result == .completed else {
            XCTFail("Control did not become enabled: \(element.identifier)")
            throw CheckpointError.notReady
        }
    }

    @MainActor
    private func tap(_ element: XCUIElement) throws {
        try requireEnabled(element)
        try require(element, visible: true)
        element.tap()
    }

    @MainActor
    private func capture(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(data: app.screenshot().pngRepresentation, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private enum CheckpointError: Error {
        case notReady
    }
}

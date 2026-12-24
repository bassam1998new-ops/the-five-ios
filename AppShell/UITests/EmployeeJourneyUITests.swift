import UIKit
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
        XCTAssertFalse(signIn.isEnabled, "Empty sign-in must remain disabled")
        try capture(app, name: "employee-\(language)-01-signin")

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
        if language == "en" {
            try capture(app, name: "employee-en-02-mfa")
        }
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
        try capture(app, name: "employee-\(language)-03-home")

        let leave = arabic ? "الإجازات" : "Leave"
        try tap(app.tabBars.buttons[leave])
        let row = app.buttons["employee-leave-row"].firstMatch
        try require(row, visible: true)
        XCTAssertTrue(row.label.contains("Sample annual leave A"))
        try require(app.staticTexts[arabic ? "رصيد الإجازات غير متاح" : "Leave balance unavailable"])
        try require(app.staticTexts["employee-leave-limited"])
        try verifySearchPrompt(app, arabic: arabic)
        try capture(app, name: "employee-\(language)-04-leave")
        try tap(row)
        try require(app.staticTexts["Sample note A"], visible: true)
        try require(app.staticTexts[arabic ? "أيام العمل غير متاحة" : "Workdays unavailable"])
        for title in arabic ? ["موافقة", "رفض", "طلب إجازة"] : ["Approve", "Reject", "Request leave"] {
            XCTAssertFalse(app.buttons[title].exists)
        }
        try verifyCompactDetail(app, arabic: arabic)
        try capture(app, name: "employee-\(language)-05-detail")
        try tap(app.buttons["employee-leave-close"])
        try require(row, visible: true)
        // A real scene transition must discard the protected route before foreground admission.
        XCUIDevice.shared.press(.home)
        app.activate()
        try require(app.staticTexts["Sample employee A"], visible: true)
        XCTAssertFalse(app.staticTexts["Sample note A"].exists)
        try tap(app.tabBars.buttons[leave])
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
        try verifySearchPrompt(app, arabic: !arabic)
        if !arabic {
            try capture(app, name: "employee-en-to-ar-06-language-switch")
        }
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
        XCTAssertFalse(app.buttons["auth-sign-in"].isEnabled, "Sign-out must return to an empty sign-in form")
        XCTAssertFalse(app.staticTexts["Sample employee A"].exists)
        XCTAssertFalse(app.tabBars.buttons[leave].exists)
        if arabic {
            try capture(app, name: "employee-ar-06-post-signout")
        }

        try authenticate(app, employee: "b")
        try require(app.staticTexts["Sample employee B"], visible: true)
        XCTAssertFalse(app.staticTexts["Sample employee A"].exists)
        XCTAssertFalse(app.tabBars.buttons[leave].exists)
        XCTAssertFalse(app.buttons["employee-leave-row"].exists)
        XCTAssertFalse(app.staticTexts["Sample note A"].exists)
        XCTAssertFalse(app.buttons["five-product-switcher"].exists && app.buttons["five-product-switcher"].isEnabled)
        if language == "ar" {
            try capture(app, name: "employee-ar-07-second-account")
        }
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
    private func capture(_ app: XCUIApplication, name: String) throws {
        try NativeJourneyCapture.capture(self, app: app, name: name)
    }

    private enum CheckpointError: Error {
        case notReady
    }
}

private extension EmployeeJourneyUITests {
    @MainActor
    func verifySearchPrompt(_ app: XCUIApplication, arabic: Bool) throws {
        let field = app.textFields["employee-leave-search"]
        try require(field, visible: true)
        XCTAssertEqual(field.label, arabic ? "بحث" : "Search")
        // Native screenshot evidence checks the actual prompt's contrast and physical alignment.
    }

    @MainActor
    func verifyCompactDetail(_ app: XCUIApplication, arabic: Bool) throws {
        let close = app.buttons["employee-leave-close"]
        try require(close, visible: true)
        // The content is measured after the native sheet first appears; allow the detent to settle.
        let deadline = Date().addingTimeInterval(8)
        while app.frame.maxY - close.frame.maxY > 100, Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        XCTAssertLessThanOrEqual(
            app.frame.maxY - close.frame.maxY,
            100,
            "Short sample detail should fit rather than leave an empty half-sheet"
        )

        // Use short localized labels rather than the English sample data to measure the leading edge.
        for title in arabic ? ["أيام العمل", "ملاحظة"] : ["Workdays", "Note"] {
            let label = app.staticTexts[title]
            try require(label, visible: true)
            let leadingDistance = arabic
                ? label.frame.midX - close.frame.midX : close.frame.midX - label.frame.midX
            XCTAssertGreaterThan(leadingDistance, 20, "Detail content must follow the selected language direction")
        }
    }
}

/// The same actual foreground/blank-frame check is required for each native journey.
enum NativeJourneyCapture {
    @MainActor
    static func capture(_ testCase: XCTestCase, app: XCUIApplication, name: String) throws {
        guard app.state == .runningForeground else {
            XCTFail("Screenshot app is not in the foreground: \(name)")
            throw CaptureError.notReady
        }
        let screenshot = app.screenshot()
        guard hasContent(screenshot) else {
            XCTFail("Blank or uniform native screenshot: \(name)")
            throw CaptureError.notReady
        }
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        testCase.add(attachment)
    }

    /// Inspect a small central content sample without altering the actual native PNG.
    @MainActor
    private static func hasContent(_ screenshot: XCUIScreenshot) -> Bool {
        guard let source = screenshot.image.cgImage else { return false }
        let width = 48
        let height = 96
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drew = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(
                data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(source, in: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
            return true
        }
        guard drew else { return false }
        var bins = [Int](repeating: 0, count: 16)
        for row in 13 ..< 85 {
            for column in 3 ..< 45 {
                let offset = (row * width + column) * 4
                let shade = (Int(pixels[offset]) + Int(pixels[offset + 1]) + Int(pixels[offset + 2])) / 3
                bins[shade / 16] += 1
            }
        }
        let count = bins.reduce(0, +)
        return bins.filter { $0 > 0 }.count >= 3 && count - (bins.max() ?? count) >= 35
    }

    private enum CaptureError: Error {
        case notReady
    }
}

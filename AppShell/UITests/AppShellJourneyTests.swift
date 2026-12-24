import UIKit
import XCTest

final class AppShellJourneyTests: XCTestCase {
    private var diagnosticApp: XCUIApplication?
    private var diagnosticName = ""
    private var diagnosticRecorded = false

    @MainActor
    func testEnglishAuthControls() throws {
        try runAuthControls(arabic: false)
    }

    @MainActor
    func testArabicAuthControls() throws {
        try runAuthControls(arabic: true)
    }

    @MainActor
    func testEnglishJourney() throws {
        try runJourney(arabic: false)
    }

    @MainActor
    func testArabicJourney() throws {
        try runJourney(arabic: true)
    }

    @MainActor
    private func launch(arabic: Bool, purpose: String) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        let language = arabic ? "ar" : "en"
        diagnosticName = "journey-diagnostic-\(language)-\(purpose)"
        diagnosticRecorded = false
        diagnosticApp = app
        app.launchArguments = [
            "--component-group", "journey",
            "--component-scenario", "signedOut",
            "--locale", language, "--appearance", "light",
            "-AppleLanguages", "(\(language))", "-AppleLocale", arabic ? "ar_SA" : "en_US",
        ]
        app.launch()
        return app
    }

    @MainActor
    private func runAuthControls(arabic: Bool) throws {
        let app = launch(arabic: arabic, purpose: "auth")
        try authenticate(app, arabic: arabic)
    }

    @MainActor
    private func runJourney(arabic: Bool) throws {
        let app = launch(arabic: arabic, purpose: "flow")
        // This independent interaction test uses only the visible local demo actions.
        // It must not hide a native keyboard, password or paste failure in the auth-control test.
        try authenticateUsingVisibleDemo(app, arabic: arabic)
        try openExistingRequest(app, arabic: arabic)
        try editDraft(app, arabic: arabic)
        try reviewAndSave(app, arabic: arabic)
        try followDinaShortcut(app, arabic: arabic)
    }
}

private extension AppShellJourneyTests {
    @MainActor
    func authenticate(_ app: XCUIApplication, arabic: Bool) throws {
        let email = app.textFields["auth-review-email"]
        let password = app.secureTextFields["auth-review-password"]
        let signIn = app.buttons["auth-review-sign-in"]
        let signInTitle = app.staticTexts[arabic ? "تسجيل الدخول" : "Sign in"]
        try checkpoint("01-sign-in", in: app, marker: signInTitle, control: email, arabic: arabic)

        try tap(email, in: app)
        try require(app.keyboards.firstMatch.waitForExistence(timeout: 12), "Sign-in keyboard did not appear")
        let fixtureEmail = ["employee", "example.invalid"].joined(separator: "@")
        email.typeText(fixtureEmail)
        try waitForValue(email, value: fixtureEmail)
        try tap(password, in: app)
        let fixturePassword = String(repeating: "x", count: 8)
        password.typeText(fixturePassword)

        let reveal = app.buttons["auth-review-password-visibility"]
        try tap(reveal, in: app)
        try waitForValue(app.textFields["auth-review-password"], value: fixturePassword)
        try tap(reveal, in: app)
        try visible(password, in: app)
        try waitEnabled(signIn)
        let keyboard = app.keyboards.firstMatch
        if signIn.isHittable, !keyboard.exists || !signIn.frame.intersects(keyboard.frame) {
            signIn.tap()
        } else {
            try tap(password, in: app)
            try require(keyboard.waitForExistence(timeout: 12), "Password keyboard did not appear")
            // The native password Go key is also supported when the CTA is under the keyboard.
            password.typeText("\n")
        }

        let verifyTitle = app.staticTexts[arabic ? "تأكيد الهوية" : "Verify your identity"]
        let code = app.textFields["auth-review-code"]
        let verify = app.buttons["auth-review-verify"]
        try visible(verifyTitle, in: app)
        try visible(code, in: app)
        try require(app.keyboards.firstMatch.waitForExistence(timeout: 15), "OTP keyboard did not appear")
        // The disposable simulator's system clipboard holds a verified mixed-decimal
        // fixture, seeded by simctl before testing; no review-state or app injection.
        try tap(app.buttons["auth-review-code-paste"], in: app)
        try waitEnabled(verify)
        let value = code.value as? String ?? ""
        let isMasked = value.count == 6 && value.allSatisfy { "•●*".contains($0) }
        try require(value == "246810" || isMasked, "Unexpected code AX value after native PasteButton: \(value)")
        try checkpoint("02-otp-pasted", in: app, marker: verifyTitle, control: code, arabic: arabic)
        try tap(verify, in: app)
        // Completion accepts only the exact normalized code (not just any six digits).
        try visible(element("journey-home", in: app), in: app)
    }

    @MainActor
    func authenticateUsingVisibleDemo(_ app: XCUIApplication, arabic: Bool) throws {
        let demo = app.buttons["auth-review-fill-fixture"]
        let signIn = app.buttons["auth-review-sign-in"]
        try tap(demo, in: app)
        try waitEnabled(signIn)
        try tap(signIn, in: app)
        try visible(app.staticTexts[arabic ? "تأكيد الهوية" : "Verify your identity"], in: app)
        // The local fixture is accessible to an actual reviewer; no hidden launch state or session injection.
        try tap(demo, in: app)
        let verify = app.buttons["auth-review-verify"]
        try waitEnabled(verify)
        try tap(verify, in: app)
        try visible(element("journey-home", in: app), in: app)
    }

    @MainActor
    func openExistingRequest(_ app: XCUIApplication, arabic: Bool) throws {
        let home = element("journey-home", in: app)
        let homeLeave = element("journey-home-leave", in: app)
        try checkpoint("03-home", in: app, marker: home, control: homeLeave, arabic: arabic)
        try visible(element("journey-product-switcher", in: app), in: app)
        try tap(homeLeave, in: app)

        let list = element("journey-leave", in: app)
        let row = element("journey-leave-row-1", in: app)
        try checkpoint("04-leave-list", in: app, marker: list, control: row, arabic: arabic)
        try tap(element("journey-leave-filter", in: app), in: app)
        try tapMenuItem(arabic ? "قيد الانتظار" : "Pending", in: app)
        let count = element("journey-leave-count", in: app)
        try waitForLabel(count, containing: arabic ? "1 من 1" : "1 of 1")
        try tap(row, in: app)

        let detail = element("journey-detail", in: app)
        let back = app.navigationBars.buttons.firstMatch
        try checkpoint("05-existing-detail", in: app, marker: detail, control: back, arabic: arabic)
        try tap(back, in: app)
        try visible(list, in: app)
        try waitForLabel(count, containing: arabic ? "1 من 1" : "1 of 1")
        try tap(element("journey-leave-clear", in: app), in: app)
        try waitForLabel(count, containing: arabic ? "3 من 6" : "3 of 6")
    }

    @MainActor
    func editDraft(_ app: XCUIApplication, arabic: Bool) throws {
        let requestAction = element("journey-leave-request", in: app)
        try tap(requestAction, in: app)
        let request = element("journey-request", in: app)
        let type = element("journey-request-type", in: app)
        try visible(request, in: app)
        try tap(type, in: app)
        let option = element("five.forms.option.sample-annual", in: app)
        if option.waitForExistence(timeout: 3), option.isHittable {
            option.tap()
        } else {
            try tapMenuItem(arabic ? "إجازة سنوية" : "Annual leave", in: app)
        }
        try waitForValue(type, value: arabic ? "إجازة سنوية" : "Annual leave")

        let start = element("journey-request-start", in: app)
        try visible(start, in: app)
        let startValue = start.value as? String ?? ""
        try require(!startValue.isEmpty, "Start date is missing")
        try tap(start, in: app)
        let picker = element("journey-date-picker", in: app)
        let cancelDate = element("journey-date-cancel", in: app)
        try checkpoint("06-date-editor", in: app, marker: picker, control: cancelDate, arabic: arabic)
        try tap(cancelDate, in: app)
        try waitForValue(start, value: startValue)

        let note = element("journey-request-note", in: app)
        try tap(note, in: app)
        note.typeText("Sample journey note")
        try waitForValue(note, value: "Sample journey note")
        try checkpoint("07-request-draft", in: app, marker: request, control: note, arabic: arabic)
    }

    @MainActor
    func reviewAndSave(_ app: XCUIApplication, arabic: Bool) throws {
        let request = element("journey-request", in: app)
        let note = element("journey-request-note", in: app)
        let reviewAction = element("journey-request-review", in: app)
        try tap(reviewAction, in: app)
        let review = element("journey-review", in: app)
        let edit = element("journey-review-edit", in: app)
        let submit = element("journey-review-submit", in: app)
        try checkpoint("08-review", in: app, marker: review, control: submit, arabic: arabic)
        try tap(edit, in: app)
        try visible(request, in: app)
        try waitForValue(note, value: "Sample journey note")
        try tap(element("journey-request-cancel", in: app), in: app)
        try visible(element("journey-leave", in: app), in: app)
        try waitForLabel(element("journey-leave-count", in: app), containing: arabic ? "3 من 6" : "3 of 6")

        try tap(element("journey-leave-request", in: app), in: app)
        try visible(request, in: app)
        try waitForValue(note, value: "Sample journey note")
        try waitForValue(
            element("journey-request-type", in: app),
            value: arabic ? "إجازة سنوية" : "Annual leave"
        )
        try tap(reviewAction, in: app)
        try visible(review, in: app)
        try tap(submit, in: app)
        try finishReceipt(app, arabic: arabic)
    }

    @MainActor
    func finishReceipt(_ app: XCUIApplication, arabic: Bool) throws {
        let receipt = element("journey-receipt", in: app)
        let done = element("journey-receipt-done", in: app)
        try checkpoint("09-local-receipt", in: app, marker: receipt, control: done, arabic: arabic)
        try tap(done, in: app)

        let list = element("journey-leave", in: app)
        let saved = element("journey-leave-row-1000", in: app)
        try visible(list, in: app)
        try waitForLabel(element("journey-leave-count", in: app), containing: arabic ? "3 من 7" : "3 of 7")
        try require(!element("journey-leave-row-1001", in: app).exists, "More than one local receipt was created")
        try checkpoint("10-return-list", in: app, marker: list, control: saved, arabic: arabic)
        try returnHome(app, arabic: arabic)
    }

    @MainActor
    func returnHome(_ app: XCUIApplication, arabic: Bool) throws {
        let title = arabic ? "الرئيسية" : "Home"
        let nav = app.navigationBars.firstMatch
        let named = nav.buttons.matching(
            NSPredicate(format: "label == %@ OR label == %@ OR label == %@", title, "Back", "رجوع")
        ).firstMatch
        if named.exists, named.isHittable {
            named.tap()
        } else {
            try tap(nav.buttons.firstMatch, in: app)
        }
        try visible(element("journey-home", in: app), in: app)
        try visible(element("journey-home-latest", in: app), in: app)
    }

    @MainActor
    func followDinaShortcut(_ app: XCUIApplication, arabic: Bool) throws {
        try tap(app.tabBars.buttons[arabic ? "دينا" : "Dina"], in: app)
        let prompt = element("journey-dina-prompt-leave", in: app)
        let draft = element("journey-dina-draft", in: app)
        let link = element("journey-dina-leave", in: app)
        try visible(prompt, in: app)
        try require(!link.exists, "A local route appeared before an explicit send")
        try tap(prompt, in: app)
        try waitForValue(draft, value: arabic ? "عرض إجازاتي" : "View my leave")
        try tap(element("journey-dina-send", in: app), in: app)
        try checkpoint("11-dina-local-reply", in: app, marker: link, control: draft, arabic: arabic)
        try tap(link, in: app)
        try visible(element("journey-leave", in: app), in: app)
        try visible(element("journey-leave-row-1000", in: app), in: app)
    }
}

private extension AppShellJourneyTests {
    @MainActor
    func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @MainActor
    func tapMenuItem(_ label: String, in app: XCUIApplication) throws {
        let item = app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
        if item.waitForExistence(timeout: 4), item.isHittable {
            item.tap()
        } else {
            let alternative = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label))
                .firstMatch
            try tap(alternative, in: app)
        }
    }

    @MainActor
    func tap(_ item: XCUIElement, in app: XCUIApplication) throws {
        try require(item.waitForExistence(timeout: 20), "Missing tap target: \(item.identifier)")
        let keyboard = app.keyboards.firstMatch
        for _ in 0 ..< 2 {
            let occluded = keyboard.exists && item.frame.intersects(keyboard.frame)
            if item.isHittable, !occluded {
                break
            }
            // Scroll the actual container rather than swiping across the software keyboard.
            let scroll = app.scrollViews.firstMatch
            if scroll.exists, scroll.isHittable {
                scroll.swipeUp()
            } else {
                app.swipeUp()
            }
        }
        try wait(item, predicate: NSPredicate(format: "exists == true AND hittable == true AND enabled == true"))
        item.tap()
    }

    @MainActor
    func waitEnabled(_ item: XCUIElement) throws {
        try wait(item, predicate: NSPredicate(format: "exists == true AND enabled == true"))
    }

    @MainActor
    func waitForValue(_ item: XCUIElement, value: String) throws {
        try wait(item, predicate: NSPredicate(format: "exists == true AND value == %@", value))
    }

    @MainActor
    func waitForLabel(_ item: XCUIElement, containing expected: String) throws {
        try wait(item, predicate: NSPredicate(format: "exists == true AND label CONTAINS %@", expected))
    }

    @MainActor
    func wait(_ item: XCUIElement, predicate: NSPredicate) throws {
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: item)
        if XCTWaiter.wait(for: [expectation], timeout: 20) != .completed {
            let state = AppShellJourneyEvidence.elementState(item)
            try require(false, "Readiness failed for \(item.identifier): \(predicate.predicateFormat); \(state)")
        }
    }

    @MainActor
    func visible(_ item: XCUIElement, in app: XCUIApplication) throws {
        try require(item.waitForExistence(timeout: 20), "Screen marker missing: \(item.identifier)")
        try require(app.state == .runningForeground, "App is not foreground")
        let frame = item.frame.intersection(app.frame)
        try require(!frame.isNull && frame.width > 1 && frame.height > 1, "Screen marker is not visible")
    }

    @MainActor
    func checkpoint(
        _ step: String,
        in app: XCUIApplication,
        marker: XCUIElement,
        control: XCUIElement,
        arabic: Bool
    ) throws {
        try visible(marker, in: app)
        try visible(control, in: app)
        let screenshot = app.screenshot()
        let name = "journey-\(arabic ? "ar" : "en")-light-\(step)"
        try require(AppShellJourneyEvidence.hasContent(screenshot), "Blank or uniform native capture: \(name)")
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func require(_ condition: Bool, _ message: String) throws {
        guard condition else {
            // This app instance is confined to synthetic preview data. Never export a general
            // test result bundle or diagnostics for a real session.
            if !diagnosticRecorded, let app = diagnosticApp, app.state == .runningForeground {
                diagnosticRecorded = true
                let screenshot = XCTAttachment(screenshot: app.screenshot())
                screenshot.name = "\(diagnosticName)-screen"
                screenshot.lifetime = .keepAlways
                add(screenshot)
                let hierarchy = String(app.debugDescription.prefix(6000))
                let description = XCTAttachment(string: message + "\n" + hierarchy)
                description.name = "\(diagnosticName)-hierarchy"
                description.lifetime = .keepAlways
                add(description)
            }
            XCTFail(message)
            throw NSError(domain: "SyntheticJourneyEvidence", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
        }
    }
}

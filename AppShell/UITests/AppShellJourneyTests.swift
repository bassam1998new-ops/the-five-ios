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
    func testEnglishPasteControls() throws {
        try runPasteControls(arabic: false)
    }

    @MainActor
    func testArabicPasteControls() throws {
        try runPasteControls(arabic: true)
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
    private func launch(
        arabic: Bool,
        purpose: String,
        group: String = "journey",
        scenario: String = "signedOut"
    ) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        let language = arabic ? "ar" : "en"
        diagnosticName = "journey-diagnostic-\(language)-\(purpose)"
        diagnosticRecorded = false
        diagnosticApp = app
        app.launchArguments = [
            "--component-group", group,
            "--component-scenario", scenario,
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
    private func runPasteControls(arabic: Bool) throws {
        let app = launch(arabic: arabic, purpose: "paste", group: "auth", scenario: "verification")
        try authenticatePaste(app, arabic: arabic)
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
        // Capture a single real launcher frame only after a completed flow.
        // This is optional visual evidence, separate from the behavior verdict.
        if arabic {
            captureLauncherIconIfVisible()
        }
    }
}

private extension AppShellJourneyTests {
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

        try enterDraftNote(app, arabic: arabic)
    }

    @MainActor
    func enterDraftNote(_ app: XCUIApplication, arabic: Bool) throws {
        let request = element("journey-request", in: app)
        let note = element("journey-request-note", in: app)
        let parts = journeyNoteParts(arabic: arabic)
        try tap(note, in: app)
        try require(app.keyboards.firstMatch.waitForExistence(timeout: 15), "Note keyboard did not appear")
        try require(note.label == (arabic ? "ملاحظة (اختيارية)" : "Note (optional)"), "Note label unavailable")
        note.typeText(parts[0])
        try waitForValue(note, value: parts[0])
        try keyboardClear(note, in: app, minimumHeight: 2)
        // Preserve multiline content in the real editor and expose its focused frame before review.
        note.typeText("\n" + parts[1])
        try waitForValue(note, value: parts.joined(separator: "\n"))
        try keyboardClear(note, in: app, minimumHeight: 2)
        let review = app.buttons.matching(identifier: "journey-request-review")
        try require(review.count == 1, "Expected one accessible Review action while editing")
        try waitEnabled(review.firstMatch)
        try checkpoint("07-request-draft", in: app, marker: request, control: note, arabic: arabic)
    }

    func journeyNoteParts(arabic: Bool) -> [String] {
        arabic ? ["ملاحظة تجريبية", "السطر الثاني"] : ["Sample journey note", "Second line"]
    }

    @MainActor
    func reviewAndSave(_ app: XCUIApplication, arabic: Bool) throws {
        let request = element("journey-request", in: app)
        let note = element("journey-request-note", in: app)
        let reviewAction = element("journey-request-review", in: app)
        try tap(reviewAction, in: app)
        try wait(app.keyboards.firstMatch, predicate: NSPredicate(format: "exists == false"))
        let review = element("journey-review", in: app)
        let edit = element("journey-review-edit", in: app)
        let submit = element("journey-review-submit", in: app)
        try checkpoint("08-review", in: app, marker: review, control: submit, arabic: arabic)
        try tap(edit, in: app)
        try visible(request, in: app)
        try waitForValue(note, value: journeyNoteParts(arabic: arabic).joined(separator: "\n"))
        try tap(element("journey-request-cancel", in: app), in: app)
        try visible(element("journey-leave", in: app), in: app)
        try waitForLabel(element("journey-leave-count", in: app), containing: arabic ? "3 من 6" : "3 of 6")

        try tap(element("journey-leave-request", in: app), in: app)
        try visible(request, in: app)
        try waitForValue(note, value: journeyNoteParts(arabic: arabic).joined(separator: "\n"))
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
        let send = element("journey-dina-send", in: app)
        try keyboardClear(draft, in: app, minimumHeight: 44)
        try keyboardClear(send, in: app, minimumHeight: 44)
        try tap(send, in: app)
        // The actual TextEditor must remain usable when the focused draft clears.
        // A 1pt native input or a screenshot with the composer under the keyboard is a failure.
        try visible(link, in: app)
        try keyboardClear(draft, in: app, minimumHeight: 44)
        try keyboardClear(send, in: app, minimumHeight: 44)
        try keyboardClear(link, in: app, minimumHeight: 44)
        try require(!send.isEnabled, "Empty focused composer still enables another send")
        try checkpoint("11-dina-local-reply", in: app, marker: link, control: draft, arabic: arabic)
        try tap(link, in: app)
        try visible(element("journey-leave", in: app), in: app)
        try visible(element("journey-leave-row-1000", in: app), in: app)
    }
}

extension AppShellJourneyTests {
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

import UIKit
import XCTest

/// Strict native authentication and clipboard controls. No demo-fill actions.
extension AppShellJourneyTests {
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
        try selectLatinPasswordKeyboard(in: app)
        let fixturePassword = String(repeating: "x", count: 8)
        password.typeText(fixturePassword)
        try checkConcealedPassword(password, signIn: signIn, fixture: fixturePassword)

        let reveal = app.buttons["auth-review-password-visibility"]
        try tap(reveal, in: app)
        try waitEnabled(signIn)
        try waitForValue(app.textFields["auth-review-password"], value: fixturePassword)
        try tap(reveal, in: app)
        try visible(password, in: app)
        try checkConcealedPassword(password, signIn: signIn, fixture: fixturePassword)
        try submitTypedSignIn(app, password: password, signIn: signIn)

        let verifyTitle = app.staticTexts[arabic ? "تأكيد الهوية" : "Verify your identity"]
        let code = app.textFields["auth-review-code"]
        let verify = app.buttons["auth-review-verify"]
        try visible(verifyTitle, in: app)
        try visible(code, in: app)
        try typeCodeOnNumberPad(in: app)
        try checkCodeInput(code, verify: verify)
        try checkpoint("02-otp-typed", in: app, marker: verifyTitle, control: code, arabic: arabic)
        try tap(verify, in: app)
        // The fixture accepts only the exact normalized code, not any six digits.
        try visible(element("journey-home", in: app), in: app)
    }

    @MainActor
    func authenticatePaste(_ app: XCUIApplication, arabic: Bool) throws {
        let verifyTitle = app.staticTexts[arabic ? "تأكيد الهوية" : "Verify your identity"]
        let code = app.textFields["auth-review-code"]
        let verify = app.buttons["auth-review-verify"]
        try visible(verifyTitle, in: app)
        try tap(code, in: app)
        try require(app.keyboards.firstMatch.waitForExistence(timeout: 15), "OTP keyboard did not appear")
        // Only run this strict test after the disposable simulator's clipboard
        // round trip is independently verified by the runner.
        try tap(app.buttons["auth-review-code-paste"], in: app)
        try checkCodeInput(code, verify: verify)
        try tap(verify, in: app)
        let receipt = app.staticTexts[arabic
            ? "اكتملت المعاينة. لم يتم تسجيل الدخول."
            : "Preview complete. No account was signed in."]
        try visible(receipt, in: app)
    }
}

private extension AppShellJourneyTests {
    @MainActor
    func checkConcealedPassword(_ password: XCUIElement, signIn: XCUIElement, fixture: String) throws {
        let enabled = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND enabled == true"),
            object: signIn
        )
        let accepted = XCTWaiter.wait(for: [enabled], timeout: 15) == .completed
        let value = password.value as? String ?? ""
        let masked = !value.isEmpty && value.allSatisfy { "•●*".contains($0) }
        // Do not report the raw password. Distinguish keyboard entry/binding
        // failure before reveal from an actual loss during reveal.
        try require(
            accepted,
            "Concealed entry did not enable sign-in. Masked length: \(masked ? value.count : 0)."
        )
        if masked {
            try require(value.count == fixture.count, "Concealed input mask count differs from typed fixture.")
        }
        try require(value != fixture, "Secure field exposed the synthetic password before reveal.")
    }

    @MainActor
    func submitTypedSignIn(_ app: XCUIApplication, password: XCUIElement, signIn: XCUIElement) throws {
        let keyboard = app.keyboards.firstMatch
        if signIn.isHittable, !keyboard.exists || !signIn.frame.intersects(keyboard.frame) {
            signIn.tap()
        } else {
            try tap(password, in: app)
            try require(keyboard.waitForExistence(timeout: 12), "Password keyboard did not appear")
            // Native Go is a legitimate alternative when the CTA is under the keyboard.
            password.typeText("\n")
        }
    }

    @MainActor
    func selectLatinPasswordKeyboard(in app: XCUIApplication) throws {
        let keyboard = app.keyboards.firstMatch
        try require(keyboard.waitForExistence(timeout: 12), "Password keyboard did not appear")
        let latin = keyboard.keys.matching(NSPredicate(format: "label ==[c] %@", "x")).firstMatch
        for _ in 0 ..< 3 {
            if latin.exists, latin.isHittable {
                return
            }
            let globe = app.buttons.matching(NSPredicate(
                format: "identifier == %@ OR label == %@ OR label == %@",
                "Next keyboard", "Next keyboard", "لوحة المفاتيح التالية"
            )).firstMatch
            if globe.exists, globe.isHittable {
                globe.tap()
            } else if app.keys["Next keyboard"].exists, app.keys["Next keyboard"].isHittable {
                app.keys["Next keyboard"].tap()
            } else if observedArabicKeyboard(in: app, keyboard: keyboard) {
                // This exact iPhone 17 Pro Arabic software keyboard exposed its
                // globe at this location in the failed native diagnostic.
                // Only use the observed layout, never guess on another device.
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.105, dy: 0.952)).tap()
            } else {
                try require(false, "No accessible next-keyboard control for the active password keyboard.")
            }
            if latin.waitForExistence(timeout: 4), latin.isHittable {
                return
            }
        }
        try require(false, "Latin keyboard could not be selected through the native keyboard switch.")
    }

    @MainActor
    func observedArabicKeyboard(in app: XCUIApplication, keyboard: XCUIElement) -> Bool {
        app.frame.width == 402 && app.frame.height == 874
            && keyboard.keys["ض"].exists && keyboard.keys["ص"].exists
    }

    @MainActor
    func typeCodeOnNumberPad(in app: XCUIApplication) throws {
        let keyboard = app.keyboards.firstMatch
        try require(keyboard.waitForExistence(timeout: 15), "OTP keyboard did not appear")
        // Tap actual localized number-pad keys rather than injecting text, so
        // the Arabic locale may enter Eastern digits through the real UI.
        for (western, eastern) in zip("246810", "٢٤٦٨١٠") {
            let westernKey = keyboard.keys[String(western)]
            let easternKey = keyboard.keys[String(eastern)]
            if westernKey.exists, westernKey.isHittable {
                westernKey.tap()
            } else {
                try tap(easternKey, in: app)
            }
        }
    }

    @MainActor
    func checkCodeInput(_ code: XCUIElement, verify: XCUIElement) throws {
        try waitEnabled(verify)
        let value = code.value as? String ?? ""
        let isMasked = value.count == 6 && value.allSatisfy { "•●*".contains($0) }
        try require(
            value == "246810" || isMasked,
            "Native code input did not expose the normalized synthetic digits or a six-character privacy mask."
        )
    }
}

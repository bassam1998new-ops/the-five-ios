import XCTest

/// Drives the real app against its in-process preview server.
@MainActor
struct AppJourney {
    static let everyFeature = [
        "home", "access_requests", "attendance", "attendance_team", "checkin", "payslip_pdf", "payroll",
        "payroll_calculate",
        "payroll_reopen", "correction_proof", "leave_team",
        "people",
        "documents",
        "dina",
        "hiring", "tasks", "calendar", "projects", "assets", "support", "release_notes", "search", "company",
        "finance", "reports", "report_charts", "audit", "billing", "uploads",
    ]

    let app = XCUIApplication()
    let test: XCTestCase
    let language: String

    init(
        _ test: XCTestCase, _ language: String, person: String? = nil, features: [String] = [], extra: [String] = []
    ) {
        self.test = test
        self.language = language
        app.launchArguments = [
            "--preview-server", "--locale", language, "-AppleLanguages", "(\(language))",
            "-AppleLocale", language == "ar" ? "ar_EG" : "en_GB",
        ] + extra
        if let person {
            app.launchArguments += ["--preview-person", person]
        }
        if !features.isEmpty {
            app.launchArguments += ["--preview-features", features.joined(separator: ",")]
        }
        app.launch()
    }

    func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    func button(_ id: String) -> XCUIElement {
        app.buttons.matching(identifier: id).firstMatch
    }

    func expect(_ target: XCUIElement, _ note: String = "", file: StaticString = #filePath, line: UInt = #line) {
        guard !target.waitForExistence(timeout: 15) else { return }
        // Only sample data is ever on screen here.
        XCTFail("Missing \(target) \(note)\nOn screen:\n\(app.debugDescription)", file: file, line: line)
    }

    func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let target = reach(id)
        expect(target, id, file: file, line: line)
        target.tap()
    }

    /// Scrolls down to a control. A list does not create the rows that are still below the screen.
    @discardableResult
    func reach(_ id: String) -> XCUIElement {
        var target = button(id).waitForExistence(timeout: 3) ? button(id) : element(id)
        var swipes = 0
        while !(target.exists && target.isHittable) || isUnderTabBar(target) || isUnderKeyboard(target), swipes < 8 {
            app.swipeUp(velocity: .slow)
            swipes += 1
            target = button(id).exists ? button(id) : element(id)
        }
        return target
    }

    /// A list runs on behind the tab bar. XCTest calls a row there hittable, but the bar takes the tap,
    /// and it also takes one that lands just above it.
    private func isUnderTabBar(_ target: XCUIElement) -> Bool {
        let bar = app.tabBars.firstMatch
        guard target.exists, bar.exists, bar.isHittable, target.frame.midY > bar.frame.minY - 20 else { return false }
        return !bar.buttons.matching(identifier: target.identifier).firstMatch.exists
    }

    /// XCTest also calls a button behind the keyboard hittable, but the keyboard takes the tap.
    private func isUnderKeyboard(_ target: XCUIElement) -> Bool {
        let keyboard = app.keyboards.firstMatch
        let suggestionsHeight: CGFloat = 44
        guard target.exists, keyboard.exists else { return false }
        return target.frame.midY > keyboard.frame.minY - suggestionsHeight
    }

    /// Apple Silicon exposed an empty native AX identifier for the selected Arabic Management Home tab.
    /// The product supplies the house symbol; no other tab, language or unselected state gets an alternate identity.
    func nativeTabIdentity(_ button: XCUIElement, management: Bool) -> String {
        let identifier = button.identifier
        let label = button.label
        if management, language == "ar", identifier.isEmpty, label == "الرئيسية", button.isSelected {
            return "house:\(label)"
        }
        return "\(identifier):\(label)"
    }

    struct NativeTabObservation {
        let element: XCUIElement
        let identity: String
    }

    /// A launch snapshot may expose the Arabic People label before its native symbol identity arrives.
    /// Only that exact incomplete collection may settle; all identities must still match before tapping.
    func nativeTabObservations(
        in bar: XCUIElement, expected: [String], management: Bool
    ) -> [NativeTabObservation] {
        var observations = readNativeTabObservations(in: bar, management: management)
        guard management, language == "ar", expected.contains("person.2:الأشخاص") else { return observations }
        let incomplete = expected.map { $0 == "person.2:الأشخاص" ? ":الأشخاص" : $0 }.sorted()
        guard observations.map(\.identity).sorted() == incomplete else { return observations }
        let initialFrame = bar.frame
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            RunLoop.current.run(until: min(deadline, Date().addingTimeInterval(0.25)))
            guard let currentBar = sameVisibleNativeTabBar(frame: initialFrame) else { return observations }
            observations = readNativeTabObservations(in: currentBar, management: management)
            if observations.map(\.identity).sorted() != incomplete { return observations }
        }
        return observations
    }

    private func readNativeTabObservations(in bar: XCUIElement, management: Bool) -> [NativeTabObservation] {
        bar.buttons.allElementsBoundByAccessibilityElement.map {
            NativeTabObservation(element: $0, identity: nativeTabIdentity($0, management: management))
        }
    }

    private func sameVisibleNativeTabBar(frame initialFrame: CGRect) -> XCUIElement? {
        let viewport = app.frame
        let bars = app.tabBars.allElementsBoundByAccessibilityElement.filter { element in
            let frame = element.frame
            return !frame.isEmpty && !frame.isNull && !frame.isInfinite && frame.intersects(viewport)
        }
        guard bars.count == 1, let bar = bars.first, bar.isHittable, bar.frame == initialFrame else { return nil }
        return bar
    }

    /// The last tab is the person's own page in the employee space.
    func openLastTab() {
        let bar = app.tabBars.firstMatch
        expect(bar)
        bar.buttons.element(boundBy: bar.buttons.count - 1).tap()
    }

    /// Taps a button in the dialog on top. It may share its name with the button that opened it.
    func confirm(_ label: String, file: StaticString = #filePath, line: UInt = #line) {
        let matches = app.buttons.matching(NSPredicate(format: "label == %@", label))
        let dialogs = [app.sheets.firstMatch, app.popovers.firstMatch, app.alerts.firstMatch]
        for dialog in dialogs where dialog.waitForExistence(timeout: 2) {
            let choice = dialog.buttons[label].firstMatch
            if choice.exists {
                choice.tap()
                return
            }
        }
        expect(matches.firstMatch, label, file: file, line: line)
        matches.element(boundBy: matches.count - 1).tap()
    }

    /// A page opens with its search field tucked away. Pulling the list down shows it.
    func search(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let field = app.searchFields.firstMatch
        if !field.waitForExistence(timeout: 3) {
            app.swipeDown(velocity: .slow)
        }
        expect(field, "search", file: file, line: line)
        field.tap()
        field.typeText(text)
    }

    func type(_ text: String, into id: String, file: StaticString = #filePath, line: UInt = #line) {
        let field = reach(id)
        expect(field, id, file: file, line: line)
        field.tap()
        field.typeText(text)
    }

    /// Shows the typed password and compares it, so a wrong keyboard is not mistaken for a wrong account.
    func typePassword(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        type(text, into: "auth-password", file: file, line: line)
        tap("auth-password-visibility", file: file, line: line)
        XCTAssertEqual(element("auth-password").value as? String, text, file: file, line: line)
    }

    /// Waits for the page to finish loading, and fails if it shows a problem instead of content.
    func settle(_ page: String, file: StaticString = #filePath, line: UInt = #line) {
        let loading = element("live-loading")
        let gone = test.expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: loading)
        // One look at the screen can use up the whole wait on a busy Mac, so the page itself has the last word.
        if XCTWaiter.wait(for: [gone], timeout: 15) != .completed {
            XCTAssertFalse(loading.exists, "\(page) never finished loading", file: file, line: line)
        }
        XCTAssertFalse(element("live-problem").exists, "\(page) shows a problem", file: file, line: line)
    }

    /// A picture can be on the page and still draw nothing, so its colours are counted.
    func expectPicture(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let picture = element(id)
        expect(picture, id, file: file, line: line)
        XCTAssertGreaterThan(colours(picture), 2, "\(id) is blank", file: file, line: line)
    }

    /// The tab bar changes look with an animation, so it is given time to become dark, and fails if it never does.
    func expectDarkTabBar(file: StaticString = #filePath, line: UInt = #line) {
        let bar = app.tabBars.firstMatch
        expect(bar, file: file, line: line)
        let deadline = Date().addingTimeInterval(15)
        while brightness(bar) > 90, Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
        XCTAssertLessThanOrEqual(brightness(bar), 90, "The tab bar is not dark", file: file, line: line)
    }

    /// The average of the red, green and blue values, from 0 (black) to 255 (white).
    private func brightness(_ picture: XCUIElement) -> Int {
        let values = pixels(picture)
        guard !values.isEmpty else { return 255 }
        let total = values.reduce(0) { $0 + Int($1 & 0xFF) + Int($1 >> 8 & 0xFF) + Int($1 >> 16 & 0xFF) }
        return total / (values.count * 3)
    }

    private func colours(_ picture: XCUIElement) -> Int {
        Set(pixels(picture)).count
    }

    private func pixels(_ picture: XCUIElement) -> [UInt32] {
        let side = 16
        var pixels = [UInt32](repeating: 0, count: side * side)
        guard let image = picture.screenshot().image.cgImage,
              let context = CGContext(
                  data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              )
        else { return [] }
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        return pixels
    }

    /// Names listed in scripts/app_checkpoints/ are delivered for review.
    func capture(_ name: String) {
        let shot = app.screenshot().pngRepresentation
        let attachment = XCTAttachment(data: shot, uniformTypeIdentifier: "public.png")
        attachment.name = "app-\(language)-\(name)"
        attachment.lifetime = .keepAlways
        test.add(attachment)
    }
}

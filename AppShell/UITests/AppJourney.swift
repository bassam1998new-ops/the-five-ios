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

    struct NativeTabTarget {
        let bar: XCUIElement
        let button: XCUIElement
    }

    private struct NativeTabBar {
        let element: XCUIElement
        let frame: CGRect
    }

    /// Only incomplete symbol observations on the exact expected localized labels may settle.
    /// Missing symbols are never accepted as proof (apart from the known selected AR Home case above).
    func nativeTabTarget(
        symbol: String, label: String, expected: [String], management: Bool
    ) -> NativeTabTarget? {
        guard app.tabBars.firstMatch.waitForExistence(timeout: 15) else {
            XCTFail("Missing native tab bar")
            return nil
        }
        let deadline = Date().addingTimeInterval(15)
        var initialFrame: CGRect?
        var last: [String] = []
        repeat {
            let observedBar = sameVisibleNativeTabBar(frame: initialFrame)
            if let bar = observedBar, let identities = readNativeTabIdentities(in: bar, management: management) {
                last = identities
                guard maySettleNativeIdentities(identities, expected: expected) else { break }
                initialFrame = bar.frame
                if identities == expected, let current = sameVisibleNativeTabBar(frame: bar.frame) {
                    let candidate = exactNativeTabButton(
                        symbol: symbol, label: label, in: current, management: management
                    )
                    if let button = candidate {
                        return NativeTabTarget(bar: current.element, button: button)
                    }
                }
            }
            if Date() >= deadline { break }
            RunLoop.current.run(until: min(deadline, Date().addingTimeInterval(0.25)))
        } while true
        XCTFail("Expected exact native tab identities \(expected), got \(last); target \(symbol):\(label)")
        return nil
    }

    private func maySettleNativeIdentities(_ actual: [String], expected: [String]) -> Bool {
        let labels = expected.map { String($0.drop(while: { $0 != ":" })) }.sorted()
        let actualLabels = actual.map { String($0.drop(while: { $0 != ":" })) }.sorted()
        return actualLabels == labels && actual.allSatisfy { expected.contains($0) || labels.contains($0) }
    }

    private func readNativeTabIdentities(in bar: NativeTabBar, management: Bool) -> [String]? {
        guard bar.element.exists else { return nil }
        let query = bar.element.buttons
        let buttons = query.allElementsBoundByIndex
        var identities: [String] = []
        for button in buttons {
            guard button.exists else { return nil }
            identities.append(nativeTabIdentity(button, management: management))
        }
        return query.count == buttons.count ? identities.sorted() : nil
    }

    private func exactNativeTabButton(
        symbol: String, label: String, in bar: NativeTabBar, management: Bool
    ) -> XCUIElement? {
        // Bind the actual target by its unique localized label, then recheck its exact native symbol.
        // Do not tap an index from an older accessibility snapshot.
        let query = bar.element.buttons.matching(NSPredicate(format: "label == %@", label))
        guard query.count == 1 else { return nil }
        let button = query.element
        guard button.exists, nativeTabIdentity(button, management: management) == "\(symbol):\(label)",
              button.isHittable, button.frame.intersects(bar.frame)
        else { return nil }
        return button
    }

    private func sameVisibleNativeTabBar(frame initialFrame: CGRect?) -> NativeTabBar? {
        // Reevaluate live queries, not accessibility-element identity bindings from the prior snapshot.
        let viewport = app.frame
        let bars = app.tabBars.allElementsBoundByIndex.compactMap { element -> NativeTabBar? in
            guard element.exists else { return nil }
            let frame = element.frame
            guard !frame.isEmpty, !frame.isNull, !frame.isInfinite, frame.intersects(viewport)
            else { return nil }
            return NativeTabBar(element: element, frame: frame)
        }
        guard bars.count == 1, let bar = bars.first, bar.element.exists, bar.element.isHittable,
              initialFrame == nil || bar.frame == initialFrame
        else { return nil }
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

extension AppJourney {
    /// Home lays out the requests button before the asynchronous list and dashboard settle.
    /// Do not query hittability on the transient invalid frame or use an unbound fallback element.
    @MainActor
    static func openLoadedManagementRequests(_ journey: AppJourney) -> Bool {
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
    private static func confirmLoadedManagementRequests(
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
    private static func loadedManagementViewport(_ journey: AppJourney, requireCount: Bool) -> CGRect? {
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

    private static func usable(_ frame: CGRect) -> Bool {
        !frame.isNull && !frame.isInfinite && !frame.isEmpty &&
            frame.minX.isFinite && frame.minY.isFinite && frame.maxX.isFinite && frame.maxY.isFinite
    }
}

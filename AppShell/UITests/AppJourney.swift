import XCTest

/// Drives the real app against its in-process preview server.
@MainActor
struct AppJourney {
    static let everyFeature = [
        "home", "access_requests", "attendance", "checkin", "payslip_pdf", "payroll", "people", "documents", "dina",
        "hiring", "tasks", "calendar", "projects", "assets", "support", "release_notes", "search", "company",
        "finance", "reports", "audit", "billing", "uploads",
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
        XCTAssertTrue(target.waitForExistence(timeout: 15), "Missing \(target) \(note)", file: file, line: line)
    }

    func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let target = button(id).waitForExistence(timeout: 10) ? button(id) : element(id)
        expect(target, id, file: file, line: line)
        var swipes = 0
        while !target.isHittable, swipes < 6 {
            app.swipeUp(velocity: .slow)
            swipes += 1
        }
        target.tap()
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

    func type(_ text: String, into id: String, file: StaticString = #filePath, line: UInt = #line) {
        let field = element(id)
        expect(field, id, file: file, line: line)
        field.tap()
        field.typeText(text)
    }

    /// Waits for the page to finish loading, and fails if it shows a problem instead of content.
    func settle(_ page: String, file: StaticString = #filePath, line: UInt = #line) {
        let loading = element("live-loading")
        let gone = test.expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: loading)
        XCTAssertEqual(
            XCTWaiter.wait(for: [gone], timeout: 15), .completed, "\(page) never finished loading",
            file: file, line: line
        )
        XCTAssertFalse(element("live-problem").exists, "\(page) shows a problem", file: file, line: line)
    }

    /// Names listed in scripts/app_checkpoints.txt are delivered for review.
    func capture(_ name: String) {
        let shot = app.screenshot().pngRepresentation
        let attachment = XCTAttachment(data: shot, uniformTypeIdentifier: "public.png")
        attachment.name = "app-\(language)-\(name)"
        attachment.lifetime = .keepAlways
        test.add(attachment)
    }
}

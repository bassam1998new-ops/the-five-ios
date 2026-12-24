import XCTest

final class AppShellSmokeTests: XCTestCase {
    @MainActor
    private func capture(_ app: XCUIApplication, _ name: String) {
        XCTAssertEqual(app.state, .runningForeground)
        let a = XCTAttachment(data: app.screenshot().pngRepresentation, uniformTypeIdentifier: "public.png")
        a.name = "review-" + name
        a.lifetime = .keepAlways
        add(a)
    }

    @MainActor
    private func launch(_ app: XCUIApplication, _ lang: String, _ options: [String]) {
        app.launchArguments = ["--locale", lang, "--appearance", "light",
                               "-AppleLanguages", "(\(lang))", "-AppleLocale", lang == "ar" ? "ar_SA" : "en_US"] +
            options
        app.launch()
        XCTAssertEqual(app.state, .runningForeground)
    }

    @MainActor
    private func switcher(_ lang: String, _ style: String) {
        let app = XCUIApplication()
        launch(app, lang, ["--switcher-review", style])
        let header = app.buttons["review-switcher"]
        XCTAssertTrue(header.waitForExistence(timeout: 20))
        capture(app, "\(lang)-\(style)-closed")
        header.tap()
        let workplace = lang == "ar" ? "بيئة العمل" : "Workplace"
        if style == "tray" {
            let heading = app.staticTexts["review-tray-title"]
            XCTAssertTrue(heading.waitForExistence(timeout: 10))
            // Direction must survive the separate SwiftUI presentation root.
            XCTAssertTrue(lang == "ar"
                ? heading.frame.midX > app.frame.midX
                : heading.frame.midX < app.frame.midX)
        }
        let row = style == "tray"
            ? app.buttons["review-product-workplace"]
            : app.buttons.matching(NSPredicate(format: "label CONTAINS %@", workplace)).firstMatch
        let text = app.staticTexts[workplace].firstMatch
        let item = row.waitForExistence(timeout: 5) ? row : text
        XCTAssertTrue(item.waitForExistence(timeout: 6) && item.isHittable)
        capture(app, "\(lang)-\(style)-open")
        item.tap()
        let changed = NSPredicate(format: "label CONTAINS %@", workplace)
        expectation(for: changed, evaluatedWith: header)
        waitForExpectations(timeout: 8)
        app.terminate()
    }

    @MainActor func testMenuEN() {
        switcher("en", "menu")
    }

    @MainActor func testMenuAR() {
        switcher("ar", "menu")
    }

    @MainActor func testTrayEN() {
        switcher("en", "tray")
    }

    @MainActor func testTrayAR() {
        switcher("ar", "tray")
    }

    @MainActor
    private func corrections(_ lang: String) {
        let app = XCUIApplication()
        launch(app, lang, ["--components-gallery", "--gallery-section", "cards"])
        let cards = lang == "ar" ? "البطاقات" : "Cards"
        let fixtureName = lang == "ar" ? "نورة الحربي" : "Noura Alharbi"
        XCTAssertTrue(app.staticTexts[cards].waitForExistence(timeout: 15))
        let scroll = app.scrollViews.firstMatch
        XCTAssertTrue(scroll.exists)
        XCTAssertGreaterThan(scroll.frame.minY, 40, "Keep the scrolling viewport below the status area")
        let card = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", fixtureName))
            .firstMatch
        for _ in 0 ..< 5 {
            if card.exists, card.frame.midY < app.frame.height * 0.70, card.frame.minY > scroll.frame.minY {
                break
            }
            scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.76)).press(
                forDuration: 0.12,
                thenDragTo: scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.48))
            )
        }
        XCTAssertTrue(card.exists && card.frame.intersects(scroll.frame))
        capture(app, "\(lang)-approval")
        app.terminate()

        let draft = lang == "ar"
            ? "أريد مراجعة رصيد الإجازات قبل أن أقدّم طلب إجازة يوم الخميس القادم. هل تكفي أيامي المتبقية؟"
            : "Please check my leave balance before I request next Thursday off. Do I have enough days available?"
        launch(app, lang, ["--components-gallery", "--gallery-section", "dina", "--gallery-draft", draft])
        let field = app.textFields.firstMatch.exists ? app.textFields.firstMatch : app.textViews.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 12))
        field.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 12))
        let send = app.buttons[lang == "ar" ? "إرسال" : "Send"]
        XCTAssertTrue(send.waitForExistence(timeout: 5))
        XCTAssertFalse(send.isEnabled, "Synthetic preview must not pretend to send")
        XCTAssertTrue((field.value as? String)?.contains(lang == "ar" ? "الإجازات" : "leave balance") == true)
        capture(app, "\(lang)-dina-focus")
        XCTAssertLessThanOrEqual(field.frame.maxY, keyboard.frame.minY + 1, "Draft must stay above the keyboard")
        XCTAssertLessThanOrEqual(send.frame.maxY, keyboard.frame.minY + 1, "Send must stay above the keyboard")
        XCTAssertGreaterThanOrEqual(send.frame.width, 44)
        XCTAssertGreaterThanOrEqual(send.frame.height, 44)
        app.terminate()
    }

    @MainActor func testCorrectionsEN() {
        corrections("en")
    }

    @MainActor func testCorrectionsAR() {
        corrections("ar")
    }
}

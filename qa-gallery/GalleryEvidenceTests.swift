import XCTest

final class AppShellSmokeTests: XCTestCase {
    @MainActor
    private func capture(_ app: XCUIApplication, _ name: String) {
        XCTAssertEqual(app.state, .runningForeground)
        let attachment = XCTAttachment(data: app.screenshot().pngRepresentation, uniformTypeIdentifier: "public.png")
        attachment.name = "gallery-" + name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testGallery() throws {
        let app = XCUIApplication()
        for (locale, cards, fixtureName, finance) in [
            ("en", "Cards", "Noura Alharbi", "Finance"),
            ("ar", "البطاقات", "نورة الحربي", "المالية")
        ] {
            let draft = locale == "ar"
                ? "أريد مراجعة رصيد الإجازات قبل أن أقدّم طلب إجازة يوم الخميس القادم. هل تكفي أيامي المتبقية؟"
                : "Please check my leave balance before I request next Thursday off. Do I have enough days available?"
            func launch(_ section: String, _ appearance: String = "light") {
                app.launchEnvironment["FIVE_REVIEW_DRAFT"] = draft
                app.launchArguments = ["--components-gallery", "--gallery-section", section,
                                       "--locale", locale, "--appearance", appearance,
                                       "-AppleLanguages", "(\(locale))", "-AppleLocale", locale == "ar" ? "ar_SA" : "en_US"]
                app.launch()
                XCTAssertEqual(app.state, .runningForeground)
            }
            launch("cards")
            XCTAssertTrue(app.staticTexts[cards].waitForExistence(timeout: 20))
            let card = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", fixtureName)).firstMatch
            let scroll = app.scrollViews.firstMatch
            XCTAssertTrue(scroll.exists)
            for _ in 0..<5 {
                if card.exists && card.frame.midY < app.frame.height * 0.64 && card.frame.maxY > app.frame.height * 0.20 { break }
                let from = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
                let to = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.46))
                from.press(forDuration: 0.12, thenDragTo: to)
            }
            XCTAssertTrue(card.exists && card.frame.intersects(app.frame))
            capture(app, "\(locale)-approval")
            for _ in 0..<3 { scroll.swipeUp() }
            let composer = app.textFields.firstMatch.exists ? app.textFields.firstMatch : app.textViews.firstMatch
            XCTAssertTrue(composer.exists && composer.isHittable)
            XCTAssertTrue((composer.value as? String)?.contains(locale == "ar" ? "الإجازات" : "leave balance") == true)
            composer.tap()
            capture(app, "\(locale)-composer-draft")

            launch("switcher", "dark")
            let locked = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", finance)).firstMatch
            XCTAssertTrue(locked.waitForExistence(timeout: 12))
            capture(app, "\(locale)-switcher-dark")
            app.terminate()
        }
    }
}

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
        for (locale, cards, states, fixtureName, ask, finance) in [
            ("en", "Cards", "States", "Noura Alharbi", "Ask Dina...", "Finance"),
            ("ar", "البطاقات", "الحالات", "نورة الحربي", "اسأل دينا...", "المالية")
        ] {
            func launch(_ section: String, _ appearance: String = "light") {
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
            let composer = app.textFields[ask]
            XCTAssertTrue(composer.exists && composer.isHittable)
            capture(app, "\(locale)-composer")

            launch("states")
            XCTAssertTrue(app.staticTexts[states].waitForExistence(timeout: 20))
            capture(app, "\(locale)-states")
            for _ in 0..<2 { app.scrollViews.firstMatch.swipeUp() }
            capture(app, "\(locale)-states-detail")

            launch("switcher", "dark")
            let locked = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", finance)).firstMatch
            XCTAssertTrue(locked.waitForExistence(timeout: 12))
            capture(app, "\(locale)-switcher-dark")
            app.terminate()
        }
    }
}

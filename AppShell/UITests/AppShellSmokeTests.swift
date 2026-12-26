import UIKit
import XCTest

final class AppShellSmokeTests: XCTestCase {
    @MainActor
    func testWithoutAServerAddressNothingIsPretended() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        XCTAssertTrue(app.staticTexts["app-availability-title"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["auth-sign-in"].exists)
        XCTAssertFalse(app.tabBars.firstMatch.exists)
        XCTAssertFalse(app.descendants(matching: .any)["preview-label"].exists)
        XCTAssertEqual(app.state, .runningForeground)
    }

    @MainActor func testApprovedMenuEN() {
        verifyMenu("en")
    }

    @MainActor func testApprovedMenuAR() {
        verifyMenu("ar")
    }

    @MainActor func testApprovedComponentsEN() throws {
        try verifyComponents("en")
    }

    @MainActor func testApprovedComponentsAR() throws {
        try verifyComponents("ar")
    }

    @MainActor
    private func launch(_ app: XCUIApplication, _ lang: String, section: String, draft: String? = nil) {
        app.launchArguments = [
            "--locale", lang, "--appearance", "light", "--components-gallery", "--gallery-section", section,
            "-AppleLanguages", "(\(lang))", "-AppleLocale", lang == "ar" ? "ar_SA" : "en_US",
        ]
        if let draft {
            app.launchArguments += ["--gallery-draft", draft]
        }
        app.launch()
        XCTAssertEqual(app.state, .runningForeground)
    }

    @MainActor
    private func capture(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(data: app.screenshot().pngRepresentation, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private func verifyMenu(_ lang: String) {
        let app = XCUIApplication()
        launch(app, lang, section: "switcher")
        let header = app.buttons["five-product-switcher"]
        XCTAssertTrue(header.waitForExistence(timeout: 20))
        let current = lang == "ar" ? "الموارد البشرية" : "HR"
        XCTAssertTrue(header.label.contains(current))
        capture(app, name: "design-\(lang)-menu-closed")
        header.tap()

        let workplace = lang == "ar" ? "بيئة العمل" : "Workplace"
        let finance = lang == "ar" ? "المالية" : "Finance"
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", workplace)).firstMatch
        let item = row.waitForExistence(timeout: 5) ? row : app.staticTexts[workplace].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 6) && item.isHittable)
        XCTAssertFalse(app.buttons[finance].exists || app.staticTexts[finance].exists)
        capture(app, name: "design-\(lang)-menu-open")
        item.tap()
        expectation(for: NSPredicate(format: "label CONTAINS %@", workplace), evaluatedWith: header)
        waitForExpectations(timeout: 8)
        XCTAssertTrue(app.staticTexts[workplace].exists)
        app.terminate()
    }

    @MainActor
    private func verifyComponents(_ lang: String) throws {
        let app = XCUIApplication()
        launch(app, lang, section: "cards")
        try verifyApprovalAndStatus(app, lang)
        app.terminate()
        verifyComposer(app, lang)
        app.terminate()
    }

    @MainActor
    private func verifyApprovalAndStatus(_ app: XCUIApplication, _ lang: String) throws {
        let title = app.staticTexts[lang == "ar" ? "البطاقات" : "Cards"]
        XCTAssertTrue(title.waitForExistence(timeout: 15))
        let scroll = app.scrollViews.firstMatch
        XCTAssertTrue(scroll.exists)

        // The title is in the first gallery stack with 16pt top padding.
        // SwiftUI's AX scroll rect includes the full screen even when its rendered content is clipped.
        // Measure the strip immediately above the content's actual safe-area edge instead.
        let initialTitleY = title.frame.minY
        let statusEdge = initialTitleY - 16
        XCTAssertGreaterThan(statusEdge, 32)
        XCTAssertLessThan(statusEdge, 100)
        let reference = try statusPixels(app, edge: statusEdge)
        let fixture = lang == "ar" ? "نورة الحربي" : "Noura Alharbi"
        let card = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", fixture)).firstMatch

        // Exercise several real scroll positions; the fixed status strip must not gain card/text pixels.
        for _ in 0 ..< 3 {
            scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.76)).press(
                forDuration: 0.12,
                thenDragTo: scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.48))
            )
            try assertStatusUnchanged(app, edge: statusEdge, reference: reference)
            if card.exists, card.frame.midY < app.frame.height * 0.70, card.frame.minY > statusEdge {
                break
            }
        }
        XCTAssertTrue(!title.isHittable || title.frame.minY < initialTitleY, "Scrolling must actually move content")
        XCTAssertTrue(card.exists && card.frame.intersects(scroll.frame))
        let balance = lang == "ar" ? "رصيد الإجازات" : "Leave balance"
        XCTAssertTrue((card.value as? String)?.contains(balance) == true)
        capture(app, name: "design-\(lang)-approval")
        scroll.swipeUp()
        try assertStatusUnchanged(app, edge: statusEdge, reference: reference)
    }

    @MainActor
    private func verifyComposer(_ app: XCUIApplication, _ lang: String) {
        let draft = lang == "ar"
            ? "أريد مراجعة رصيد الإجازات قبل أن أقدّم طلب إجازة يوم الخميس القادم. هل تكفي أيامي المتبقية؟"
            : "Please check my leave balance before I request next Thursday off. Do I have enough days available?"
        launch(app, lang, section: "dina", draft: draft)
        let field = app.textFields.firstMatch.exists ? app.textFields.firstMatch : app.textViews.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 12))
        field.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 12))
        XCTAssertEqual(field.value as? String, draft)
        XCTAssertLessThanOrEqual(field.frame.maxY, keyboard.frame.minY + 1, "Draft must stay above the keyboard")

        let labels = lang == "ar" ? ["إضافة", "الميكروفون", "إرسال"] : ["Add", "Microphone", "Send"]
        for label in labels {
            let control = app.buttons[label]
            XCTAssertTrue(control.waitForExistence(timeout: 5))
            XCTAssertFalse(control.isEnabled, "The synthetic gallery must not pretend to perform an action")
            XCTAssertLessThanOrEqual(control.frame.maxY, keyboard.frame.minY + 1)
            XCTAssertGreaterThanOrEqual(control.frame.width, 44)
            XCTAssertGreaterThanOrEqual(control.frame.height, 44)
        }
        capture(app, name: "design-\(lang)-dina-focus")
    }

    @MainActor
    private func statusPixels(_ app: XCUIApplication, edge: CGFloat) throws -> [UInt8] {
        let image = try XCTUnwrap(app.screenshot().image.cgImage)
        let scale = CGFloat(image.width) / app.frame.width
        // Stay below the time and connectivity glyphs, within the native status-safe band.
        let left = Int(16 * scale)
        let originY = Int((edge - 14) * scale)
        let width = image.width - left * 2
        let height = Int(8 * scale)
        let crop = try XCTUnwrap(image.cropping(to: CGRect(x: left, y: originY, width: width, height: height)))
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let rendered = bytes.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(crop, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        XCTAssertTrue(rendered)
        return bytes
    }

    @MainActor
    private func assertStatusUnchanged(_ app: XCUIApplication, edge: CGFloat, reference: [UInt8]) throws {
        let actual = try statusPixels(app, edge: edge)
        XCTAssertEqual(actual.count, reference.count)
        guard actual.count == reference.count, !actual.isEmpty else { return }
        let changedPixels = stride(from: 0, to: actual.count, by: 4).reduce(into: 0) { count, offset in
            if (0 ..< 3).contains(where: { abs(Int(actual[offset + $0]) - Int(reference[offset + $0])) > 12 }) {
                count += 1
            }
        }
        XCTAssertLessThan(
            Double(changedPixels) / Double(actual.count / 4),
            0.015,
            "Status band changed while scrolling"
        )
    }
}

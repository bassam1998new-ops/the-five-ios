import UIKit
import XCTest

/// Evidence helpers used only by the synthetic native journey tests.
enum AppShellJourneyEvidence {
    @MainActor
    static func elementState(_ item: XCUIElement) -> String {
        guard item.exists else { return "exists=false" }
        return [
            "exists=true",
            "enabled=\(item.isEnabled)",
            "hittable=\(item.isHittable)",
            "frame=\(item.frame)",
            "label=\(item.label)",
            "value=\(String(describing: item.value))",
        ].joined(separator: " ")
    }

    @MainActor
    static func hasContent(_ screenshot: XCUIScreenshot) -> Bool {
        guard let source = screenshot.image.cgImage else {
            return false
        }
        // Analyze a copy of the central content only; return the untouched XCTest screenshot.
        let width = 48
        let height = 96
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drew = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(
                data: raw.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
                return false
            }
            context.draw(source, in: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
            return true
        }
        guard drew else { return false }
        var bins = [Int](repeating: 0, count: 16)
        for row in 13 ..< 85 {
            for column in 3 ..< 45 {
                let offset = (row * width + column) * 4
                let shade = (Int(pixels[offset]) + Int(pixels[offset + 1]) + Int(pixels[offset + 2])) / 3
                bins[shade / 16] += 1
            }
        }
        let count = bins.reduce(0, +)
        return bins.filter { $0 > 0 }.count >= 3 && count - (bins.max() ?? count) >= 35
    }
}

extension AppShellJourneyTests {
    @MainActor
    func keyboardClear(_ item: XCUIElement, in app: XCUIApplication, minimumHeight: CGFloat) throws {
        try visible(item, in: app)
        let keyboard = app.keyboards.firstMatch
        try require(keyboard.waitForExistence(timeout: 12), "Expected real focused keyboard for \(item.identifier)")
        let field = item.frame
        let viewport = app.frame
        let done = app.buttons.matching(NSPredicate(format: "label == %@ OR label == %@", "Done", "تم")).firstMatch
        let keyboardTop = done.exists && done.frame.minY > viewport.midY
            ? min(keyboard.frame.minY, done.frame.minY)
            : keyboard.frame.minY
        let visibleFrame = field.intersection(viewport)
        try require(
            field.height >= minimumHeight && visibleFrame.height >= field.height - 1 &&
                visibleFrame.width >= field.width - 1 && field.maxY <= keyboardTop + 1,
            "Keyboard overlap or collapsed editor: \(item.identifier), frame \(field), keyboard top \(keyboardTop)"
        )
    }
}

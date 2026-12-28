import Foundation
import SwiftUI

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

public struct FiveSRGB: Equatable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }
}

public extension Color {
    // swiftlint:disable:next type_name
    enum five {
        public static let canvas = asset("canvas")
        public static let grouped = asset("grouped")
        public static let sheet = asset("sheet")
        public static let surface = asset("surface")
        public static let elevated = asset("elevated")
        public static let glassFill = asset("glassFill")
        public static let glassFillMenu = asset("glassFillMenu")
        public static let glassBorder = asset("glassBorder")
        public static let glassBorderInner = asset("glassBorderInner")
        public static let controlFill = asset("controlFill")
        public static let activePill = asset("activePill")
        public static let ink = asset("ink")
        public static let inkSecondary = asset("inkSecondary")
        public static let inkTertiary = asset("inkTertiary")
        public static let label = asset("label")
        public static let chevron = asset("chevron")
        public static let hairline = asset("hairline")
        public static let primaryAction = asset("primaryAction")
        public static let primaryActionPressed = asset("primaryActionPressed")
        public static let primaryActionDisabled = asset("primaryActionDisabled")
        public static let onPrimaryAction = asset("onPrimaryAction")
        public static let brandMark = asset("brandMark")
        public static let identityInk = asset("identityInk")
        public static let success = asset("success")
        public static let toggleOn = asset("toggleOn")
        public static let warning = asset("warning")
        public static let destructive = asset("destructive")
        public static let destructiveTint = asset("destructiveTint")
        public static let info = asset("info")
        public static let notificationDot = asset("notificationDot")
        public static let avatarInitials = asset("avatarInitials")
        public static let increaseContrastHairline = asset("increaseContrastHairline")
        public static let increaseContrastInkSecondary = asset("increaseContrastInkSecondary")
        public static let increaseContrastGlassFill = asset("increaseContrastGlassFill")

        public static let badgePendingBg = asset("badgePendingBg")
        public static let badgePendingFg = asset("badgePendingFg")
        public static let badgeApprovedBg = asset("badgeApprovedBg")
        public static let badgeApprovedFg = asset("badgeApprovedFg")
        public static let badgeRejectedBg = asset("badgeRejectedBg")
        public static let badgeRejectedFg = asset("badgeRejectedFg")
        public static let badgeDraftBg = asset("badgeDraftBg")
        public static let badgeDraftFg = asset("badgeDraftFg")
        public static let badgeOverdueBg = asset("badgeOverdueBg")
        public static let badgeOverdueFg = asset("badgeOverdueFg")
        public static let badgeAccentBg = asset("badgeAccentBg")
        public static let badgeAccentFg = asset("badgeAccentFg")

        public static let moduleAccentLeave = asset("moduleAccentLeave")
        public static let moduleAccentAttendance = asset("moduleAccentAttendance")
        public static let moduleAccentPayroll = asset("moduleAccentPayroll")
        public static let moduleAccentTeam = asset("moduleAccentTeam")
        public static let moduleAccentWorkplace = asset("moduleAccentWorkplace")
        public static let moduleAccentFinance = asset("moduleAccentFinance")
        public static let moduleAccentRequests = asset("moduleAccentRequests")
        public static let moduleAccentPolicies = asset("moduleAccentPolicies")

        public static let productTintHr = asset("productTintHr")
        public static let productTintWorkplace = asset("productTintWorkplace")
        public static let productTintFinance = asset("productTintFinance")

        public static let pastelPicker: [Color] = (0 ..< 9).map { asset("pastelPicker\($0)") }

        static func asset(_ name: String) -> Color {
            if FiveColorCatalog.namedColorExists(name) {
                return Color(name, bundle: .module)
            }
            return FiveColorCatalog.fallbackColor(named: name) ?? Color(name, bundle: .module)
        }
    }
}

/// Catalog helpers for tests and contrast checks. Not for view styling.
public enum FiveColorCatalog {
    public static let assetNames: [String] = [
        "canvas", "grouped", "sheet", "surface", "elevated",
        "glassFill", "glassFillMenu", "glassBorder", "glassBorderInner",
        "controlFill", "activePill",
        "ink", "inkSecondary", "inkTertiary", "label", "chevron", "hairline",
        "primaryAction", "primaryActionPressed", "primaryActionDisabled", "onPrimaryAction",
        "brandMark", "identityInk", "success", "toggleOn", "warning", "destructive", "destructiveTint",
        "info", "notificationDot", "avatarInitials",
        "increaseContrastHairline", "increaseContrastInkSecondary", "increaseContrastGlassFill",
        "badgePendingBg", "badgePendingFg", "badgeApprovedBg", "badgeApprovedFg",
        "badgeRejectedBg", "badgeRejectedFg", "badgeDraftBg", "badgeDraftFg",
        "badgeOverdueBg", "badgeOverdueFg", "badgeAccentBg", "badgeAccentFg",
        "moduleAccentLeave", "moduleAccentAttendance", "moduleAccentPayroll", "moduleAccentTeam",
        "moduleAccentWorkplace", "moduleAccentFinance", "moduleAccentRequests", "moduleAccentPolicies",
        "productTintHr", "productTintWorkplace", "productTintFinance",
        "pastelPicker0", "pastelPicker1", "pastelPicker2", "pastelPicker3", "pastelPicker4",
        "pastelPicker5", "pastelPicker6", "pastelPicker7", "pastelPicker8",
    ]

    public static var bundle: Bundle {
        .module
    }

    public static func color(named name: String) -> Color {
        Color.five.asset(name)
    }

    /// Resolves a catalog color for the given appearance. Used by contrast tests.
    /// If a Dark entry is missing, falls back to Light — the same invariant as `fallbackColor(named:)`.
    public static func rgba(named name: String, dark: Bool) -> FiveSRGB? {
        if let resolved = resolvedNamedColor(named: name, dark: dark) {
            return resolved
        }
        if let parsed = parsedCatalogColor(named: name, dark: dark) {
            return parsed
        }
        if dark {
            return parsedCatalogColor(named: name, dark: false)
        }
        return nil
    }

    static func namedColorExists(_ name: String) -> Bool {
        #if canImport(UIKit)
        UIColor(named: name, in: .module, compatibleWith: nil) != nil
        #elseif canImport(AppKit)
        NSColor(named: name, bundle: .module) != nil
        #else
        false
        #endif
    }

    static func fallbackColor(named name: String) -> Color? {
        guard let light = parsedCatalogColor(named: name, dark: false) else {
            return nil
        }
        #if canImport(UIKit)
        return Color(
            uiColor: UIColor { traits in
                let dark = traits.userInterfaceStyle == .dark
                let value = parsedCatalogColor(named: name, dark: dark) ?? light
                return UIColor(red: value.red, green: value.green, blue: value.blue, alpha: value.alpha)
            }
        )
        #elseif canImport(AppKit)
        return Color(
            nsColor: NSColor(name: nil) { appearance in
                let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                let value = parsedCatalogColor(named: name, dark: dark) ?? light
                return NSColor(srgbRed: value.red, green: value.green, blue: value.blue, alpha: value.alpha)
            }
        )
        #else
        return Color(.sRGB, red: light.red, green: light.green, blue: light.blue, opacity: light.alpha)
        #endif
    }

    private static func resolvedNamedColor(named name: String, dark: Bool) -> FiveSRGB? {
        #if canImport(UIKit)
        let style: UIUserInterfaceStyle = dark ? .dark : .light
        let traits = UITraitCollection(userInterfaceStyle: style)
        guard let uiColor = UIColor(named: name, in: .module, compatibleWith: traits) else {
            return nil
        }
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        guard uiColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else {
            return nil
        }
        return FiveSRGB(red: Double(red), green: Double(green), blue: Double(blue), alpha: Double(alpha))
        #elseif canImport(AppKit)
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        var resolved: FiveSRGB?
        appearance?.performAsCurrentDrawingAppearance {
            guard let nsColor = NSColor(named: name, bundle: .module)?.usingColorSpace(.sRGB) else {
                return
            }
            resolved = FiveSRGB(
                red: Double(nsColor.redComponent),
                green: Double(nsColor.greenComponent),
                blue: Double(nsColor.blueComponent),
                alpha: Double(nsColor.alphaComponent)
            )
        }
        return resolved
        #else
        return nil
        #endif
    }

    /// Native SwiftPM copies `Colors.xcassets` without compiling `Assets.car`.
    static func parsedCatalogColor(named name: String, dark: Bool) -> FiveSRGB? {
        guard let catalog = xcassetsURL() else {
            return nil
        }
        let contents = catalog
            .appendingPathComponent("\(name).colorset")
            .appendingPathComponent("Contents.json")
        guard
            let data = try? Data(contentsOf: contents),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let colors = object["colors"] as? [[String: Any]]
        else {
            return nil
        }
        for entry in colors {
            let appearances = entry["appearances"] as? [[String: String]] ?? []
            let isDark = appearances.contains { $0["appearance"] == "luminosity" && $0["value"] == "dark" }
            let isHighContrast = appearances.contains { $0["appearance"] == "contrast" }
            if isHighContrast {
                continue
            }
            if isDark == dark, let parsed = parseComponents(entry) {
                return parsed
            }
        }
        return nil
    }

    static func xcassetsURL() -> URL? {
        let bundle = Bundle.module
        if let url = bundle.url(forResource: "Colors", withExtension: "xcassets") {
            return url
        }
        let candidates = [
            bundle.bundleURL.appendingPathComponent("Colors.xcassets"),
            bundle.resourceURL?.appendingPathComponent("Colors.xcassets"),
        ]
        return candidates.compactMap(\.self).first { FileManager.default.fileExists(atPath: $0.path) }
    }

    static func compiledCatalogURL() -> URL? {
        Bundle.module.url(forResource: "Assets", withExtension: "car")
            ?? Bundle.module.resourceURL?.appendingPathComponent("Assets.car")
    }

    private static func parseComponents(_ entry: [String: Any]) -> FiveSRGB? {
        guard
            let color = entry["color"] as? [String: Any],
            let components = color["components"] as? [String: String],
            let red = parseComponent(components["red"]),
            let green = parseComponent(components["green"]),
            let blue = parseComponent(components["blue"]),
            let alphaRaw = components["alpha"],
            let alpha = Double(alphaRaw)
        else {
            return nil
        }
        return FiveSRGB(red: red, green: green, blue: blue, alpha: alpha)
    }

    private static func parseComponent(_ raw: String?) -> Double? {
        guard let raw else {
            return nil
        }
        if raw.hasPrefix("0x"), let value = Int(raw.dropFirst(2), radix: 16) {
            return Double(value) / 255
        }
        return Double(raw)
    }
}

public enum FiveContrast {
    public static func ratio(foreground: FiveSRGB, background: FiveSRGB) -> Double {
        let lighter = max(luminance(foreground), luminance(background))
        let darker = min(luminance(foreground), luminance(background))
        return (lighter + 0.05) / (darker + 0.05)
    }

    public static func luminance(_ rgb: FiveSRGB) -> Double {
        func channel(_ value: Double) -> Double {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(rgb.red) + 0.7152 * channel(rgb.green) + 0.0722 * channel(rgb.blue)
    }
}

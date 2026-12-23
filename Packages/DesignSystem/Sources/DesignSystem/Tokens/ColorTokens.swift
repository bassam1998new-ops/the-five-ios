import Foundation
import SwiftUI

public struct TokenColor: Sendable, Equatable, Hashable {
    public let hex: String
    public let red: Double
    public let green: Double
    public let blue: Double
    public let opacity: Double

    public init(hex: String) {
        self.hex = ColorTokens.normalizedHex(hex)
        let parsed = ColorTokens.components(from: hex)
        red = parsed.red
        green = parsed.green
        blue = parsed.blue
        opacity = parsed.opacity
    }

    public var color: Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: opacity)
    }

    public var relativeLuminance: Double {
        ColorTokens.relativeLuminance(red: red, green: green, blue: blue)
    }

    public func contrastRatio(against other: TokenColor) -> Double {
        ColorTokens.contrastRatio(self, other)
    }
}

struct TokenColorComponents: Sendable, Equatable {
    let red: Double
    let green: Double
    let blue: Double
    let opacity: Double
}

public enum ColorTokens {
    public static let brand = TokenColor(hex: "#0011A8")
    public static let brandPress = TokenColor(hex: "#000D80")
    public static let brandInk = TokenColor(hex: "#0B1566")
    public static let brandTint = TokenColor(hex: "#EEF0FC")

    public static let blue50 = TokenColor(hex: "#EEF0FC")
    public static let blue100 = TokenColor(hex: "#DDE1F9")
    public static let blue200 = TokenColor(hex: "#BDC6F3")
    public static let blue300 = TokenColor(hex: "#8F9DEB")
    public static let blue400 = TokenColor(hex: "#5A6EE2")
    public static let blue500 = TokenColor(hex: "#3147D6")
    public static let blue600 = TokenColor(hex: "#2334BF")
    public static let blue700 = TokenColor(hex: "#16259C")
    public static let blue800 = TokenColor(hex: "#111D7E")
    public static let blue900 = TokenColor(hex: "#0D1660")

    public static let ink = TokenColor(hex: "#0F1733")
    public static let text = TokenColor(hex: "#2B3350")
    public static let textQuiet = TokenColor(hex: "#5B6480")
    public static let page = TokenColor(hex: "#F3F6FC")
    public static let canvasLegacy = TokenColor(hex: "#F2F4FB")
    public static let surface = TokenColor(hex: "#FFFFFF")
    public static let group = TokenColor(hex: "#F2F2F7")
    public static let line = TokenColor(hex: "#E4E8F2")
    public static let lineRow = TokenColor(hex: "#EEF0F4")
    public static let lineStrong = TokenColor(hex: "#D7DEF0")
    public static let feedbackLine = TokenColor(hex: "#E3E8F5")

    public static let done = TokenColor(hex: "#1F9D55")
    public static let doneTint = TokenColor(hex: "#E7F6EE")
    public static let doneInk = TokenColor(hex: "#205A2B")
    public static let attention = TokenColor(hex: "#FF9F0A")
    public static let attentionInk = TokenColor(hex: "#8A5A00")
    public static let attentionTint = TokenColor(hex: "#FFF4E0")
    public static let failed = TokenColor(hex: "#D93A3A")
    public static let failedTint = TokenColor(hex: "#FDECEC")
    public static let failedInk = TokenColor(hex: "#86281E")
    public static let info = TokenColor(hex: "#2F6CB5")
    public static let infoTint = TokenColor(hex: "#E9F1FB")
    public static let infoInk = TokenColor(hex: "#1D4980")
    public static let plum = TokenColor(hex: "#6D5AE6")
    public static let plumTint = TokenColor(hex: "#EFECFC")

    public static let chart1 = TokenColor(hex: "#0011A8")
    public static let chart2 = TokenColor(hex: "#4354E9")
    public static let chart3 = TokenColor(hex: "#C7CDF8")
    public static let aiFrom = TokenColor(hex: "#2F43D4")
    public static let aiTo = TokenColor(hex: "#6A7CE8")
    public static let aiGlow = TokenColor(hex: "#470011A8")

    public static let tintHover = TokenColor(hex: "#E2E6FA")
    public static let tintPress = TokenColor(hex: "#D6DCF8")
    public static let rowHover = TokenColor(hex: "#F6F7FE")
    public static let iconHover = TokenColor(hex: "#F2F2F7")
    public static let utilityHover = TokenColor(hex: "#12000000")
    public static let disabledFill = TokenColor(hex: "#EEF1F7")
    public static let disabledText = TokenColor(hex: "#6B7390")
    public static let fieldFocusGlow = TokenColor(hex: "#240011A8")
    public static let focusRingGlow = TokenColor(hex: "#2E0011A8")
    public static let switchOffTrack = TokenColor(hex: "#CFD5E6")
    public static let scrimLight = TokenColor(hex: "#B8EEF1F8")
    public static let scrimOverlay = TokenColor(hex: "#73141D19")

    public static let success = done
    public static let warning = attention
    public static let error = failed

    public static func contrastRatio(_ foreground: TokenColor, _ background: TokenColor) -> Double {
        let lighter = max(foreground.relativeLuminance, background.relativeLuminance)
        let darker = min(foreground.relativeLuminance, background.relativeLuminance)
        return (lighter + 0.05) / (darker + 0.05)
    }

    public static func relativeLuminance(red: Double, green: Double, blue: Double) -> Double {
        (0.2126 * linearized(red)) + (0.7152 * linearized(green)) + (0.0722 * linearized(blue))
    }

    static func normalizedHex(_ hex: String) -> String {
        let trimmed = hex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if trimmed.hasPrefix("#") {
            return trimmed
        }
        return "#\(trimmed)"
    }

    static func components(from hex: String) -> TokenColorComponents {
        let digits = normalizedHex(hex).dropFirst()
        let value = UInt64(digits, radix: 16) ?? 0
        if digits.count == 8 {
            return TokenColorComponents(
                red: Double((value & 0x00FF_0000) >> 16) / 255,
                green: Double((value & 0x0000_FF00) >> 8) / 255,
                blue: Double(value & 0x0000_00FF) / 255,
                opacity: Double((value & 0xFF00_0000) >> 24) / 255
            )
        }
        return TokenColorComponents(
            red: Double((value & 0xFF0000) >> 16) / 255,
            green: Double((value & 0x00FF00) >> 8) / 255,
            blue: Double(value & 0x0000FF) / 255,
            opacity: 1
        )
    }

    private static func linearized(_ channel: Double) -> Double {
        if channel <= 0.04045 {
            return channel / 12.92
        }
        return pow((channel + 0.055) / 1.055, 2.4)
    }
}

public extension Color {
    init(hex: String) {
        self = TokenColor(hex: hex).color
    }
}

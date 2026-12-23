import SwiftUI

public enum DesignAppearance: String, Sendable, Equatable {
    case light
}

public enum DesignTokens {
    public static let appearance = DesignAppearance.light
    public static let isLightOnly = true

    public static let colors = ColorTokens.self
    public static let spacing = SpacingTokens.self
    public static let radius = RadiusTokens.self
    public static let motion = MotionTokens.standard
    public static let fonts = DesignFonts.self
    public static let typography = TypographyTokens.self
    public static let locale = DesignLocale.self
}

public struct DesignTokensModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection

    public init() {}

    public func body(content: Content) -> some View {
        content
            .environment(\.designTokens, DesignTokensSnapshot(reduceMotion: reduceMotion))
            .environment(\.locale, locale)
            .preferredColorScheme(.light)
            .background(ColorTokens.page.color)
    }

    private var locale: Locale {
        if layoutDirection == .rightToLeft {
            return DesignLocale.arabic()
        }
        return DesignLocale.english()
    }
}

public struct DesignTokensSnapshot: Sendable, Equatable {
    public let appearance: DesignAppearance
    public let motion: MotionTokens

    public init(reduceMotion: Bool) {
        appearance = .light
        motion = MotionTokens.resolved(reduceMotion: reduceMotion)
    }
}

public extension EnvironmentValues {
    @Entry var designTokens: DesignTokensSnapshot = .init(reduceMotion: false)
}

public extension View {
    func designTokens() -> some View {
        modifier(DesignTokensModifier())
    }
}

import SwiftUI

public enum TypographyRole: String, Sendable, Equatable, CaseIterable {
    case screenTitle
    case sectionTitle
    case itemTitle
    case body
    case small
    case smallBold
    case metricNumber
    case buttonLabel
    case buttonLabelDense
    case monoData
    case monoSmall
    case tableHeader
}

public struct TypographyStyle: Sendable, Equatable {
    public let role: TypographyRole
    public let family: DesignFontFamily
    public let weight: DesignFontWeight
    public let size: CGFloat
    public let relativeTo: Font.TextStyle
    public let postScriptName: String

    public var font: Font {
        DesignFonts.font(family: family, weight: weight, size: size, relativeTo: relativeTo)
    }
}

public enum TypographyTokens {
    public static func family(
        for role: TypographyRole,
        layoutDirection: LayoutDirection
    ) -> DesignFontFamily {
        if role == .monoData || role == .monoSmall {
            return .splineSansMono
        }
        if layoutDirection == .rightToLeft {
            return .cairo
        }
        if role == .screenTitle || role == .sectionTitle {
            return .poppins
        }
        return .mulish
    }

    public static func style(
        for role: TypographyRole,
        layoutDirection: LayoutDirection
    ) -> TypographyStyle {
        let family = family(for: role, layoutDirection: layoutDirection)
        let weight = weight(for: role)
        let size = size(for: role)
        let relativeTo = textStyle(for: role)
        return TypographyStyle(
            role: role,
            family: family,
            weight: weight,
            size: size,
            relativeTo: relativeTo,
            postScriptName: DesignFonts.postScriptName(family: family, weight: weight)
        )
    }

    public static func font(
        for role: TypographyRole,
        layoutDirection: LayoutDirection
    ) -> Font {
        style(for: role, layoutDirection: layoutDirection).font
    }

    private static func weight(for role: TypographyRole) -> DesignFontWeight {
        switch role {
        case .screenTitle, .sectionTitle, .itemTitle, .smallBold, .metricNumber, .buttonLabel,
             .buttonLabelDense:
            .bold
        case .tableHeader:
            .extraBold
        case .monoData, .monoSmall:
            .semibold
        case .body, .small:
            .regular
        }
    }

    private static func size(for role: TypographyRole) -> CGFloat {
        switch role {
        case .screenTitle:
            32
        case .sectionTitle:
            22
        case .itemTitle, .body, .buttonLabel:
            16
        case .small, .smallBold, .buttonLabelDense, .monoData:
            14
        case .metricNumber:
            26
        case .monoSmall, .tableHeader:
            12
        }
    }

    private static func textStyle(for role: TypographyRole) -> Font.TextStyle {
        switch role {
        case .screenTitle:
            .largeTitle
        case .sectionTitle:
            .title2
        case .itemTitle, .buttonLabel:
            .headline
        case .body:
            .body
        case .small, .smallBold, .buttonLabelDense:
            .subheadline
        case .metricNumber:
            .title
        case .monoData:
            .body
        case .monoSmall, .tableHeader:
            .caption
        }
    }
}

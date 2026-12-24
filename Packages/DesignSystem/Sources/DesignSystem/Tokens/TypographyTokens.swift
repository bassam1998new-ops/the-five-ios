import Foundation
import SwiftUI

public extension Font {
    // swiftlint:disable:next type_name
    enum five {
        public static let largeTitle = Font.largeTitle.weight(.bold)
        public static let title = Font.title.weight(.bold)
        public static let title2 = Font.title2.weight(.bold)
        public static let title3 = Font.title3.weight(.semibold)
        public static let headline = Font.headline
        public static let body = Font.body
        public static let callout = Font.callout
        public static let subheadline = Font.subheadline
        public static let footnote = Font.footnote
        public static let caption = Font.caption
        public static let caption2 = Font.caption2
        public static let tabLabel = Font.caption2.weight(.semibold)

        public static let screenTitle = largeTitle
        public static let sectionTitle = title2
        public static let sheetTitle = title3
        public static let cardTitle = title3
        public static let rowTitle = headline
        public static let button = headline
        public static let secondary = subheadline
        public static let hint = footnote
        public static let badge = caption

        public static func numbers(_ style: Font = .body) -> Font {
            style.monospacedDigit()
        }
    }
}

public enum FiveTextRole: String, CaseIterable, Sendable {
    case largeTitle
    case title
    case title2
    case title3
    case headline
    case body
    case callout
    case subheadline
    case footnote
    case caption
    case caption2
}

public enum FiveTypography {
    /// Latin tracking from the type ramp. Arabic tracking is always 0.
    public static func tracking(for role: FiveTextRole, arabic: Bool) -> CGFloat {
        if arabic {
            return 0
        }
        switch role {
        case .largeTitle, .title:
            return -0.4
        case .title2, .title3:
            return -0.2
        case .headline, .body, .callout, .subheadline, .footnote, .caption, .caption2:
            return 0
        }
    }

    public static func isArabic(_ locale: Locale) -> Bool {
        locale.language.languageCode?.identifier == "ar"
    }
}

public extension Text {
    func fiveTracking(_ role: FiveTextRole, locale: Locale) -> Text {
        tracking(FiveTypography.tracking(for: role, arabic: FiveTypography.isArabic(locale)))
    }
}

public enum FiveLocale {
    /// Forces Western `0-9` digits while preserving the rest of the locale.
    public static func westernDigits(for locale: Locale) -> Locale {
        var components = Locale.Components(locale: locale)
        components.numberingSystem = Locale.NumberingSystem("latn")
        return Locale(components: components)
    }

    public static func formatDecimal(
        _ value: Decimal,
        locale: Locale,
        fractionDigits: Int = 2
    ) -> String {
        let formatter = NumberFormatter()
        formatter.locale = westernDigits(for: locale)
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = fractionDigits
        formatter.maximumFractionDigits = fractionDigits
        return formatter.string(from: value as NSDecimalNumber) ?? ""
    }

    public static func formatInteger(_ value: Int, locale: Locale) -> String {
        let formatter = NumberFormatter()
        formatter.locale = westernDigits(for: locale)
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        return formatter.string(from: NSNumber(value: value)) ?? ""
    }

    public static func formatDate(_ date: Date, locale: Locale, template: String = "MMMd") -> String {
        let formatter = DateFormatter()
        formatter.locale = westernDigits(for: locale)
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: date)
    }

    public static func formatTime(_ date: Date, locale: Locale) -> String {
        formatDate(date, locale: locale, template: "Hmm")
    }
}

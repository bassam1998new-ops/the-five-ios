import DesignSystem
import Foundation

enum NotificationsCopy {
    static func text(_ key: String, _ language: FiveAppLanguage) -> String {
        FiveFeatureLocalization.text(key, language: language, table: "Notifications")
    }

    static func unread(_ count: Int, _ language: FiveAppLanguage) -> String {
        let form = FiveLocalization.pluralCategory(count: count, language: language)
        let number = FiveLocale.formatInteger(count, locale: language.locale)
        return text(count == 0 ? "new.zero" : "new.\(form)", language)
            .replacingOccurrences(of: "%@", with: number)
    }

    static func badge(_ count: Int) -> String {
        count > 99 ? "99+" : String(count)
    }

    static func time(_ date: Date, group: NotificationGroup, _ language: FiveAppLanguage) -> String {
        let formatter = DateFormatter()
        formatter.locale = FiveLocale.westernDigits(for: language.locale)
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(identifier: "Africa/Cairo") ?? .gmt
        formatter.dateStyle = group == .earlier ? .medium : .none
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}

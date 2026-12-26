import CoreNetwork
import DesignSystem
import Foundation

/// The words of one work tool page, from its own catalog.
struct WorkCopy {
    let language: FiveAppLanguage
    let table: String

    func callAsFunction(_ key: String) -> String {
        FiveFeatureLocalization.text(key, language: language, table: table)
    }

    func callAsFunction(_ key: String, _ value: String) -> String {
        self(key).replacingOccurrences(of: "%@", with: value)
    }

    /// Words shared by every work tool page.
    var shared: WorkCopy {
        WorkCopy(language: language, table: "WorkTools")
    }

    func number(_ value: Int) -> String {
        FiveLocale.formatInteger(value, locale: language.locale)
    }

    func plural(_ key: String, _ count: Int) -> String {
        let category = FiveLocalization.pluralCategory(count: count, language: language)
        return self("\(key).\(category)", number(count))
    }

    func day(_ key: String) -> String {
        FiveLocalization.dateOnly(key, language: language) ?? key
    }

    /// The workplace day of an instant.
    func day(of date: Date) -> String {
        day(WorkplaceTime.day(of: date))
    }

    /// A workplace wall-clock reading in the person's language, with Western digits.
    func time(of date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = FiveLocale.westernDigits(for: language.locale)
        formatter.calendar = WorkplaceTime.calendar
        formatter.timeZone = WorkplaceTime.zone
        formatter.setLocalizedDateFormatFromTemplate("j:mm")
        return formatter.string(from: date)
    }
}

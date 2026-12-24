import Foundation

extension FiveLocalization {
    /// A server date is a calendar day, not an instant. Strictly reject malformed input and
    /// format it in the Gregorian calendar with a fixed GMT timezone to avoid a device-zone day shift.
    public static func dateOnly(_ iso: String, language: FiveAppLanguage) -> String? {
        let parts = iso.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].utf8.count == 4, parts[1].utf8.count == 2, parts[2].utf8.count == 2,
              parts.allSatisfy({ $0.utf8.allSatisfy { (48 ... 57).contains($0) } }),
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              (1 ... 9999).contains(year), (1 ... 12).contains(month), (1 ... 31).contains(day)
        else {
            return nil
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else {
            return nil
        }
        let roundTrip = calendar.dateComponents([.year, .month, .day], from: date)
        guard roundTrip.year == year, roundTrip.month == month, roundTrip.day == day else {
            return nil
        }
        let formatter = DateFormatter()
        formatter.locale = FiveLocale.westernDigits(for: language.locale)
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("d MMM y")
        return formatter.string(from: date)
    }

    /// A nonnegative whole-day duration. Preserve signed or fractional *balances* separately;
    /// a malformed or unavailable value must never become a count of zero.
    public static func dayCount(_ count: Int, language: FiveAppLanguage) -> String? {
        guard count >= 0 else {
            return nil
        }
        let category = pluralCategory(count: count, language: language)
        let number = FiveLocale.formatInteger(count, locale: language.locale)
        let template = text("leave.dayCount.\(category)", language: language)
        return template.replacingOccurrences(of: "%@", with: number)
    }

    static func pluralCategory(count: Int, language: FiveAppLanguage) -> String {
        if language == .english {
            return count == 1 ? "one" : "other"
        }
        switch count {
        case 0:
            return "zero"
        case 1:
            return "one"
        case 2:
            return "two"
        default:
            switch count % 100 {
            case 3 ... 10: return "few"
            case 11 ... 99: return "many"
            default: return "other"
            }
        }
    }

    /// Display-only isolation of a known LTR identifier in mixed-direction text.
    /// Never apply the formatting to stored data or requests.
    public static func isolateLTR(_ value: String) -> String {
        "\u{2066}\(value)\u{2069}"
    }
}

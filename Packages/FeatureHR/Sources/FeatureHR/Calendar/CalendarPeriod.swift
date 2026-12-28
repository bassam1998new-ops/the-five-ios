import CoreNetwork
import DesignSystem
import Foundation

enum CalendarSpan: String, CaseIterable {
    case week, month
}

/// The days on screen, counted on the workplace calendar. A week starts on Sunday.
struct CalendarPeriod: Equatable {
    var span: CalendarSpan
    var anchor: Date

    var calendar: Calendar {
        var calendar = WorkplaceTime.calendar
        calendar.firstWeekday = 1
        return calendar
    }

    var interval: DateInterval {
        calendar.dateInterval(of: span == .week ? .weekOfYear : .month, for: anchor)
            ?? DateInterval(start: anchor, duration: 86400)
    }

    func moved(by step: Int) -> CalendarPeriod {
        let next = calendar.date(byAdding: span == .week ? .weekOfYear : .month, value: step, to: interval.start)
        return CalendarPeriod(span: span, anchor: next ?? anchor)
    }

    func contains(_ date: Date) -> Bool {
        date >= interval.start && date < interval.end
    }

    func title(_ language: FiveAppLanguage) -> String {
        let formatter = DateFormatter()
        formatter.locale = FiveLocale.westernDigits(for: language.locale)
        formatter.calendar = calendar
        formatter.timeZone = WorkplaceTime.zone
        if span == .month {
            formatter.setLocalizedDateFormatFromTemplate("MMMM y")
            return formatter.string(from: interval.start)
        }
        formatter.setLocalizedDateFormatFromTemplate("d MMM")
        let last = interval.end.addingTimeInterval(-43200)
        return "\(formatter.string(from: interval.start)) – \(formatter.string(from: last))"
    }
}

/// The visible dates of a Gregorian Cairo month. Empty cells complete weeks but are never selectable.
struct CalendarMonthLayout {
    let slots: [Date?]

    init(period: CalendarPeriod) {
        let calendar = period.calendar
        let month = CalendarPeriod(span: .month, anchor: period.anchor)
        let parts = calendar.dateComponents([.year, .month], from: month.interval.start)
        let dayRange = calendar.range(of: .day, in: .month, for: month.anchor) ?? 1 ..< 1
        let dates = dayRange.compactMap { day in
            calendar.date(from: DateComponents(year: parts.year, month: parts.month, day: day, hour: 12))
        }
        // Use civil dates at noon, not 24-hour arithmetic across Cairo clock changes.
        let leading = dates.first.map { (calendar.component(.weekday, from: $0) - calendar.firstWeekday + 7) % 7 } ?? 0
        let trailing = (7 - (leading + dates.count) % 7) % 7
        slots = [Date?](repeating: nil, count: leading) + dates.map(Optional.some) +
            [Date?](repeating: nil, count: trailing)
    }

    var dates: [Date] {
        slots.compactMap(\.self)
    }
}

extension CalendarPeriod {
    func weekdayLabels(_ language: FiveAppLanguage) -> [String] {
        let formatter = DateFormatter()
        formatter.locale = FiveLocale.westernDigits(for: language.locale)
        formatter.calendar = calendar
        formatter.timeZone = WorkplaceTime.zone
        return formatter.veryShortStandaloneWeekdaySymbols
    }

    func dayLabel(_ date: Date, _ language: FiveAppLanguage) -> String {
        let formatter = DateFormatter()
        formatter.locale = FiveLocale.westernDigits(for: language.locale)
        formatter.calendar = calendar
        formatter.timeZone = WorkplaceTime.zone
        formatter.setLocalizedDateFormatFromTemplate("EEEE d MMMM y")
        return formatter.string(from: date)
    }
}

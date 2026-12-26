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

    private var calendar: Calendar {
        var calendar = WorkplaceTime.calendar
        calendar.firstWeekday = 1
        return calendar
    }

    var interval: DateInterval {
        calendar.dateInterval(of: span == .week ? .weekOfYear : .month, for: anchor)
            ?? DateInterval(start: anchor, duration: 86400)
    }

    func moved(by step: Int) -> CalendarPeriod {
        let next = calendar.date(byAdding: span == .week ? .weekOfYear : .month, value: step, to: anchor)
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

#if DEBUG
import Foundation

struct TakeoverSampleLeaveRequest: Identifiable {
    let id: Int
    let type: String
    let start: Date
    let end: Date
    let days: Int
    let status: FiveStatusKind
    let note: String
}

struct TakeoverLeaveSampleData {
    private struct SampleDates {
        let month: Int
        let start: Int
        let end: Int

        init(_ month: Int, _ start: Int, _ end: Int) {
            self.month = month
            self.start = start
            self.end = end
        }
    }

    let arabic: Bool

    var locale: Locale {
        Locale(identifier: arabic ? "ar_SA" : "en_US")
    }

    var requests: [TakeoverSampleLeaveRequest] {
        let annual = localized("Annual leave", "إجازة سنوية")
        let sick = localized("Sick leave", "إجازة مرضية")
        let family = localized("Personal leave", "إجازة شخصية")
        return [
            request(1, annual, .init(12, 27, 29), .pending, localized("Family visit", "زيارة العائلة")),
            request(2, sick, .init(12, 14, 14), .approved, localized("Medical appointment", "موعد طبي")),
            request(3, annual, .init(11, 18, 19), .approved, localized("Personal plans", "خطط شخصية")),
            request(4, family, .init(11, 2, 2), .rejected, localized("Personal errand", "مشوار شخصي")),
            request(5, annual, .init(10, 11, 13), .approved, localized("Family holiday", "عطلة عائلية")),
            request(6, annual, .init(9, 6, 8), .approved, localized("Vacation", "عطلة")),
        ]
    }

    func dayCount(_ count: Int) -> String {
        let number = FiveLocale.formatInteger(count, locale: locale)
        if arabic {
            switch count {
            case 1: return "\(number) يوم"
            case 2: return "\(number) يوم"
            case 3 ... 10: return "\(number) أيام"
            default: return "\(number) يومًا"
            }
        }
        return "\(number) \(count == 1 ? "day" : "days")"
    }

    func date(_ value: Date) -> String {
        FiveLocale.formatDate(value, locale: locale, template: "MMMd")
    }

    func fullDate(_ value: Date) -> String {
        FiveLocale.formatDate(value, locale: locale, template: "yMMMd")
    }

    func dateRange(_ request: TakeoverSampleLeaveRequest) -> String {
        if request.start == request.end {
            return date(request.start)
        }
        return "\(date(request.start)) – \(date(request.end))"
    }

    private func localized(_ english: String, _ arabicText: String) -> String {
        arabic ? arabicText : english
    }

    private func request(
        _ id: Int,
        _ type: String,
        _ dates: SampleDates,
        _ status: FiveStatusKind,
        _ note: String
    ) -> TakeoverSampleLeaveRequest {
        TakeoverSampleLeaveRequest(
            id: id,
            type: type,
            start: sampleDate(dates.month, dates.start),
            end: sampleDate(dates.month, dates.end),
            days: dates.end - dates.start + 1,
            status: status,
            note: note
        )
    }

    private func sampleDate(_ month: Int, _ day: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12))
            ?? Date(timeIntervalSince1970: 0)
    }
}
#endif

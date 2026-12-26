import CoreNetwork
import DesignSystem
import Foundation

struct ApprovalsCopy {
    let language: FiveAppLanguage

    func callAsFunction(_ key: String) -> String {
        FiveFeatureLocalization.text(key, language: language, table: "Approvals")
    }

    func format(_ key: String, _ values: String...) -> String {
        String(format: callAsFunction(key), arguments: values.map { $0 as CVarArg })
    }

    func number(_ value: Int) -> String {
        FiveLocale.formatInteger(value, locale: language.locale)
    }

    /// Whole and fractional day counts. A fraction takes the general plural form.
    func days(_ value: Decimal) -> String {
        let text = NSDecimalNumber(decimal: value).stringValue
        let category = Int(text).map { FiveLocalization.pluralCategory(count: $0, language: language) } ?? "other"
        return callAsFunction("days.\(category)").replacingOccurrences(of: "%@", with: text)
    }

    func waiting(_ count: Int) -> String {
        let category = FiveLocalization.pluralCategory(count: count, language: language)
        return callAsFunction("home.waiting.\(category)").replacingOccurrences(of: "%@", with: number(count))
    }

    func day(_ iso: String) -> String {
        FiveLocalization.dateOnly(iso, language: language) ?? iso
    }

    func range(_ start: String, _ end: String) -> String {
        start == end ? day(start) : "\(day(start)) – \(day(end))"
    }

    /// An instant, in this device's time zone because the server names none for it.
    func received(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = FiveLocale.westernDigits(for: language.locale)
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    /// `YYYY-MM` as a month name and year.
    func month(_ period: String) -> String {
        let parser = Date.ISO8601FormatStyle().year().month().day()
        guard let date = try? parser.parse(period + "-01") else { return period }
        let formatter = DateFormatter()
        formatter.locale = FiveLocale.westernDigits(for: language.locale)
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .gmt
        formatter.setLocalizedDateFormatFromTemplate("MMMM y")
        return formatter.string(from: date)
    }

    /// The words the person used when asking.
    var requests: WorkCopy {
        WorkCopy(language: language, table: "Requests")
    }

    func name(_ item: ApprovalItem) -> String {
        item.personName ?? callAsFunction("row.unnamed")
    }

    func kind(_ item: ApprovalItem) -> String {
        switch item {
        case let .leave(request): request.leaveTypeName ?? callAsFunction("kind.leave")
        case .correction: callAsFunction("kind.attendance")
        case let .details(request): requests("field.\(request.field.rawValue)")
        case let .service(request): request.title(requests)
        case .payslipQuestion: callAsFunction("question.title")
        }
    }

    func summary(_ item: ApprovalItem) -> String {
        switch item {
        case let .leave(request):
            "\(days(request.workdays)) · \(range(request.startDate, request.endDate))"
        case let .correction(request):
            "\(punch(request.punch)) · \(day(request.date)) · \(time(request.time))"
        case let .details(request):
            request.value
        case let .service(request):
            range(request.startDay, request.endDay)
        case let .payslipQuestion(question):
            [
                month(question.period),
                question.category.map {
                    PayslipsCopy(language: language).text("problem.category.\($0.rawValue)")
                },
            ].compactMap(\.self).joined(separator: " · ")
        }
    }

    /// The company's own clock reading, written like every other time in the app.
    func time(_ clock: String) -> String {
        guard let date = WorkplaceTime.instant(day: "2026-01-01", clock: clock) else { return clock }
        let formatter = DateFormatter()
        formatter.locale = FiveLocale.westernDigits(for: language.locale)
        formatter.timeZone = WorkplaceTime.calendar.timeZone
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    func punch(_ punch: WaitingCorrection.Punch) -> String {
        callAsFunction("punch.\(punch.rawValue)")
    }

    func status(_ status: TeamLeaveRequest.Status) -> String {
        callAsFunction("status.\(status.rawValue)")
    }
}

extension TeamLeaveRequest.Status {
    var badge: FiveStatusKind {
        switch self {
        case .pending, .moreInfo: .pending
        case .approved: .approved
        case .rejected: .rejected
        case .cancelled: .draft
        }
    }
}

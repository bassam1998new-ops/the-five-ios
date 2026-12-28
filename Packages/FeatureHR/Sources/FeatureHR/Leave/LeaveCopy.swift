import CoreNetwork
import DesignSystem
import Foundation

struct LeaveCopy {
    let language: FiveAppLanguage

    func text(_ key: String) -> String {
        FiveFeatureLocalization.text(key, language: language, table: "Leave")
    }

    /// Replaces each `%@` in order.
    func text(_ key: String, _ values: String...) -> String {
        values.reduce(text(key)) { sentence, value in
            guard let range = sentence.range(of: "%@") else { return sentence }
            return sentence.replacingCharacters(in: range, with: value)
        }
    }

    func number(_ value: Decimal) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 2
        return formatter.string(from: NSDecimalNumber(decimal: value)) ?? "\(value)"
    }

    /// "1 day", "3 days", with the Arabic forms. Part days read as "several".
    func days(_ value: Decimal) -> String {
        let whole = Int(exactly: NSDecimalNumber(decimal: value).doubleValue)
        let category = whole.map { FiveLocalization.pluralCategory(count: abs($0), language: language) }
            ?? (language == .arabic ? "few" : "other")
        return text("days.\(category)", number(value))
    }

    func day(_ key: String) -> String {
        FiveLocalization.dateOnly(key, language: language) ?? key
    }

    func range(_ start: String, _ end: String) -> String {
        start == end ? day(start) : "\(day(start)) – \(day(end))"
    }

    /// The day of an instant in the company's time zone.
    func day(of instant: Date) -> String {
        day(LeaveDay.today(now: instant).key)
    }

    func status(_ status: LeaveStatus) -> String {
        text("status.\(status.rawValue)")
    }

    func badge(_ status: LeaveStatus) -> FiveStatusKind {
        switch status {
        case .pending, .moreInfo: .pending
        case .approved: .approved
        case .rejected: .rejected
        case .cancelled: .draft
        }
    }

    func typeName(_ request: LeaveRequest) -> String {
        request.typeName ?? text("type.unknown")
    }

    /// The second line of a request row.
    func rowDetail(_ request: LeaveRequest) -> String {
        switch request.status {
        case .pending: text("row.sent", days(request.workdays), day(of: request.createdAt))
        case .moreInfo: text("row.moreInfo")
        case .rejected where request.decisionNote != nil: text("row.note", days(request.workdays))
        default: days(request.workdays)
        }
    }
}

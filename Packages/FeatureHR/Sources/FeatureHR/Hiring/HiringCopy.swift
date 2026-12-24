import CoreNetwork
import DesignSystem
import Foundation

struct HiringCopy {
    let language: FiveAppLanguage

    func callAsFunction(_ key: String) -> String {
        FiveFeatureLocalization.text(key, language: language, table: "Hiring")
    }

    func format(_ key: String, _ values: String...) -> String {
        String(format: callAsFunction(key), arguments: values.map { $0 as CVarArg })
    }

    func number(_ value: Int) -> String {
        FiveLocale.formatInteger(value, locale: language.locale)
    }

    func plural(_ key: String, _ count: Int) -> String {
        let category = FiveLocalization.pluralCategory(count: count, language: language)
        return callAsFunction("\(key).\(category)").replacingOccurrences(of: "%@", with: number(count))
    }

    /// The server names no currency, so none is shown.
    func amount(_ value: Decimal) -> String {
        let formatter = NumberFormatter()
        formatter.locale = FiveLocale.westernDigits(for: language.locale)
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 2
        let text = formatter.string(from: NSDecimalNumber(decimal: value)) ?? "\(value)"
        return FiveLocalization.isolateLTR(text)
    }

    func salary(_ low: Decimal?, _ high: Decimal?) -> String? {
        switch (low, high) {
        case let (low?, high?): format("salary.range", amount(low), amount(high))
        case let (low?, nil): format("salary.from", amount(low))
        case let (nil, high?): format("salary.upTo", amount(high))
        case (nil, nil): nil
        }
    }

    func day(_ iso: String) -> String {
        FiveLocalization.dateOnly(iso, language: language) ?? iso
    }

    /// An instant on the workplace clock.
    func date(_ date: Date, time: Bool = false, zone: TimeZone = WorkplaceTime.zone) -> String {
        let formatter = DateFormatter()
        formatter.locale = FiveLocale.westernDigits(for: language.locale)
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = zone
        formatter.dateStyle = .medium
        formatter.timeStyle = time ? .short : .none
        return formatter.string(from: date)
    }

    func when(_ date: Date?) -> String {
        date.map { format("time.cairo", self.date($0, time: true)) } ?? callAsFunction("interview.noTime")
    }

    func stage(_ stage: HiringStage) -> String {
        if case .other = stage {
            return callAsFunction("stage.other")
        }
        return callAsFunction("stage.\(stage.wireValue)")
    }

    func priority(_ priority: HiringRole.Priority) -> String {
        callAsFunction("priority.\(priority.rawValue)")
    }

    func status(_ status: HiringRole.Status) -> String {
        callAsFunction("role.status.\(status.rawValue)")
    }

    func kind(_ kind: HiringInterview.Kind) -> String {
        if case .other = kind {
            return callAsFunction("kind.other")
        }
        return callAsFunction("kind.\(kind.wireValue)")
    }

    func status(_ status: HiringInterview.Status) -> String {
        let key = switch status {
        case .proposed: "proposed"
        case .scheduled: "scheduled"
        case .completed: "completed"
        case .cancelled: "cancelled"
        case .noShow: "no_show"
        case .other: "other"
        }
        return callAsFunction("interview.status.\(key)")
    }

    /// The channel names the server stores are English; an unknown one is shown as it is.
    func channel(_ channel: String) -> String {
        let key = "channel." + channel.lowercased().replacingOccurrences(of: " ", with: "_")
        let text = callAsFunction(key)
        return text == key ? channel : text
    }

    func linkStatus(_ status: String) -> String {
        ["active", "paused", "archived"].contains(status)
            ? callAsFunction("link.status.\(status)") : callAsFunction("link.status.other")
    }
}

extension HiringRole.Status {
    var badge: FiveStatusKind {
        switch self {
        case .open: .approved
        case .placed: .pending
        case .archived: .draft
        }
    }
}

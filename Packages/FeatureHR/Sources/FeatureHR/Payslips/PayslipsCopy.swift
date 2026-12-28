import CoreNetwork
import DesignSystem
import Foundation
import Observation

/// Whether amounts are covered. Kept in memory only, and shared by every page until the app quits.
@MainActor
@Observable
public final class AmountPrivacy {
    public static let shared = AmountPrivacy()
    public var isHidden = false

    public init() {}
}

struct PayslipsCopy {
    let language: FiveAppLanguage

    func text(_ key: String) -> String {
        FiveFeatureLocalization.text(key, language: language, table: "Payslips")
    }

    func text(_ key: String, _ value: String) -> String {
        text(key).replacingOccurrences(of: "%@", with: value)
    }

    func count(_ used: Int, of limit: Int) -> String {
        text("problem.count")
            .replacingOccurrences(of: "%1$@", with: "\(used)")
            .replacingOccurrences(of: "%2$@", with: "\(limit)")
    }

    /// Two decimals at least, more when the server sends more, in Western digits.
    func money(_ amount: Decimal, currency: String) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = max(2, -amount.exponent)
        let number = formatter.string(from: NSDecimalNumber(decimal: amount)) ?? "\(amount)"
        return "\u{2066}\(number) \(currency)\u{2069}"
    }

    func month(_ period: String) -> String {
        guard let day = LeaveDay("\(period)-01") else { return period }
        let formatter = DateFormatter()
        formatter.locale = FiveLocale.westernDigits(for: language.locale)
        formatter.calendar = LeaveDay.calendar
        formatter.timeZone = .gmt
        formatter.setLocalizedDateFormatFromTemplate("MMMM y")
        return formatter.string(from: day.date)
    }

    func status(_ paid: PayslipPaidDate?) -> String {
        let key: String? = switch paid {
        case let .day(day): day
        case let .instant(instant): LeaveDay.today(now: instant).key
        case nil: nil
        }
        guard let key else { return text("status.available") }
        return text("status.paid", FiveLocalization.dateOnly(key, language: language) ?? key)
    }

    func method(_ method: PayslipPaymentMethod) -> String {
        switch method {
        case .bank: text("method.bank")
        case .cash: text("method.cash")
        case .wallet: text("method.wallet")
        case .card: text("method.card")
        case .instapay: text("method.instapay")
        case .other: text("method.other")
        }
    }
}

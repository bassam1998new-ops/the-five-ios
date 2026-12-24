import CoreNetwork
import DesignSystem
import Foundation

/// How close a document is to lapsing, counted in workplace days.
enum DocumentExpiry: Equatable {
    case none, valid
    case expiring(days: Int)
    case expired

    static let warningDays = 30

    static func of(_ expiryDay: String?, today: String) -> DocumentExpiry {
        guard let expiryDay, let end = WorkplaceTime.noon(of: expiryDay), let start = WorkplaceTime.noon(of: today),
              let days = WorkplaceTime.calendar.dateComponents([.day], from: start, to: end).day
        else { return .none }
        if days < 0 {
            return .expired
        }
        return days <= warningDays ? .expiring(days: days) : .valid
    }
}

struct DocumentsCopy {
    let language: FiveAppLanguage

    func callAsFunction(_ key: String) -> String {
        FiveFeatureLocalization.text(key, language: language, table: "Documents")
    }

    func kind(_ kind: DocumentKind) -> String {
        if case .unknown = kind {
            return self("type.other")
        }
        return self("type.\(kind.wireValue)")
    }

    func day(_ key: String) -> String {
        FiveLocalization.dateOnly(key, language: language) ?? key
    }

    func status(_ expiry: DocumentExpiry) -> String {
        switch expiry {
        case .none: self("status.none")
        case .valid: self("status.valid")
        case .expiring: self("status.expiring")
        case .expired: self("status.expired")
        }
    }

    /// The expiry line of a row. Nil when the document never expires.
    func expiryLine(_ day: String?, expiry: DocumentExpiry) -> String? {
        guard let day else { return nil }
        switch expiry {
        case .none: return nil
        case .valid: return self("expires.on").replacingOccurrences(of: "%@", with: self.day(day))
        case .expired: return self("expired.on").replacingOccurrences(of: "%@", with: self.day(day))
        case let .expiring(days):
            if days == 0 {
                return self("expires.today")
            }
            let category = FiveLocalization.pluralCategory(count: days, language: language)
            return self("expiresIn.\(category)").replacingOccurrences(
                of: "%@", with: FiveLocale.formatInteger(days, locale: language.locale)
            )
        }
    }
}

import CoreNetwork
import DesignSystem
import Foundation

enum AccountCopy {
    static func text(_ key: String, _ language: FiveAppLanguage) -> String {
        FiveFeatureLocalization.text(key, language: language, table: "Account")
    }

    static func format(_ key: String, _ language: FiveAppLanguage, _ values: String...) -> String {
        let template = text(key, language)
        if values.count == 1 {
            return template.replacingOccurrences(of: "%@", with: values[0])
        }
        return values.enumerated().reduce(template) { result, value in
            result.replacingOccurrences(of: "%\(value.offset + 1)$@", with: value.element)
        }
    }

    static func paymentMethod(_ method: AccountProfile.PaymentMethod, _ language: FiveAppLanguage) -> String {
        let key = switch method {
        case .bank: "bank"
        case .cash: "cash"
        case .wallet: "wallet"
        case .card: "card"
        case .instapay: "instapay"
        case .other: "other"
        }
        return text("pay.method.\(key)", language)
    }

    /// The words for one server category. A category this build does not know still gets a line.
    static func deletionItem(_ group: String, _ key: String, _ language: FiveAppLanguage) -> String {
        let full = "delete.\(group).\(key)"
        let value = text(full, language)
        return value == full ? text("delete.\(group).other", language) : value
    }

    /// Instants are shown in the company's time zone.
    static func dateTime(_ date: Date, _ language: FiveAppLanguage) -> String {
        let formatter = DateFormatter()
        formatter.locale = FiveLocale.westernDigits(for: language.locale)
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(identifier: "Africa/Cairo") ?? .gmt
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    static func deviceName(_ userAgent: String?, _ language: FiveAppLanguage) -> String {
        let agent = userAgent ?? ""
        let browser = first(agent, [
            ("Edge", #"Edg(A|iOS)?/"#), ("Opera", #"(OPR|Opera)/"#), ("Firefox", #"(Firefox|FxiOS)/"#),
            ("Chrome", #"(Chrome|CriOS)/"#), ("Safari", #"Safari/"#),
        ])
        let system = first(agent, [
            ("iOS", "iPhone|iPad|iPod"), ("Android", "Android"), ("Windows", "Windows NT"), ("ChromeOS", "CrOS"),
            ("macOS", "Macintosh"), ("Linux", "X11.*Linux|Linux.*X11"),
        ])
        if let browser, let system {
            return format("devices.on", language, browser, system)
        }
        return browser ?? system ?? text("devices.fallback", language)
    }

    private static func first(_ agent: String, _ rules: [(String, String)]) -> String? {
        rules.first { agent.range(of: $0.1, options: [.regularExpression, .caseInsensitive]) != nil }?.0
    }
}

/// The same rules the server applies, so most mistakes are caught before a send.
enum AccountInput {
    static let phoneLimit = 32
    static let nameLimit = 80

    /// Arabic and Persian digits typed on an Arabic keyboard are sent as `0-9`.
    static func normalized(_ value: String) -> String {
        let scalars = value.unicodeScalars.map { scalar -> Character in
            switch scalar.value {
            case 0x0660 ... 0x0669: Character(String(scalar.value - 0x0660))
            case 0x06F0 ... 0x06F9: Character(String(scalar.value - 0x06F0))
            default: Character(scalar)
            }
        }
        return String(scalars).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func isPhone(_ value: String) -> Bool {
        let allowed = Set("+()-. 0123456789")
        let digits = value.filter { "0123456789".contains($0) }.count
        return value.count <= phoneLimit && value.allSatisfy(allowed.contains) && (7 ... 15).contains(digits)
    }

    static func isName(_ value: String) -> Bool {
        !value.isEmpty && value.count <= nameLimit
    }
}

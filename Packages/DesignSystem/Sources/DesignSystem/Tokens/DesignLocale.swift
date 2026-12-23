import Foundation

public enum DesignLocale {
    public static let westernNumbering = Locale.NumberingSystem("latn")

    public static func english() -> Locale {
        locale(identifier: "en")
    }

    public static func arabic() -> Locale {
        locale(identifier: "ar")
    }

    public static func locale(identifier: String) -> Locale {
        var components = Locale.Components(identifier: identifier)
        components.numberingSystem = westernNumbering
        return Locale(components: components)
    }

    public static func decimalFormatter(locale: Locale) -> NumberFormatter {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        return formatter
    }

    public static func dateFormatter(locale: Locale) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }

    public static func containsOnlyWesternDigits(_ text: String) -> Bool {
        let eastern = CharacterSet(charactersIn: "٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹")
        return text.unicodeScalars.allSatisfy { scalar in
            !eastern.contains(scalar)
        }
    }
}

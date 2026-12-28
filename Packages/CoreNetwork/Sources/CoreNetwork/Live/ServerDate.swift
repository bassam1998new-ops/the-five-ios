import Foundation

/// The two time shapes the server sends: a calendar day, and a real instant. They never mix.
public enum ServerDate {
    /// Date-only keys are Gregorian calendar dates, never timestamps shifted by the device time zone.
    public static func isDay(_ value: String) -> Bool {
        guard value.range(of: #"^[0-9]{4}-[0-9]{2}-[0-9]{2}$"#, options: .regularExpression) != nil else {
            return false
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .gmt
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        guard let date = formatter.date(from: value) else { return false }
        return formatter.string(from: date) == value
    }

    public static func isMonth(_ value: String) -> Bool {
        isDay(value + "-01")
    }

    public static func isYear(_ value: String) -> Bool {
        isDay(value + "-01-01")
    }

    /// Actual instant only. A malformed or timezone-less value is not guessed.
    public static func instant(_ value: String?) -> Date? {
        guard let value,
              value.range(
                  of: #"^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]+)?(Z|[+-][0-9]{2}:[0-9]{2})$"#,
                  options: .regularExpression
              ) != nil,
              isDay(String(value.prefix(10)))
        else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: value) {
            return date
        }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: value)
    }
}

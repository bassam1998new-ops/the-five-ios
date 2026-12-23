import Foundation

public enum ObservabilitySanitizer: Sendable {
    public static let redacted = "[REDACTED]"

    public static func sanitize(_ value: String) -> String {
        var sanitized = stripQuery(from: value)
        sanitized = replaceMatches(in: sanitized, pattern: bearerPattern)
        sanitized = replaceMatches(in: sanitized, pattern: jwtPattern)
        sanitized = replaceMatches(in: sanitized, pattern: emailPattern)
        return sanitized
    }

    public static func sanitize(metadata: [String: String]) -> [String: String] {
        var sanitized: [String: String] = [:]
        sanitized.reserveCapacity(metadata.count)
        for (key, value) in metadata {
            if isSensitiveKey(key) {
                sanitized[key] = redacted
            } else {
                sanitized[key] = sanitize(value)
            }
        }
        return sanitized
    }

    public static func sanitize(path: String) -> String {
        stripQuery(from: path)
    }

    private static let sensitiveKeyFragments = [
        "authorization",
        "bearer",
        "cookie",
        "set-cookie",
        "token",
        "secret",
        "password",
        "api-key",
        "apikey",
        "x-api-key",
        "dsn",
        "email",
        "phone",
        "ssn",
        "national_id",
        "face",
        "liveness",
        "biometric",
    ]

    private static var bearerPattern: String {
        "(?i)\\bbearer\\s+\\S+"
    }

    private static var jwtPattern: String {
        "\\beyJ[A-Za-z0-9_-]*\\.[A-Za-z0-9_-]+\\.[A-Za-z0-9_-]+\\b"
    }

    private static var emailPattern: String {
        "[A-Za-z0-9._%+-]+" + "@" + "[A-Za-z0-9.-]+" + "\\." + "[A-Za-z]{2,}"
    }

    private static func isSensitiveKey(_ key: String) -> Bool {
        let lowered = key.lowercased()
        return sensitiveKeyFragments.contains { fragment in
            lowered.contains(fragment)
        }
    }

    private static func stripQuery(from value: String) -> String {
        if let components = URLComponents(string: value), components.query != nil {
            var stripped = components
            stripped.query = nil
            stripped.fragment = nil
            if let rebuilt = stripped.string {
                return rebuilt
            }
        }
        if value.contains("?"), value.hasPrefix("/") || value.contains("://") {
            if let index = value.firstIndex(of: "?") {
                return String(value[..<index])
            }
        }
        return value
    }

    private static func replaceMatches(in value: String, pattern: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return value
        }
        let range = NSRange(value.startIndex ..< value.endIndex, in: value)
        return regex.stringByReplacingMatches(
            in: value,
            range: range,
            withTemplate: redacted
        )
    }
}

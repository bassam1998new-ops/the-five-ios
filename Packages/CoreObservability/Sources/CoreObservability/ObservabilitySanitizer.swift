import Foundation

public enum ObservabilitySanitizer: Sendable {
    public static let redacted = "[REDACTED]"

    public static func sanitize(_ value: String) -> String {
        var sanitized = stripQueryAndFragment(from: value)
        sanitized = redactOpaquePathTokens(in: sanitized)
        sanitized = redactSensitiveQueryItems(in: sanitized)
        sanitized = replace(sanitized, regex: bearerRegex)
        sanitized = replace(sanitized, regex: basicRegex)
        sanitized = replace(sanitized, regex: cookieHeaderRegex)
        sanitized = replace(sanitized, regex: setCookieHeaderRegex)
        sanitized = replace(sanitized, regex: jsonSecretRegex)
        sanitized = replace(sanitized, regex: inlineSecretRegex)
        sanitized = replace(sanitized, regex: headerSecretRegex)
        sanitized = replace(sanitized, regex: authTokenHeaderRegex)
        sanitized = replace(sanitized, regex: fragmentTokenRegex)
        sanitized = redactJWTs(in: sanitized)
        sanitized = redactEmails(in: sanitized)
        sanitized = redactEncodedEmails(in: sanitized)
        sanitized = redactGPSPairs(in: sanitized)
        sanitized = replace(sanitized, regex: gpsKeyValueRegex)
        sanitized = replace(sanitized, regex: internationalPhoneRegex)
        sanitized = replace(sanitized, regex: parenthesizedPhoneRegex)
        sanitized = redactSeparatedPhones(in: sanitized)
        sanitized = replace(sanitized, regex: egyptianMobileRegex)
        sanitized = replace(sanitized, regex: nationalIdRegex)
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
        redactOpaquePathTokens(in: stripQueryAndFragment(from: path))
    }

    private static let sensitiveTokens: Set<String> = [
        "authorization",
        "auth",
        "bearer",
        "cookie",
        "token",
        "secret",
        "password",
        "pwd",
        "otp",
        "pin",
        "csrf",
        "credential",
        "dsn",
        "email",
        "phone",
        "mobile",
        "ssn",
        "face",
        "liveness",
        "biometric",
        "latitude",
        "longitude",
        "gps",
        "lat",
        "lng",
        "coords",
        "apikey",
        "session",
    ]

    private static let bearerRegex = compiled(#"(?i)\bbearer\s+\S+"#)
    private static let basicRegex = compiled(
        #"(?i)\bbasic\s+(?:[A-Za-z0-9+/]{16,}={0,2}|[A-Za-z0-9+/]*[0-9+/=][A-Za-z0-9+/=]*)"#
    )
    private static let cookieHeaderRegex = compiled(#"(?i)\bcookie\s*:\s*[^\r\n]+"#)
    private static let setCookieHeaderRegex = compiled(#"(?i)\bset-cookie\s*:\s*[^\r\n]+"#)
    private static let jsonSecretRegex = compiled(
        #"(?i)(?:"|')?(?:password|token|api[_-]?key|apikey|client_secret|secret|csrf|"#
            + #"otp|pin|credential|access_token|refresh_token|auth|cookie|set-cookie|"#
            + #"session(?:[_-]?(?:id|token))?)(?:"|')?\s*:\s*(?:"[^"]*"|'[^']*')"#
    )
    private static let inlineSecretRegex = compiled(
        #"(?i)(?:"|')?\b(?:access_token|refresh_token|api[_-]?key|apikey|client_secret|"#
            + #"password|pwd|secret|token|session(?:[_-]?(?:id|token))?|auth(?:orization)?|"#
            + #"otp|pin)\b(?:"|')?\s*[=:]\s*(?:"[^"]*"|'[^']*'|[^\s&]+)"#
    )
    private static let headerSecretRegex = compiled(
        #"(?i)\b(?:x-api-key|api[_-]?key|apikey|session(?:[_-]?(?:id|token))?|"#
            + #"auth(?:orization)?|otp|pin)\s*[:=]\s*(?:"[^"]*"|'[^']*'|[^\s&;,]+)"#
    )
    private static let authTokenHeaderRegex = compiled(#"(?i)\bx-auth-token\s*:\s*\S+"#)
    private static let fragmentTokenRegex = compiled(#"(?i)#(?:access_token|id_token|token)=[^\s&]+"#)
    private static let gpsKeyValueRegex = compiled(
        #"(?i)(?:"|')?\b(?:latitude|longitude|coords|lat|lng|lon)\b(?:"|')?"#
            + #"\s*(?:[=:]\s*|\s+)-?\d+(?:\.\d+)?"#
    )
    private static let internationalPhoneRegex = compiled(#"\+\d[\d\s().-]{6,18}\d"#)
    private static let parenthesizedPhoneRegex = compiled(#"\(\d{3}\)\s*\d{3}[-.\s]\d{4}"#)
    private static let egyptianMobileRegex = compiled(#"\b01[0125]\d{8}\b"#)
    private static let nationalIdRegex = compiled(#"\b\d{14}\b"#)

    private static func compiled(_ pattern: String) -> NSRegularExpression {
        do {
            return try NSRegularExpression(pattern: pattern)
        } catch {
            preconditionFailure("Invalid sanitizer pattern")
        }
    }

    private static func isSensitiveKey(_ key: String) -> Bool {
        let tokens = keyTokens(key)
        if tokens.contains(where: { sensitiveTokens.contains($0) }) {
            return true
        }
        if tokens.contains("api"), tokens.contains("key") {
            return true
        }
        if tokens.contains("session"), tokens.contains("id") {
            return true
        }
        if tokens.contains("national"), tokens.contains("id") {
            return true
        }
        return false
    }

    private static func keyTokens(_ key: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        let characters = Array(key)
        for index in characters.indices {
            let character = characters[index]
            if character.isLetter == false, character.isNumber == false {
                if current.isEmpty == false {
                    tokens.append(current.lowercased())
                    current = ""
                }
                continue
            }
            if character.isUppercase, current.isEmpty == false {
                let previous = characters[index - 1]
                let nextIsLowercase = index + 1 < characters.count && characters[index + 1].isLowercase
                let shouldSplit = previous.isLowercase || previous.isNumber
                    || (previous.isUppercase && nextIsLowercase)
                if shouldSplit {
                    tokens.append(current.lowercased())
                    current = ""
                }
            }
            current.append(character)
        }
        if current.isEmpty == false {
            tokens.append(current.lowercased())
        }
        return tokens
    }

    static func replace(_ value: String, regex: NSRegularExpression) -> String {
        let range = NSRange(value.startIndex ..< value.endIndex, in: value)
        return regex.stringByReplacingMatches(
            in: value,
            range: range,
            withTemplate: redacted
        )
    }
}

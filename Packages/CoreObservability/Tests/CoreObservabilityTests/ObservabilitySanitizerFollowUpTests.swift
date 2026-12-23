import CoreObservability
import Testing

struct ObservabilitySanitizerFollowUpTests {
    @Test(
        arguments: zip(
            ["cookie", "set-cookie", "csrf", "credential", "password", "token"],
            [
                "secret-cookie",
                "secret-set-cookie",
                "secret-csrf",
                "secret-credential",
                "secret-password",
                "secret-token",
            ]
        )
    )
    func redactsSingleQuotedJSONSecretKeys(_ key: String, _ secret: String) {
        let sanitized = ObservabilitySanitizer.sanitize("'\(key)': '\(secret)'")
        #expect(sanitized.contains(secret) == false)
        #expect(sanitized.contains(ObservabilitySanitizer.redacted))
    }

    @Test(
        arguments: [
            "lat 30.0444 lng 31.2357",
            "lat: 30.0444",
            "lng=31.2357",
            "lon 31.2357",
            "lon: 31.2357",
            "latitude 30.0444",
            "longitude=31.2357",
            "'lat': 30.0444",
            "'lng': 31.2357",
            "\"lat\": 30.0444",
            "\"lng\": 31.2357",
            "'latitude': 30.0444",
            "\"longitude\": 31.2357",
        ]
    )
    func redactsLabeledCoordinateValues(_ sample: String) {
        let sanitized = ObservabilitySanitizer.sanitize(sample)
        #expect(sanitized.contains("30.0444") == false)
        #expect(sanitized.contains("31.2357") == false)
        #expect(sanitized.contains(ObservabilitySanitizer.redacted))
    }

    @Test(
        arguments: zip(
            [
                "users?foo=SECRET123",
                "api/v1/items?bar=abc",
                "see users?foo=SECRET123 later",
                "GET api/v1/items?bar=abc",
            ],
            ["SECRET123", "bar=abc", "SECRET123", "bar=abc"]
        )
    )
    func stripsArbitraryQueryKeysOnRelativeURLs(_ input: String, _ leaked: String) {
        let sanitized = ObservabilitySanitizer.sanitize(input)
        #expect(sanitized.contains(leaked) == false)
        #expect(ObservabilitySanitizer.sanitize(path: input).contains(leaked) == false)
    }

    @Test(
        arguments: [
            "Why? Because...",
            "Ready? Yes",
            "status? maybe later",
        ]
    )
    func leavesProseQuestionMarksIntact(_ sample: String) {
        #expect(ObservabilitySanitizer.sanitize(sample) == sample)
    }

    @Test func redactsSentenceFinalEmailsAndPreservesWrappers() {
        let email = sampleEmail()
        let encoded = sampleEncodedEmail()
        let redacted = ObservabilitySanitizer.redacted
        #expect(ObservabilitySanitizer.sanitize("mail \(email).") == "mail \(redacted).")
        #expect(ObservabilitySanitizer.sanitize("mail \(encoded).") == "mail \(redacted).")
        #expect(ObservabilitySanitizer.sanitize("\"\(email)\"") == "\"\(redacted)\"")
        #expect(ObservabilitySanitizer.sanitize("'\(email)'") == "'\(redacted)'")
        #expect(ObservabilitySanitizer.sanitize("<\(email)>") == "<\(redacted)>")
        #expect(ObservabilitySanitizer.sanitize("(\(email))") == "(\(redacted))")
        #expect(ObservabilitySanitizer.sanitize("\(email),") == "\(redacted),")
    }

    @Test(
        arguments: [
            "23-12-2026",
            "12-34-5678",
            "10.50, 20.75",
            "10.50 20.75",
            "12.50 8.25",
        ]
    )
    func leavesDatesInvoiceNumbersAndMoneyPairsIntact(_ sample: String) {
        #expect(ObservabilitySanitizer.sanitize(sample) == sample)
    }

    @Test func stillRedactsHighPrecisionUnlabeledGPSPairs() {
        let comma = "30.0444, 31.2357"
        let spaced = "30.0444 31.2357"
        #expect(ObservabilitySanitizer.sanitize(comma) == ObservabilitySanitizer.redacted)
        #expect(ObservabilitySanitizer.sanitize(spaced) == ObservabilitySanitizer.redacted)
    }

    @Test(
        arguments: zip(
            [
                "/reset-password/AbCdEf1234567890AbCdEf12",
                "/verify/0123456789abcdef0123456789abcdef",
                "https://example.invalid/invite/AbCdEf1234567890ZyXwVu98",
                "open /reset-password/AbCdEf1234567890AbCdEf12 now",
            ],
            [
                "AbCdEf1234567890AbCdEf12",
                "0123456789abcdef0123456789abcdef",
                "AbCdEf1234567890ZyXwVu98",
                "AbCdEf1234567890AbCdEf12",
            ]
        )
    )
    func redactsOpaqueURLPathTokens(_ input: String, _ token: String) {
        let sanitized = ObservabilitySanitizer.sanitize(input)
        #expect(sanitized.contains(token) == false)
        #expect(sanitized.contains(ObservabilitySanitizer.redacted))
    }

    @Test(
        arguments: [
            "/employees/attendance-history",
            "/items/550e8400-e29b-41d4-a716-446655440000",
            "/reset-password",
        ]
    )
    func leavesReadableRouteSegmentsIntact(_ sample: String) {
        #expect(ObservabilitySanitizer.sanitize(sample) == sample)
    }

    @Test func redactsParenthesizedUSPhoneNumbers() {
        let phone = "(415) 555-0100"
        let sanitized = ObservabilitySanitizer.sanitize("call \(phone) please")
        #expect(sanitized.contains(phone) == false)
        #expect(sanitized.contains("415") == false)
        #expect(sanitized.contains(ObservabilitySanitizer.redacted))
    }
}

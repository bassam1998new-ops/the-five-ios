import CoreObservability
import Foundation
import Testing

struct ObservabilitySanitizerTests {
    @Test func redactsSensitiveKeysCaseInsensitively() {
        let sanitized = ObservabilitySanitizer.sanitize(
            metadata: [
                "Authorization": "secret-value",
                "Cookie": "session=abc",
                "Set-Cookie": "session=abc",
                "X-Api-Key": "abc",
                "user_email": sampleEmail(),
                "phone": "5550100",
                "national_id": "123",
                "face_template": "abc",
                "liveness_score": "0.9",
                "biometric_flag": "true",
                "path": "/health",
            ]
        )
        #expect(sanitized["Authorization"] == ObservabilitySanitizer.redacted)
        #expect(sanitized["Cookie"] == ObservabilitySanitizer.redacted)
        #expect(sanitized["Set-Cookie"] == ObservabilitySanitizer.redacted)
        #expect(sanitized["X-Api-Key"] == ObservabilitySanitizer.redacted)
        #expect(sanitized["user_email"] == ObservabilitySanitizer.redacted)
        #expect(sanitized["phone"] == ObservabilitySanitizer.redacted)
        #expect(sanitized["national_id"] == ObservabilitySanitizer.redacted)
        #expect(sanitized["face_template"] == ObservabilitySanitizer.redacted)
        #expect(sanitized["liveness_score"] == ObservabilitySanitizer.redacted)
        #expect(sanitized["biometric_flag"] == ObservabilitySanitizer.redacted)
        #expect(sanitized["path"] == "/health")
    }

    @Test func redactsCamelSnakeAndKebabSensitiveKeysWithoutFalsePositives() {
        let sanitized = ObservabilitySanitizer.sanitize(
            metadata: [
                "api_key": "k1",
                "apiKey": "k2",
                "session_id": "s1",
                "sessionId": "s2",
                "nationalId": "n1",
                "national-id": "n2",
                "national_id": "n3",
                "mobile": "m1",
                "pwd": "p1",
                "otp": "o1",
                "pin": "1234",
                "csrf": "c1",
                "credential": "c2",
                "authorization": "a1",
                "bearer": "b1",
                "cookie": "c3",
                "set-cookie": "c4",
                "token": "t1",
                "secret": "s3",
                "password": "p2",
                "dsn": "d1",
                "email": "e1",
                "phone": "ph1",
                "ssn": "ss1",
                "face": "f1",
                "liveness": "l1",
                "biometric": "b2",
                "latitude": "30.0",
                "longitude": "31.0",
                "gps": "g1",
                "facebook_id": "fb-1",
                "interface_name": "wifi",
                "path": "/health",
            ]
        )
        let sensitiveKeys = [
            "api_key", "apiKey", "session_id", "sessionId", "nationalId", "national-id",
            "national_id", "mobile", "pwd", "otp", "pin", "csrf", "credential",
            "authorization", "bearer", "cookie", "set-cookie", "token", "secret",
            "password", "dsn", "email", "phone", "ssn", "face", "liveness", "biometric",
            "latitude", "longitude", "gps",
        ]
        for key in sensitiveKeys {
            #expect(sanitized[key] == ObservabilitySanitizer.redacted)
        }
        #expect(sanitized["facebook_id"] == "fb-1")
        #expect(sanitized["interface_name"] == "wifi")
        #expect(sanitized["path"] == "/health")
    }

    @Test func redactsBearerJWTAndEmailPatternsInValues() {
        let bearer = "Bear" + "er " + String(repeating: "a", count: 24)
        let jwt = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxIn0.signature"
        let email = sampleEmail()
        let sanitized = ObservabilitySanitizer.sanitize(
            "auth \(bearer) jwt \(jwt) mail \(email)"
        )
        #expect(sanitized.contains(bearer) == false)
        #expect(sanitized.contains(jwt) == false)
        #expect(sanitized.contains(email) == false)
        #expect(sanitized.contains(ObservabilitySanitizer.redacted))
    }

    @Test func redactsBasicCookieInlineSecretsAndFragmentTokens() {
        let basic = "Bas" + "ic " + String(repeating: "d", count: 24)
        let cookieValue = "sessionid=abc123; theme=dark"
        let setCookieValue = "sessionid=abc123; Path=/"
        let jsonPassword = "hunter2"
        let fragmentToken = "frag-secret-value"
        let input = [
            "auth \(basic)",
            "Cookie: \(cookieValue)",
            "Set-Cookie: \(setCookieValue)",
            "token=inline-token",
            "access_token=access-secret",
            "refresh_token=refresh-secret",
            "api_key=key-secret",
            "apikey=plain-secret",
            "client_secret: client-secret-value",
            "client_secret=client-eq-value",
            "password=pw-secret",
            "pwd=pwd-secret",
            "secret=plain-secret-value",
            "X-Auth-Token: auth-token-value",
            "{\"password\": \"\(jsonPassword)\"}",
            "{\"token\": \"json-token\"}",
            "{\"api_key\": \"json-api-key\"}",
            "{\"client_secret\": \"json-client\"}",
            "{\"secret\": \"json-secret\"}",
            "{\"csrf\": \"json-csrf\"}",
            "{\"otp\": \"json-otp\"}",
            "{\"pin\": \"json-pin\"}",
            "{\"credential\": \"json-credential\"}",
            "https://example.invalid/callback#access_token=\(fragmentToken)",
            "next#token=frag-token",
            "next#id_token=frag-id-token",
        ].joined(separator: " ")
        let sanitized = ObservabilitySanitizer.sanitize(input)
        let leaked = [
            basic, cookieValue, setCookieValue, "inline-token", "access-secret",
            "refresh-secret", "key-secret", "plain-secret", "client-secret-value",
            "client-eq-value", "pw-secret", "pwd-secret", "plain-secret-value",
            "auth-token-value", jsonPassword, "json-token", "json-api-key",
            "json-client", "json-secret", "json-csrf", "json-otp", "json-pin",
            "json-credential", fragmentToken, "frag-token", "frag-id-token",
        ]
        for value in leaked {
            #expect(sanitized.contains(value) == false)
        }
        #expect(sanitized.contains(ObservabilitySanitizer.redacted))
    }

    @Test func redactsMultilineJWTEncodedAndUnicodeEmailsPhonesNationalIdsAndGPS() {
        let jwt = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.\neyJzdWIiOiIxIn0.\nsignature"
        let email = sampleEmail()
        let encoded = sampleEncodedEmail()
        let arabic = sampleArabicEmail()
        let phone = "+20 10 1234 5678"
        let nationalId = "29001011234567"
        let gps = "30.0444, 31.2357"
        let sanitized = ObservabilitySanitizer.sanitize(
            "jwt \(jwt) mail \(email) encoded \(encoded) arabic \(arabic) "
                + "phone \(phone) nid \(nationalId) gps \(gps) lat=30.0444 lng=31.2357"
        )
        #expect(sanitized.contains("eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9") == false)
        #expect(sanitized.contains(email) == false)
        #expect(sanitized.contains(encoded) == false)
        #expect(sanitized.contains(arabic) == false)
        #expect(sanitized.contains(phone) == false)
        #expect(sanitized.contains(nationalId) == false)
        #expect(sanitized.contains(gps) == false)
        #expect(sanitized.contains("30.0444") == false)
        #expect(sanitized.contains("31.2357") == false)
    }

    @Test func leavesShortNumbersUUIDsTimestampsAndStatusCodesIntact() {
        let uuid = "550e8400-e29b-41d4-a716-446655440000"
        let sanitized = ObservabilitySanitizer.sanitize(
            "status 503 count 12 uuid \(uuid) ts 1700000000"
        )
        #expect(sanitized.contains("503"))
        #expect(sanitized.contains("12"))
        #expect(sanitized.contains(uuid))
        #expect(sanitized.contains("1700000000"))
    }

    @Test func stripsQueryStringValuesFromURLsAndPaths() {
        let url = ObservabilitySanitizer.sanitize("https://example.invalid/resource?token=abc&ok=1")
        let path = ObservabilitySanitizer.sanitize("/resource?secret=abc")
        #expect(url.contains("token=abc") == false)
        #expect(url.contains("ok=1") == false)
        #expect(path.contains("secret=abc") == false)
        #expect(url.contains("/resource"))
        #expect(path.contains("/resource"))
    }

    @Test func stripsQueryFromProseWithoutPercentEncodingSpaces() {
        let sanitized = ObservabilitySanitizer.sanitize("GET /users?token=abc")
        #expect(sanitized.contains("GET%20/users") == false)
        #expect(sanitized.contains("%20") == false)
        #expect(sanitized.contains("token=abc") == false)
        #expect(sanitized.contains("GET /users"))
    }

    @Test func sanitizesAdversarialEmailInputInLinearTime() {
        let input = String(repeating: "a.", count: 10000)
        #expect(input.count == 20000)
        let clock = ContinuousClock()
        let startedAt = clock.now
        _ = ObservabilitySanitizer.sanitize(input)
        let elapsed = startedAt.duration(to: clock.now)
        let milliseconds = Double(elapsed.components.seconds) * 1000
            + Double(elapsed.components.attoseconds) / 1_000_000_000_000_000
        print("adversarial_sanitize_ms=\(milliseconds)")
        #expect(elapsed < .seconds(1))
    }
}

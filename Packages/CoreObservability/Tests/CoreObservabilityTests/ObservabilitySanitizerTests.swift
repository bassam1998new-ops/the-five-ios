import CoreObservability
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

    @Test func stripsQueryStringValuesFromURLsAndPaths() {
        let url = ObservabilitySanitizer.sanitize("https://example.invalid/resource?token=abc&ok=1")
        let path = ObservabilitySanitizer.sanitize("/resource?secret=abc")
        #expect(url.contains("token=abc") == false)
        #expect(url.contains("ok=1") == false)
        #expect(path.contains("secret=abc") == false)
        #expect(url.contains("/resource"))
        #expect(path.contains("/resource"))
    }

    private func sampleEmail() -> String {
        "person" + "@" + "example.invalid"
    }
}

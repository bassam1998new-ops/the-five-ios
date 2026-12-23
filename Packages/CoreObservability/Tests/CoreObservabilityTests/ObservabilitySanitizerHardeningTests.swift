import CoreObservability
import Testing

struct ObservabilitySanitizerHardeningTests {
    @Test func redactsJWTInLinearTimeOnAdversarialRepeatedInput() {
        let input = String(repeating: "a.", count: 50000)
        #expect(input.count == 100_000)
        let clock = ContinuousClock()
        let startedAt = clock.now
        let sanitized = ObservabilitySanitizer.sanitize(input)
        let elapsed = startedAt.duration(to: clock.now)
        let milliseconds = Double(elapsed.components.seconds) * 1000
            + Double(elapsed.components.attoseconds) / 1_000_000_000_000_000
        print("adversarial_jwt_sanitize_ms=\(milliseconds)")
        #expect(sanitized == input)
        #expect(elapsed < .seconds(1))
    }

    @Test func leavesDatesIPv4VersionsBasicProseAndIntegerPairsIntact() {
        let intact = [
            "2026-12-23",
            "2026-12-23T15:04:05Z",
            "2026-12-23 15:04:05",
            "192.168.1.10",
            "1.2.3",
            "14.2.1.0",
            "basic plan",
            "basic tier",
            "basic settings",
            "12 34",
            "12, 34",
        ]
        for value in intact {
            #expect(ObservabilitySanitizer.sanitize(value) == value)
        }
        let versions = ObservabilitySanitizer.sanitize("version 1.2.3 build 14.2.1.0")
        #expect(versions == "version 1.2.3 build 14.2.1.0")
        #expect(ObservabilitySanitizer.sanitize("peer 192.168.1.10") == "peer 192.168.1.10")
        #expect(ObservabilitySanitizer.sanitize("plan basic plan") == "plan basic plan")
    }

    @Test func redactsSeparatedAndInternationalPhoneNumbers() {
        let international = "+20 10 1234 5678"
        let northAmerica = "+1 415 555 0100"
        let separated = "10 1234 5678"
        let hyphenated = "415-555-0100"
        let sanitized = ObservabilitySanitizer.sanitize(
            "intl \(international) us \(northAmerica) local \(separated) dash \(hyphenated)"
        )
        #expect(sanitized.contains(international) == false)
        #expect(sanitized.contains(northAmerica) == false)
        #expect(sanitized.contains(separated) == false)
        #expect(sanitized.contains(hyphenated) == false)
        #expect(sanitized.contains(ObservabilitySanitizer.redacted))
    }

    @Test func redactsHTTPBasicAuthorizationTokens() {
        let token = String(repeating: "d", count: 24)
        let basic = "Bas" + "ic " + token
        let sanitized = ObservabilitySanitizer.sanitize("Authorization: \(basic)")
        #expect(sanitized.contains(token) == false)
        #expect(sanitized.contains(ObservabilitySanitizer.redacted))
    }

    @Test func redactsNewlyCoveredHeaderAndKeyValueSecrets() {
        let samples = [
            "X-Api-Key: header-api-key-value",
            "api-key=dashed-api-key",
            "api_key=underscored-api-key",
            "apikey=plain-api-key",
            "session=session-secret",
            "session_id=session-id-secret",
            "session-token=session-token-secret",
            "auth=auth-secret-value",
            "authorization=authz-secret-value",
            "otp=654321",
            "pin=2468",
            "X-Api-Key: 'quoted-api-key'",
            "session: \"quoted-session\"",
        ]
        for sample in samples {
            let sanitized = ObservabilitySanitizer.sanitize(sample)
            #expect(sanitized.contains(ObservabilitySanitizer.redacted))
            #expect(sanitized.contains("header-api-key-value") == false)
            #expect(sanitized.contains("dashed-api-key") == false)
            #expect(sanitized.contains("underscored-api-key") == false)
            #expect(sanitized.contains("plain-api-key") == false)
            #expect(sanitized.contains("session-secret") == false)
            #expect(sanitized.contains("session-id-secret") == false)
            #expect(sanitized.contains("session-token-secret") == false)
            #expect(sanitized.contains("auth-secret-value") == false)
            #expect(sanitized.contains("authz-secret-value") == false)
            #expect(sanitized.contains("654321") == false)
            #expect(sanitized.contains("2468") == false)
            #expect(sanitized.contains("quoted-api-key") == false)
            #expect(sanitized.contains("quoted-session") == false)
        }
    }

    @Test func redactsRelativeQuerySecretsWithoutSchemeOrHost() {
        let input = "/api/resource?token=leak-token&code=leak-code&otp=leak-otp"
            + "&pin=leak-pin&session=leak-session&api_key=leak-api-key"
        let bare = "resource?token=bare-token&otp=bare-otp&pin=bare-pin"
        let sanitized = ObservabilitySanitizer.sanitize(input)
        let bareSanitized = ObservabilitySanitizer.sanitize(bare)
        #expect(sanitized.contains("leak-token") == false)
        #expect(sanitized.contains("leak-code") == false)
        #expect(sanitized.contains("leak-otp") == false)
        #expect(sanitized.contains("leak-pin") == false)
        #expect(sanitized.contains("leak-session") == false)
        #expect(sanitized.contains("leak-api-key") == false)
        #expect(sanitized.contains("/api/resource"))
        #expect(bareSanitized.contains("bare-token") == false)
        #expect(bareSanitized.contains("bare-otp") == false)
        #expect(bareSanitized.contains("bare-pin") == false)
        #expect(bareSanitized.contains(ObservabilitySanitizer.redacted))
    }

    @Test func redactsJSONAuthCookieAndSetCookieKeys() {
        let input = [
            "{\"auth\": \"json-auth-secret\"}",
            "{\"cookie\": \"json-cookie-secret\"}",
            "{\"set-cookie\": \"json-set-cookie-secret\"}",
        ].joined(separator: " ")
        let sanitized = ObservabilitySanitizer.sanitize(input)
        #expect(sanitized.contains("json-auth-secret") == false)
        #expect(sanitized.contains("json-cookie-secret") == false)
        #expect(sanitized.contains("json-set-cookie-secret") == false)
        #expect(sanitized.contains(ObservabilitySanitizer.redacted))
    }

    @Test func redactsSingleQuotedSecretValues() {
        let input = [
            "'token': 'quoted-token-secret'",
            "password='quoted-password-secret'",
            "secret='quoted-secret-value'",
        ].joined(separator: " ")
        let sanitized = ObservabilitySanitizer.sanitize(input)
        #expect(sanitized.contains("quoted-token-secret") == false)
        #expect(sanitized.contains("quoted-password-secret") == false)
        #expect(sanitized.contains("quoted-secret-value") == false)
        #expect(sanitized.contains(ObservabilitySanitizer.redacted))
    }

    @Test func redactsCommaAndSpaceSeparatedGPSPairs() {
        let comma = "30.0444, 31.2357"
        let spaced = "30.0444 31.2357"
        let negative = "-33.8688, 151.2093"
        let sanitized = ObservabilitySanitizer.sanitize(
            "comma \(comma) spaced \(spaced) south \(negative)"
        )
        #expect(sanitized.contains(comma) == false)
        #expect(sanitized.contains(spaced) == false)
        #expect(sanitized.contains(negative) == false)
        #expect(sanitized.contains("30.0444") == false)
        #expect(sanitized.contains("31.2357") == false)
        #expect(sanitized.contains("33.8688") == false)
        #expect(sanitized.contains("151.2093") == false)
        #expect(sanitized.contains(ObservabilitySanitizer.redacted))
        #expect(ObservabilitySanitizer.sanitize("1920.00, 1080.00") == "1920.00, 1080.00")
        #expect(
            ObservabilitySanitizer.sanitize("30.0444 31.2357") == ObservabilitySanitizer.redacted
        )
        #expect(ObservabilitySanitizer.sanitize("12.50 8.25") == ObservabilitySanitizer.redacted)
    }

    @Test func sanitizesSecretsWhenConstructingSanitizedErrorDirectly() {
        let email = sampleEmail()
        let bearer = "Bear" + "er " + String(repeating: "c", count: 24)
        let error = SanitizedError(
            domain: "network \(email)",
            code: 42,
            typeName: "Failure \(email)",
            sanitizedDescription: "failed \(bearer) https://example.invalid/pay?token=leak-token "
                + "Cookie: session=abc \(email)"
        )
        #expect(error.domain.contains(email) == false)
        #expect(error.typeName.contains(email) == false)
        #expect(error.sanitizedDescription.contains(bearer) == false)
        #expect(error.sanitizedDescription.contains("leak-token") == false)
        #expect(error.sanitizedDescription.contains(email) == false)
        #expect(error.sanitizedDescription.contains("session=abc") == false)
        #expect(error.domain.contains(ObservabilitySanitizer.redacted))
        #expect(error.typeName.contains(ObservabilitySanitizer.redacted))
        #expect(error.sanitizedDescription.contains(ObservabilitySanitizer.redacted))
        #expect(error.description == error.sanitizedDescription)
    }
}

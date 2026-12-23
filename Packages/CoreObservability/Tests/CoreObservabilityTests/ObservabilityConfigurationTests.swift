import CoreObservability
import Testing

struct ObservabilityConfigurationTests {
    @Test func ignoresEmptyWhitespaceAndUnexpandedPlaceholders() {
        let configuration = ObservabilityConfiguration.load(
            from: [
                "SENTRY_DSN": "   ",
                "POSTHOG_PROJECT_KEY": "",
                "POSTHOG_HOST": "$(POSTHOG_HOST)",
            ]
        )
        #expect(configuration.isSentryEnabled == false)
        #expect(configuration.isPostHogEnabled == false)
        #expect(configuration.postHogHost == nil)
    }

    @Test func loadsRuntimeValuesFromDictionaryEnvironmentAndInfo() {
        let configuration = ObservabilityConfiguration.fromRuntime(
            values: [
                "SENTRY_DSN": "https://example.invalid/1",
            ],
            environment: [
                "POSTHOG_PROJECT_KEY": "project-key-value",
            ],
            infoDictionary: [
                "POSTHOG_HOST": "https://analytics.example.invalid",
            ]
        )
        #expect(configuration.isSentryEnabled)
        #expect(configuration.isPostHogEnabled)
        #expect(configuration.postHogHost == "https://analytics.example.invalid")
    }

    @Test func rejectsNonHTTPSEndpoints() {
        let configuration = ObservabilityConfiguration.load(
            from: [
                "SENTRY_DSN": "http://example.invalid/1",
                "POSTHOG_PROJECT_KEY": "project-key-value",
                "POSTHOG_HOST": "http://analytics.example.invalid",
            ]
        )
        #expect(configuration.isSentryEnabled == false)
        #expect(configuration.postHogHost == nil)
        #expect(configuration.isPostHogEnabled)
    }

    @Test func descriptionRedactsSecrets() {
        let sentryDSN = "https://example.invalid/99"
        let projectKey = "project-key-value"
        let configuration = ObservabilityConfiguration.load(
            from: [
                "SENTRY_DSN": sentryDSN,
                "POSTHOG_PROJECT_KEY": projectKey,
                "POSTHOG_HOST": "https://analytics.example.invalid",
            ]
        )
        #expect(configuration.isSentryEnabled)
        #expect(configuration.isPostHogEnabled)
        let description = configuration.description
        #expect(description.contains(sentryDSN) == false)
        #expect(description.contains(projectKey) == false)
        #expect(description.contains("redacted"))
    }
}

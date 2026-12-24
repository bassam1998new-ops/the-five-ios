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

    @Test func rejectsHTTPSURLsWithoutValidHosts() {
        let missingHost = ObservabilityConfiguration.load(
            from: [
                "SENTRY_DSN": "https://",
                "POSTHOG_HOST": "https:///path",
            ]
        )
        #expect(missingHost.isSentryEnabled == false)
        #expect(missingHost.postHogHost == nil)

        let opaque = ObservabilityConfiguration.load(
            from: [
                "SENTRY_DSN": "https:foo",
                "POSTHOG_HOST": "https:foo",
            ]
        )
        #expect(opaque.isSentryEnabled == false)
        #expect(opaque.postHogHost == nil)

        let whitespaceHost = ObservabilityConfiguration.load(
            from: [
                "SENTRY_DSN": "https://   /1",
                "POSTHOG_HOST": "https://\t/analytics",
            ]
        )
        #expect(whitespaceHost.isSentryEnabled == false)
        #expect(whitespaceHost.postHogHost == nil)
    }

    @Test func rejectsObviousPlaceholderSecrets() {
        let placeholders = [
            "TODO",
            "FIXME",
            "TBD",
            "CHANGEME",
            "PLACEHOLDER",
            "YOUR_POSTHOG_KEY",
            "<posthog key>",
            "$(POSTHOG_PROJECT_KEY)",
            "${POSTHOG_PROJECT_KEY}",
            "${SENTRY_DSN}",
            "$POSTHOG_PROJECT_KEY",
            "$SENTRY_DSN",
        ]
        for placeholder in placeholders {
            let configuration = ObservabilityConfiguration.load(
                from: [
                    "SENTRY_DSN": placeholder,
                    "POSTHOG_PROJECT_KEY": placeholder,
                    "POSTHOG_HOST": "https://analytics.example.invalid",
                ]
            )
            #expect(configuration.isSentryEnabled == false)
            #expect(configuration.isPostHogEnabled == false)
        }
    }

    @Test func rejectsUnexpandedBracePlaceholdersInDSNKeyAndHost() {
        let configuration = ObservabilityConfiguration.load(
            from: [
                "SENTRY_DSN": "https://example.invalid/${SENTRY_DSN}",
                "POSTHOG_PROJECT_KEY": "${POSTHOG_PROJECT_KEY}",
                "POSTHOG_HOST": "https://${POSTHOG_HOST}",
            ]
        )
        #expect(configuration.isSentryEnabled == false)
        #expect(configuration.isPostHogEnabled == false)
        #expect(configuration.postHogHost == nil)
        #expect(configuration.sentryDSN == nil)
        #expect(configuration.postHogProjectKey == nil)
    }

    @Test func rejectsBareUnexpandedEnvironmentPlaceholders() {
        let placeholders = [
            "$POSTHOG_PROJECT_KEY",
            "$SENTRY_DSN",
            "$_PRIVATE_KEY",
        ]
        for placeholder in placeholders {
            let configuration = ObservabilityConfiguration.load(
                from: [
                    "SENTRY_DSN": placeholder,
                    "POSTHOG_PROJECT_KEY": placeholder,
                    "POSTHOG_HOST": placeholder,
                ]
            )
            #expect(configuration.isSentryEnabled == false)
            #expect(configuration.isPostHogEnabled == false)
            #expect(configuration.postHogHost == nil)
        }
    }

    @Test func keepsNonPlaceholderDollarAmounts() {
        let configuration = ObservabilityConfiguration.load(
            from: [
                "POSTHOG_PROJECT_KEY": "$5",
            ]
        )
        #expect(configuration.isPostHogEnabled)
        #expect(configuration.postHogProjectKey == "$5")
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
        #expect(configuration.debugDescription.contains(sentryDSN) == false)
        #expect(configuration.debugDescription.contains(projectKey) == false)
    }

    @Test func dumpRedactsSecrets() {
        let sentryDSN = "https://example.invalid/99"
        let projectKey = "project-key-value"
        let configuration = ObservabilityConfiguration.load(
            from: [
                "SENTRY_DSN": sentryDSN,
                "POSTHOG_PROJECT_KEY": projectKey,
                "POSTHOG_HOST": "https://analytics.example.invalid",
            ]
        )
        var dumped = ""
        dump(configuration, to: &dumped)
        #expect(dumped.contains(sentryDSN) == false)
        #expect(dumped.contains(projectKey) == false)
    }
}

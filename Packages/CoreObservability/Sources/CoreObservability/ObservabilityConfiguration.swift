import Foundation

public struct ObservabilityConfiguration: Sendable, Equatable, CustomStringConvertible {
    public let sentryDSN: String?
    public let postHogProjectKey: String?
    public let postHogHost: String?

    public var isSentryEnabled: Bool {
        sentryDSN != nil
    }

    public var isPostHogEnabled: Bool {
        postHogProjectKey != nil
    }

    public var description: String {
        "ObservabilityConfiguration(sentryEnabled: \(isSentryEnabled), "
            + "postHogEnabled: \(isPostHogEnabled), "
            + "postHogHostConfigured: \(postHogHost != nil), secrets: redacted)"
    }

    public init(
        sentryDSN: String? = nil,
        postHogProjectKey: String? = nil,
        postHogHost: String? = nil
    ) {
        self.sentryDSN = sentryDSN
        self.postHogProjectKey = postHogProjectKey
        self.postHogHost = postHogHost
    }

    public static func load(from values: [String: String]) -> ObservabilityConfiguration {
        ObservabilityConfiguration(
            sentryDSN: httpsValue(values["SENTRY_DSN"]),
            postHogProjectKey: configuredValue(values["POSTHOG_PROJECT_KEY"]),
            postHogHost: httpsValue(values["POSTHOG_HOST"])
        )
    }

    public static func fromRuntime(
        values: [String: String] = [:],
        environment: [String: String] = ProcessInfo.processInfo.environment,
        infoDictionary: [String: Any]? = Bundle.main.infoDictionary
    ) -> ObservabilityConfiguration {
        var merged: [String: String] = [:]
        if let infoDictionary {
            for key in runtimeKeys {
                if let value = infoDictionary[key] as? String {
                    merged[key] = value
                }
            }
        }
        for key in runtimeKeys {
            if let value = environment[key] {
                merged[key] = value
            }
        }
        for (key, value) in values {
            merged[key] = value
        }
        return load(from: merged)
    }

    private static let runtimeKeys = [
        "SENTRY_DSN",
        "POSTHOG_PROJECT_KEY",
        "POSTHOG_HOST",
    ]

    private static func configuredValue(_ raw: String?) -> String? {
        guard let raw else {
            return nil
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return nil
        }
        if trimmed.hasPrefix("$("), trimmed.hasSuffix(")") {
            return nil
        }
        return trimmed
    }

    private static func httpsValue(_ raw: String?) -> String? {
        guard let value = configuredValue(raw), let url = URL(string: value), url.scheme?.lowercased() == "https" else {
            return nil
        }
        return value
    }
}

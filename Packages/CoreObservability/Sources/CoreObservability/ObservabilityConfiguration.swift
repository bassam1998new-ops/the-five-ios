import Foundation

public struct ObservabilityConfiguration: Sendable, Equatable, CustomStringConvertible {
    public let sentryDSN: String?
    /// Which server this build talks to, such as "staging": a plain word, never an address.
    public let environment: String?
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

    public var debugDescription: String {
        description
    }

    public var customMirror: Mirror {
        Mirror(
            self,
            children: [
                "sentryDSN": isSentryEnabled ? "redacted" : "nil",
                "postHogProjectKey": isPostHogEnabled ? "redacted" : "nil",
                "postHogHost": postHogHost ?? "nil",
                "isSentryEnabled": isSentryEnabled,
                "isPostHogEnabled": isPostHogEnabled,
            ],
            displayStyle: .struct
        )
    }

    public init(
        sentryDSN: String? = nil,
        environment: String? = nil,
        postHogProjectKey: String? = nil,
        postHogHost: String? = nil
    ) {
        self.sentryDSN = sentryDSN
        self.environment = environment
        self.postHogProjectKey = postHogProjectKey
        self.postHogHost = postHogHost
    }

    public static func load(from values: [String: String]) -> ObservabilityConfiguration {
        ObservabilityConfiguration(
            sentryDSN: httpsValue(values["SENTRY_DSN"]),
            environment: wordValue(values["SENTRY_ENVIRONMENT"]),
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
        "SENTRY_ENVIRONMENT",
        "POSTHOG_PROJECT_KEY",
        "POSTHOG_HOST",
    ]

    private static let placeholderTokens = [
        "TODO",
        "FIXME",
        "TBD",
        "CHANGEME",
        "PLACEHOLDER",
    ]

    private static func configuredValue(_ raw: String?) -> String? {
        guard let raw else {
            return nil
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return nil
        }
        if isPlaceholder(trimmed) {
            return nil
        }
        return trimmed
    }

    private static func wordValue(_ raw: String?) -> String? {
        configuredValue(raw).flatMap { value in
            value.utf8.count <= 32 && value.allSatisfy { $0.isASCII && $0.isLowercase } ? value : nil
        }
    }

    private static func isPlaceholder(_ value: String) -> Bool {
        let uppercased = value.uppercased()
        if placeholderTokens.contains(uppercased) {
            return true
        }
        if uppercased.hasPrefix("YOUR_") {
            return true
        }
        if value.hasPrefix("<"), value.hasSuffix(">") {
            return true
        }
        if value.hasPrefix("$("), value.hasSuffix(")") {
            return true
        }
        if containsUnexpandedPlaceholder(value) {
            return true
        }
        return false
    }

    private static func containsUnexpandedPlaceholder(_ value: String) -> Bool {
        if value.contains("${"), value.contains("}") {
            return true
        }
        if value.contains("$("), value.contains(")") {
            return true
        }
        if containsBareEnvironmentPlaceholder(value) {
            return true
        }
        return false
    }

    private static func containsBareEnvironmentPlaceholder(_ value: String) -> Bool {
        var index = value.startIndex
        while index < value.endIndex {
            if value[index] == "$" {
                let nameStart = value.index(after: index)
                if nameStart < value.endIndex, isEnvironmentNameStart(value[nameStart]) {
                    return true
                }
            }
            index = value.index(after: index)
        }
        return false
    }

    private static func isEnvironmentNameStart(_ character: Character) -> Bool {
        character.isASCII && (character.isUppercase || character == "_")
    }

    private static func httpsValue(_ raw: String?) -> String? {
        guard let value = configuredValue(raw), let components = URLComponents(string: value),
              components.scheme?.lowercased() == "https", let host = components.host
        else {
            return nil
        }
        let trimmedHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedHost.isEmpty {
            return nil
        }
        if host.rangeOfCharacter(from: .whitespacesAndNewlines) != nil {
            return nil
        }
        return value
    }
}

extension ObservabilityConfiguration: CustomDebugStringConvertible {}

extension ObservabilityConfiguration: CustomReflectable {}

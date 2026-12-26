import CoreObservability
import Sentry

/// The last step before anything leaves the phone. A crash keeps its type and code locations; every text
/// that could quote what somebody typed or read, and everything about who it was, is removed.
public enum SentryEventScrubber {
    static let hidden = "hidden"

    private static let safeContext: [String: Set<String>] = [
        "app": ["app_identifier", "app_version", "app_build"],
        "device": ["family", "model", "model_id", "arch", "simulator"],
        "os": ["name", "version", "build"],
    ]

    @Sendable
    public static func scrub(_ event: Event) -> Event? {
        event.message = nil
        event.error = nil
        event.user = nil
        event.request = nil
        event.extra = nil
        event.breadcrumbs = nil
        event.serverName = nil
        event.transaction = nil
        event.logger = nil
        event.modules = nil
        event.tags = event.tags?.filter { UnexpectedErrorReport.tagNames.contains($0.key) }
        event.context = event.context.map(safe(context:))
        for exception in event.exceptions ?? [] {
            exception.value = hidden
            exception.mechanism?.desc = nil
            exception.mechanism?.data = nil
        }
        return event
    }

    private static func safe(context: [String: [String: Any]]) -> [String: [String: Any]] {
        var result: [String: [String: Any]] = [:]
        for (name, fields) in safeContext {
            result[name] = context[name]?.filter { fields.contains($0.key) }
        }
        return result
    }
}

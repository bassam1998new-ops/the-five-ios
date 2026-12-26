import CoreObservability
import Sentry

/// Sends crashes, freezes and unexpected errors to Sentry. Nothing is collected by itself: no sessions,
/// traces, breadcrumbs, screenshots, network or screen names, and `SentryEventScrubber` has the last word.
public struct SentryCrashReporter: CrashReporter {
    public init() {}

    public func start(configuration: ObservabilityConfiguration) {
        guard let dsn = configuration.sentryDSN else { return }
        SentrySDK.start { options in
            options.dsn = dsn
            options.environment = configuration.environment ?? "unknown"
            options.sendDefaultPii = false
            options.enableAutoSessionTracking = false
            options.enableAutoBreadcrumbTracking = false
            options.enableNetworkBreadcrumbs = false
            options.enableNetworkTracking = false
            options.enableCaptureFailedRequests = false
            options.enableAutoPerformanceTracing = false
            options.enableSwizzling = false
            options.enableMetrics = false
            options.maxBreadcrumbs = 0
            options.beforeSend = SentryEventScrubber.scrub
        }
    }

    /// Each error carries its own request ID, so a trail of earlier steps is not kept.
    public func addBreadcrumb(_ breadcrumb: ObservabilityBreadcrumb) {
        _ = breadcrumb
    }

    public func captureError(_ error: SanitizedError, requestId: String?, metadata: [String: String]) {
        guard let report = UnexpectedErrorReport(error, requestId: requestId, metadata: metadata) else { return }
        SentrySDK.capture(event: Self.event(for: report))
    }

    static func event(for report: UnexpectedErrorReport) -> Event {
        let event = Event(level: .error)
        event.exceptions = [Exception(value: SentryEventScrubber.hidden, type: report.name)]
        event.tags = report.tags
        event.fingerprint = report.fingerprint
        return event
    }
}

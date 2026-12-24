import Foundation
import os

public struct Observability: Sendable {
    public static let shared = Observability()

    private let storage: ObservabilityStorage

    public init() {
        self.init(
            crashReporter: NoOpCrashReporter(),
            analyticsTracker: NoOpAnalyticsTracker()
        )
    }

    public init(
        crashReporter: any CrashReporter,
        analyticsTracker: any AnalyticsTracker
    ) {
        storage = ObservabilityStorage(
            crashReporter: crashReporter,
            analyticsTracker: analyticsTracker
        )
    }

    public func record(_ event: String) {
        track(event, properties: [:])
    }

    public func track(_ event: String, properties: [String: String]) {
        let sanitizedEvent = ObservabilityEvent(
            name: ObservabilitySanitizer.sanitize(event),
            properties: ObservabilitySanitizer.sanitize(metadata: properties)
        )
        storage.analyticsTracker.track(sanitizedEvent)
    }

    public func addBreadcrumb(
        category: String,
        message: String,
        metadata: [String: String]
    ) {
        let breadcrumb = ObservabilityBreadcrumb(
            category: ObservabilitySanitizer.sanitize(category),
            message: ObservabilitySanitizer.sanitize(message),
            metadata: ObservabilitySanitizer.sanitize(metadata: metadata)
        )
        storage.crashReporter.addBreadcrumb(breadcrumb)
    }

    public func captureError(
        _ error: any Error,
        requestId: String?,
        metadata: [String: String]
    ) {
        let safeID = SafeHTTPFailureMetadata.requestID(requestId)
        storage.crashReporter.captureError(
            SanitizedError(error),
            requestId: safeID,
            metadata: SafeHTTPFailureMetadata.fields(
                method: metadata["method"],
                statusCode: metadata["statusCode"].flatMap(Int.init),
                requestID: safeID
            )
        )
    }

    /// Only fixed transport context: a known static route template is optional.
    /// Raw paths, URLs, response bodies and user-entered descriptions are never accepted.
    public func recordHTTPFailure(
        _ error: any Error,
        requestId: String?,
        method: String?,
        statusCode: Int?,
        routeTemplate: StaticString? = nil
    ) {
        let safeID = SafeHTTPFailureMetadata.requestID(requestId)
        let fields = SafeHTTPFailureMetadata.fields(
            method: method,
            statusCode: statusCode,
            requestID: safeID,
            routeTemplate: routeTemplate
        )
        let reporter = storage.crashReporter
        reporter.addBreadcrumb(ObservabilityBreadcrumb(category: "http", message: "X-Request-Id", metadata: fields))
        reporter.captureError(SanitizedError(error), requestId: safeID, metadata: fields)
    }

    @discardableResult
    public func start(
        configuration: ObservabilityConfiguration = .fromRuntime(),
        crashReporter: (any CrashReporter)? = nil,
        analyticsTracker: (any AnalyticsTracker)? = nil,
        signposter: OSSignposter = OSSignposter(
            subsystem: "space.thefive.app",
            category: "Observability"
        )
    ) -> ObservabilityStartResult {
        let clock = ContinuousClock()
        let startedAt = clock.now
        let interval = signposter.beginInterval("Observability.start")
        if let crashReporter {
            storage.replaceCrashReporter(crashReporter)
        }
        if let analyticsTracker {
            storage.replaceAnalyticsTracker(analyticsTracker)
        }
        storage.crashReporter.start(configuration: configuration)
        storage.analyticsTracker.start(configuration: configuration)
        signposter.endInterval("Observability.start", interval)
        return ObservabilityStartResult(
            duration: startedAt.duration(to: clock.now),
            configuration: configuration
        )
    }

    @discardableResult
    public static func start(
        configuration: ObservabilityConfiguration = .fromRuntime(),
        crashReporter: (any CrashReporter)? = nil,
        analyticsTracker: (any AnalyticsTracker)? = nil,
        signposter: OSSignposter = OSSignposter(
            subsystem: "space.thefive.app",
            category: "Observability"
        )
    ) -> ObservabilityStartResult {
        shared.start(
            configuration: configuration,
            crashReporter: crashReporter,
            analyticsTracker: analyticsTracker,
            signposter: signposter
        )
    }

    #if DEBUG
    static func resetForTesting() {
        shared.storage.resetToNoOps()
    }
    #endif
}

private final class ObservabilityStorage: Sendable {
    private struct State: Sendable {
        var crashReporter: any CrashReporter
        var analyticsTracker: any AnalyticsTracker
    }

    private let lock: OSAllocatedUnfairLock<State>

    init(
        crashReporter: any CrashReporter,
        analyticsTracker: any AnalyticsTracker
    ) {
        lock = OSAllocatedUnfairLock(
            initialState: State(
                crashReporter: crashReporter,
                analyticsTracker: analyticsTracker
            )
        )
    }

    var crashReporter: any CrashReporter {
        lock.withLock { state in
            state.crashReporter
        }
    }

    var analyticsTracker: any AnalyticsTracker {
        lock.withLock { state in
            state.analyticsTracker
        }
    }

    func replaceCrashReporter(_ crashReporter: any CrashReporter) {
        lock.withLock { state in
            state.crashReporter = crashReporter
        }
    }

    func replaceAnalyticsTracker(_ analyticsTracker: any AnalyticsTracker) {
        lock.withLock { state in
            state.analyticsTracker = analyticsTracker
        }
    }

    #if DEBUG
    func resetToNoOps() {
        lock.withLock { state in
            state.crashReporter = NoOpCrashReporter()
            state.analyticsTracker = NoOpAnalyticsTracker()
        }
    }
    #endif
}

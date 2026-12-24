public protocol CrashReporter: Sendable {
    func start(configuration: ObservabilityConfiguration)
    func addBreadcrumb(_ breadcrumb: ObservabilityBreadcrumb)
    func captureError(_ error: SanitizedError, requestId: String?, metadata: [String: String])
}

public struct NoOpCrashReporter: CrashReporter {
    public init() {}

    public func start(configuration: ObservabilityConfiguration) {
        _ = configuration
    }

    public func addBreadcrumb(_ breadcrumb: ObservabilityBreadcrumb) {
        _ = breadcrumb
    }

    public func captureError(_ error: SanitizedError, requestId: String?, metadata: [String: String]) {
        _ = error
        _ = requestId
        _ = metadata
    }
}

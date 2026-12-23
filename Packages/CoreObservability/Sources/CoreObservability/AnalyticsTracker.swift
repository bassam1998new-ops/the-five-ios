public protocol AnalyticsTracker: Sendable {
    func start(configuration: ObservabilityConfiguration)
    func track(_ event: ObservabilityEvent)
}

public struct NoOpAnalyticsTracker: AnalyticsTracker {
    public init() {}

    public func start(configuration: ObservabilityConfiguration) {
        _ = configuration
    }

    public func track(_ event: ObservabilityEvent) {
        _ = event
    }
}

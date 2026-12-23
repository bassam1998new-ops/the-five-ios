import CoreObservability

public struct NetworkClient: Sendable {
    public let observability: Observability
    public let requestIdMiddleware: RequestIdMiddleware

    public init(
        observability: Observability = Observability(),
        requestIdMiddleware: RequestIdMiddleware? = nil
    ) {
        self.observability = observability
        self.requestIdMiddleware = requestIdMiddleware ?? RequestIdMiddleware(observability: observability)
    }
}

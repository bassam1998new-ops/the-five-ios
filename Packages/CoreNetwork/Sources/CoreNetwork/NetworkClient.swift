import CoreObservability

public struct NetworkClient: Sendable {
    public let observability: Observability
    public let requestIdMiddleware: RequestIdMiddleware

    public init(observability: Observability) {
        self.observability = observability
        requestIdMiddleware = RequestIdMiddleware(observability: observability)
    }
}

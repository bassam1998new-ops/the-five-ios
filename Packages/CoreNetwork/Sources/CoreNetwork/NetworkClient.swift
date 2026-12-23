import CoreObservability

public struct NetworkClient: Sendable {
    public let observability: Observability

    public init(observability: Observability = Observability()) {
        self.observability = observability
    }
}

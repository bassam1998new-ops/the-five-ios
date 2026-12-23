public struct Observability: Sendable {
    public init() {}

    public func record(_ event: String) {
        _ = event
    }
}

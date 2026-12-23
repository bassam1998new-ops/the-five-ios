public struct ObservabilityBreadcrumb: Sendable, Equatable {
    public let category: String
    public let message: String
    public let metadata: [String: String]

    public init(category: String, message: String, metadata: [String: String]) {
        self.category = category
        self.message = message
        self.metadata = metadata
    }
}

public struct ObservabilityEvent: Sendable, Equatable {
    public let name: String
    public let properties: [String: String]

    public init(name: String, properties: [String: String]) {
        self.name = name
        self.properties = properties
    }
}

public struct ObservabilityStartResult: Sendable, Equatable {
    public let duration: Duration
    public let configuration: ObservabilityConfiguration

    public init(duration: Duration, configuration: ObservabilityConfiguration) {
        self.duration = duration
        self.configuration = configuration
    }

    public var durationMilliseconds: Double {
        let components = duration.components
        return Double(components.seconds) * 1000
            + Double(components.attoseconds) / 1_000_000_000_000_000
    }
}

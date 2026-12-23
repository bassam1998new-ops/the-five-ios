import Foundation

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

public struct SanitizedError: Error, Sendable, Equatable, CustomStringConvertible {
    public let domain: String
    public let code: Int
    public let typeName: String
    public let sanitizedDescription: String

    public var description: String {
        sanitizedDescription
    }

    public init(
        domain: String,
        code: Int,
        typeName: String,
        sanitizedDescription: String
    ) {
        self.domain = ObservabilitySanitizer.sanitize(domain)
        self.code = code
        self.typeName = ObservabilitySanitizer.sanitize(typeName)
        self.sanitizedDescription = ObservabilitySanitizer.sanitize(sanitizedDescription)
    }

    public init(_ error: any Error) {
        if let sanitized = error as? SanitizedError {
            self.init(
                domain: sanitized.domain,
                code: sanitized.code,
                typeName: sanitized.typeName,
                sanitizedDescription: sanitized.sanitizedDescription
            )
            return
        }
        let nsError = error as NSError
        var parts = [
            nsError.localizedDescription,
            String(describing: error),
        ]
        if let failingURL = nsError.userInfo[NSURLErrorFailingURLStringErrorKey] as? String {
            parts.append(failingURL)
        }
        if let failingURL = nsError.userInfo[NSURLErrorFailingURLErrorKey] as? URL {
            parts.append(failingURL.absoluteString)
        }
        self.init(
            domain: nsError.domain,
            code: nsError.code,
            typeName: String(describing: type(of: error)),
            sanitizedDescription: parts.joined(separator: " ")
        )
    }
}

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

    /// Do not forward arbitrary caller strings to an adapter.
    public init(
        domain: String,
        code: Int,
        typeName _: String,
        sanitizedDescription _: String
    ) {
        let safeDomain = Self.allowedDomain(domain)
        self.domain = safeDomain
        self.code = Self.allowedCode(code, domain: safeDomain)
        self.typeName = ObservabilitySanitizer.redacted
        self.sanitizedDescription = ObservabilitySanitizer.redacted
    }

    public init(_ error: any Error) {
        if let sanitized = error as? SanitizedError {
            self = sanitized
            return
        }
        let nsError = error as NSError
        let safeDomain = Self.allowedDomain(nsError.domain)
        domain = safeDomain
        code = Self.allowedCode(nsError.code, domain: safeDomain)
        // The concrete type is useful; its instance, descriptions, userInfo and URLs are not.
        typeName = Self.allowedTypeName(String(describing: type(of: error)))
        sanitizedDescription = ObservabilitySanitizer.redacted
    }

    private static let systemDomains: Set<String> = [
        NSURLErrorDomain,
        NSCocoaErrorDomain,
        NSPOSIXErrorDomain,
    ]

    private static func allowedDomain(_ value: String) -> String {
        systemDomains.contains(value) ? value : ObservabilitySanitizer.redacted
    }

    private static func allowedCode(_ value: Int, domain: String) -> Int {
        systemDomains.contains(domain) ? value : 0
    }

    private static func allowedTypeName(_ value: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._")
        guard !value.isEmpty, value.utf8.count <= 120, value.unicodeScalars.allSatisfy(allowed.contains) else {
            return ObservabilitySanitizer.redacted
        }
        return value
    }
}

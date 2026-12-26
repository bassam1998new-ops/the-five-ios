import Foundation

/// An error worth a developer's look, with only the safe fields. What the app already explains to the
/// person is not one: no connection, a stopped request, and every answer the server gives below 500.
public struct UnexpectedErrorReport: Sendable, Equatable {
    public static let tagNames: Set<String> = [
        "domain", "code", "method", "statusCode", "routeTemplate", "requestId",
    ]

    public let name: String
    public let tags: [String: String]

    /// The same fault is one entry, however many requests met it.
    public var fingerprint: [String] {
        [name] + ["domain", "code", "method", "statusCode", "routeTemplate"].map { tags[$0] ?? "-" }
    }

    public init?(_ error: SanitizedError, requestId: String?, metadata: [String: String]) {
        if let status = metadata["statusCode"].flatMap(Int.init) {
            guard status >= 500 else { return nil }
        } else if error.domain == NSURLErrorDomain || error.typeName == "CancellationError" {
            return nil
        }
        var tags = metadata.filter { Self.tagNames.contains($0.key) }
        tags["domain"] = error.domain
        tags["code"] = String(error.code)
        tags["requestId"] = requestId
        name = error.typeName
        self.tags = tags
    }
}

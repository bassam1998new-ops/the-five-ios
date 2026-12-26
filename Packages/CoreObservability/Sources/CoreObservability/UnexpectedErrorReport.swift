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
        let status = metadata["statusCode"].flatMap(Int.init)
        if metadata["statusCode"] != nil {
            guard let status, (500 ... 599).contains(status) else { return nil }
        } else if error.domain == NSURLErrorDomain || error.typeName == "CancellationError" {
            return nil
        }
        // Re-validate the typed transport values even if a caller bypasses Observability.
        var tags = SafeHTTPFailureMetadata.fields(
            method: metadata["method"], statusCode: status, requestID: requestId
        )
        if let route = metadata["routeTemplate"].flatMap(SafeHTTPFailureMetadata.safeTemplate),
           ObservabilitySanitizer.sanitize(route) == route
        {
            tags["routeTemplate"] = route
        }
        if let id = tags["requestId"], ObservabilitySanitizer.sanitize(id) != id {
            tags["requestId"] = nil
        }
        tags["domain"] = error.domain
        tags["code"] = String(error.code)
        name = error.typeName
        self.tags = tags
    }
}

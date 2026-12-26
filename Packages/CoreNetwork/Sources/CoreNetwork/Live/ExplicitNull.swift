import Foundation
import HTTPTypes
import OpenAPIRuntime

/// The generated types leave a nil field out, and the server reads a missing field as "leave it as it
/// is". A change that empties a field names it here, so its body carries an explicit `null`.
/// Only named fields at the root or inside one explicitly named object, where the schema allows `null`.
enum ExplicitNull {
    @TaskLocal static var fields: Set<String> = []
    @TaskLocal static var objectFields: [String: Set<String>] = [:]

    /// Runs one operation with these fields sent as `null`, whatever its body said about them.
    static func sending<Value>(
        _ fields: Set<String>, objectFields: [String: Set<String>] = [:],
        _ operation: () async throws -> Value
    ) async throws -> Value {
        try await $fields.withValue(fields) {
            try await $objectFields.withValue(objectFields) { try await operation() }
        }
    }
}

struct ExplicitNullMiddleware: ClientMiddleware {
    private static let limit = 1024 * 1024

    func intercept(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String,
        next: @Sendable (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let names = ExplicitNull.fields
        let nested = ExplicitNull.objectFields
        guard !names.isEmpty || !nested.isEmpty, let body else { return try await next(request, body, baseURL) }
        let data = try await Data(collecting: body, upTo: Self.limit)
        guard var object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw APIProblem(.invalid)
        }
        for name in names {
            object[name] = NSNull()
        }
        for (key, fields) in nested {
            guard var child = object[key] as? [String: Any] else { throw APIProblem(.invalid) }
            for field in fields {
                child[field] = NSNull()
            }
            object[key] = child
        }
        // Sorted, so a repeat with the same key sends the same bytes.
        let content = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        var request = request
        if request.headerFields[.contentLength] != nil {
            request.headerFields[.contentLength] = String(content.count)
        }
        return try await next(request, HTTPBody(content), baseURL)
    }
}

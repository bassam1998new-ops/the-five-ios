import CoreObservability
import Foundation

public struct RequestIdMiddleware: Sendable {
    public static let headerName = "X-Request-Id"

    private let observability: Observability

    public init(observability: Observability) {
        self.observability = observability
    }

    public func prepare(_ request: URLRequest) -> URLRequest {
        var prepared = request
        if headerValue(Self.headerName, in: prepared) == nil {
            prepared.setValue(UUID().uuidString, forHTTPHeaderField: Self.headerName)
        }
        return prepared
    }

    public func requestIdentifier(
        for request: URLRequest,
        response: HTTPURLResponse?
    ) -> String? {
        if let responseValue = nonempty(response?.value(forHTTPHeaderField: Self.headerName)) {
            return responseValue
        }
        return headerValue(Self.headerName, in: request)
    }

    public func recordOutcome(
        request: URLRequest,
        response: HTTPURLResponse?,
        error: (any Error)?
    ) {
        let statusCode = response?.statusCode
        let failed = error != nil || (statusCode.map { $0 >= 400 } ?? false)
        guard failed else {
            return
        }

        let requestId = requestIdentifier(for: request, response: response)
        var metadata: [String: String] = [
            "method": request.httpMethod ?? "GET",
            "path": ObservabilitySanitizer.sanitize(path: request.url?.path ?? ""),
        ]
        if let requestId {
            metadata["requestId"] = requestId
        }
        if let statusCode {
            metadata["statusCode"] = String(statusCode)
        }

        observability.addBreadcrumb(
            category: "http",
            message: Self.headerName,
            metadata: metadata
        )
        observability.captureError(
            error ?? HTTPFailure(statusCode: statusCode ?? 0),
            requestId: requestId,
            metadata: metadata
        )
    }

    private func headerValue(_ name: String, in request: URLRequest) -> String? {
        if let direct = nonempty(request.value(forHTTPHeaderField: name)) {
            return direct
        }
        guard let fields = request.allHTTPHeaderFields else {
            return nil
        }
        let target = name.lowercased()
        for (key, value) in fields where key.lowercased() == target {
            if let nonemptyValue = nonempty(value) {
                return nonemptyValue
            }
        }
        return nil
    }

    private func nonempty(_ value: String?) -> String? {
        guard let value else {
            return nil
        }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

private struct HTTPFailure: Error {
    let statusCode: Int
}

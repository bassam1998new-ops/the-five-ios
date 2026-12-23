import CoreObservability
import Foundation

public struct RequestIdMiddleware: Sendable {
    public static let headerName = "X-Request-Id"
    public static let maximumLength = 128

    private let observability: Observability

    public init(observability: Observability) {
        self.observability = observability
    }

    public func prepare(_ request: URLRequest) -> URLRequest {
        var prepared = request
        if let existing = headerValue(Self.headerName, in: prepared), Self.isValidRequestId(existing) {
            prepared.setValue(existing, forHTTPHeaderField: Self.headerName)
        } else {
            prepared.setValue(UUID().uuidString, forHTTPHeaderField: Self.headerName)
        }
        return prepared
    }

    public func requestIdentifier(
        for request: URLRequest,
        response: HTTPURLResponse?
    ) -> String? {
        let responseHeader = nonempty(response?.value(forHTTPHeaderField: Self.headerName))
        if let responseHeader, Self.isValidRequestId(responseHeader) {
            return responseHeader
        }
        let requestHeader = headerValue(Self.headerName, in: request)
        if let requestHeader, Self.isValidRequestId(requestHeader) {
            return requestHeader
        }
        return nil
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

    public static func isValidRequestId(_ value: String) -> Bool {
        if value.isEmpty || value.count > maximumLength {
            return false
        }
        if value.contains("@") {
            return false
        }
        let allowed = CharacterSet(
            charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._-:"
        )
        for scalar in value.unicodeScalars where allowed.contains(scalar) == false {
            return false
        }
        return true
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

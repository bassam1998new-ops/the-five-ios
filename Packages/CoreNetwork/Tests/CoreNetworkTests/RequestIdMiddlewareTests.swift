import CoreNetwork
import CoreObservability
import Foundation
import Testing

struct RequestIdMiddlewareTests {
    @Test func generatesUUIDWhenHeaderMissing() throws {
        let middleware = RequestIdMiddleware(observability: Observability())
        let url = try #require(URL(string: "https://example.invalid/resource"))
        let prepared = middleware.prepare(URLRequest(url: url))
        let requestId = try #require(prepared.value(forHTTPHeaderField: "X-Request-Id"))
        #expect(UUID(uuidString: requestId) != nil)
    }

    @Test func preservesExistingHeaderCaseInsensitively() throws {
        let middleware = RequestIdMiddleware(observability: Observability())
        let url = try #require(URL(string: "https://example.invalid/resource"))
        var request = URLRequest(url: url)
        request.setValue("existing-id", forHTTPHeaderField: "x-request-id")
        let prepared = middleware.prepare(request)
        #expect(prepared.value(forHTTPHeaderField: "X-Request-Id") == "existing-id")
        let extracted = middleware.requestIdentifier(for: prepared, response: nil)
        #expect(extracted == "existing-id")
    }

    @Test func extractsResponseHeaderCaseInsensitively() throws {
        let middleware = RequestIdMiddleware(observability: Observability())
        let requestURL = try #require(URL(string: "https://example.invalid/resource"))
        var request = URLRequest(url: requestURL)
        request.setValue("outgoing-id", forHTTPHeaderField: "X-Request-Id")
        let url = try #require(request.url)
        let response = try #require(
            HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["x-request-id": "response-id"]
            )
        )
        #expect(middleware.requestIdentifier(for: request, response: response) == "response-id")
    }

    @Test func replacesInvalidIncomingRequestIdsWithUUID() throws {
        let middleware = RequestIdMiddleware(observability: Observability())
        let url = try #require(URL(string: "https://example.invalid/resource"))
        let invalidValues = [
            String(repeating: "a", count: 5000),
            "person" + "@" + "example.invalid",
            "bad id",
            "id\n2",
            "",
            "   ",
        ]
        for invalid in invalidValues {
            var request = URLRequest(url: url)
            request.setValue(invalid, forHTTPHeaderField: "X-Request-Id")
            let prepared = middleware.prepare(request)
            let requestId = try #require(prepared.value(forHTTPHeaderField: "X-Request-Id"))
            #expect(requestId != invalid)
            #expect(UUID(uuidString: requestId) != nil)
        }
    }

    @Test func replacesInvalidResponseRequestIdsWithValidRequestId() throws {
        let middleware = RequestIdMiddleware(observability: Observability())
        let requestURL = try #require(URL(string: "https://example.invalid/resource"))
        var request = URLRequest(url: requestURL)
        request.setValue("outgoing-id", forHTTPHeaderField: "X-Request-Id")
        let url = try #require(request.url)
        let response = try #require(
            HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["X-Request-Id": String(repeating: "b", count: 5000)]
            )
        )
        #expect(middleware.requestIdentifier(for: request, response: response) == "outgoing-id")
    }

    @Test func staysQuietOnSuccessResponses() throws {
        let reporter = RecordingCrashReporter()
        let observability = Observability(
            crashReporter: reporter,
            analyticsTracker: NoOpAnalyticsTracker()
        )
        let middleware = RequestIdMiddleware(observability: observability)
        let requestURL = try #require(URL(string: "https://example.invalid/resource"))
        var request = URLRequest(url: requestURL)
        request.httpMethod = "GET"
        request.setValue("ok-id", forHTTPHeaderField: "X-Request-Id")
        let url = try #require(request.url)
        let response = try #require(
            HTTPURLResponse(
                url: url,
                statusCode: 204,
                httpVersion: "HTTP/1.1",
                headerFields: ["X-Request-Id": "ok-id"]
            )
        )
        middleware.recordOutcome(request: request, response: response, error: nil)
        #expect(reporter.breadcrumbs.isEmpty)
        #expect(reporter.errors.isEmpty)
    }

    @Test func clientRecordsOneSanitizedHTTPFailureWithInjectedReporter() throws {
        let reporter = RecordingCrashReporter()
        let observability = Observability(
            crashReporter: reporter,
            analyticsTracker: NoOpAnalyticsTracker()
        )
        let client = NetworkClient(observability: observability)
        let email = "person" + "@" + "example.invalid"
        let requestURL = try #require(
            URL(string: "https://example.invalid/resource?token=leak&email=\(email)")
        )
        var request = URLRequest(url: requestURL)
        request.httpMethod = "POST"
        request.setValue("fail-id", forHTTPHeaderField: "X-Request-Id")
        request.setValue("Bear" + "er " + String(repeating: "c", count: 24), forHTTPHeaderField: "Authorization")
        request.setValue("session=abc", forHTTPHeaderField: "Cookie")
        let url = try #require(request.url)
        let response = try #require(
            HTTPURLResponse(
                url: url,
                statusCode: 503,
                httpVersion: "HTTP/1.1",
                headerFields: ["X-Request-Id": "fail-id"]
            )
        )

        client.requestIdMiddleware.recordOutcome(
            request: request,
            response: response,
            error: nil,
            routeTemplate: "/resource"
        )

        #expect(reporter.breadcrumbs.count == 1)
        #expect(reporter.errors.count == 1)

        let breadcrumb = try #require(reporter.breadcrumbs.first)
        #expect(breadcrumb.metadata["requestId"] == "fail-id")
        let captured = try #require(reporter.errors.first)
        #expect(captured.requestId == "fail-id")
        #expect(captured.metadata["method"] == "POST")
        #expect(captured.metadata["statusCode"] == "503")
        #expect(captured.metadata["routeTemplate"] == "/resource")
        #expect(captured.metadata["path"] == nil)
        let combined = breadcrumb.metadata.values.joined() + captured.metadata.values.joined()
            + breadcrumb.message + captured.metadata.keys.joined()
            + captured.error.sanitizedDescription
        #expect(combined.contains("Authorization") == false)
        #expect(combined.contains("Cookie") == false)
        #expect(combined.contains("token=leak") == false)
        #expect(combined.contains(email) == false)
        #expect(captured.metadata["Authorization"] == nil)
        #expect(captured.metadata["Cookie"] == nil)
    }

    @Test func recordsSanitizedContextOnThrownError() throws {
        let reporter = RecordingCrashReporter()
        let observability = Observability(
            crashReporter: reporter,
            analyticsTracker: NoOpAnalyticsTracker()
        )
        let middleware = RequestIdMiddleware(observability: observability)
        let requestURL = try #require(URL(string: "https://example.invalid/people/Synthetic-Person?secret=abc"))
        var request = URLRequest(url: requestURL)
        request.httpMethod = "GET"
        request.setValue("throw-id", forHTTPHeaderField: "X-Request-Id")
        request.setValue("session=abc", forHTTPHeaderField: "Cookie")

        middleware.recordOutcome(
            request: request,
            response: nil,
            error: SampleNetworkError()
        )

        let breadcrumb = try #require(reporter.breadcrumbs.first)
        #expect(breadcrumb.metadata["requestId"] == "throw-id")
        let captured = try #require(reporter.errors.first)
        #expect(captured.requestId == "throw-id")
        #expect(captured.metadata["routeTemplate"] == nil)
        #expect(captured.metadata["path"] == nil)
        #expect(captured.metadata.values.joined().contains("Synthetic-Person") == false)
        #expect(captured.metadata.values.joined().contains("secret=abc") == false)
        #expect(captured.metadata["Cookie"] == nil)
        #expect(captured.error.sanitizedDescription.contains("secret=abc") == false)
    }
}

private struct SampleNetworkError: Error {}

private final class RecordingCrashReporter: CrashReporter, @unchecked Sendable {
    struct CapturedError: Sendable {
        var error: SanitizedError
        var requestId: String?
        var metadata: [String: String]
    }

    private let lock = NSLock()
    private var storedBreadcrumbs: [ObservabilityBreadcrumb] = []
    private var storedErrors: [CapturedError] = []

    var breadcrumbs: [ObservabilityBreadcrumb] {
        lock.lock()
        defer { lock.unlock() }
        return storedBreadcrumbs
    }

    var errors: [CapturedError] {
        lock.lock()
        defer { lock.unlock() }
        return storedErrors
    }

    func start(configuration: ObservabilityConfiguration) {
        _ = configuration
    }

    func addBreadcrumb(_ breadcrumb: ObservabilityBreadcrumb) {
        lock.lock()
        storedBreadcrumbs.append(breadcrumb)
        lock.unlock()
    }

    func captureError(_ error: SanitizedError, requestId: String?, metadata: [String: String]) {
        lock.lock()
        storedErrors.append(CapturedError(error: error, requestId: requestId, metadata: metadata))
        lock.unlock()
    }
}

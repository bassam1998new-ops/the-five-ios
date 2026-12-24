@testable import CoreObservability
import Foundation
import Testing

struct TransportMinimizationTests {
    @Test func arbitraryNSErrorTextAndMetadataNeverReachErrorReporter() throws {
        let reporter = RecordingCrashReporter()
        let observability = Observability(crashReporter: reporter, analyticsTracker: NoOpAnalyticsTracker())
        let privateNote = "Fictional employee asked for family leave"
        let privateURL = "https://example.invalid/people/Fictional-Person"
        let error = NSError(
            domain: privateNote,
            code: 999,
            userInfo: [
                NSLocalizedDescriptionKey: privateNote,
                NSURLErrorFailingURLStringErrorKey: privateURL,
            ]
        )
        observability.captureError(
            error,
            requestId: "synthetic-id",
            metadata: ["note": privateNote, "path": privateURL, "method": "POST", "statusCode": "503"]
        )
        let captured = try #require(reporter.errors.first)
        #expect(reporter.errors.count == 1)
        #expect(captured.metadata == ["requestId": "synthetic-id", "method": "POST", "statusCode": "503"])
        #expect(captured.error.domain == ObservabilitySanitizer.redacted)
        #expect(captured.error.code == 0)
        #expect(captured.error.sanitizedDescription == ObservabilitySanitizer.redacted)
    }

    @Test func transportCorrelationExcludesInvalidContext() throws {
        let reporter = RecordingCrashReporter()
        let observability = Observability(crashReporter: reporter, analyticsTracker: NoOpAnalyticsTracker())
        observability.recordHTTPFailure(
            URLError(.timedOut),
            requestId: "synthetic-id",
            method: "GET",
            statusCode: 503,
            routeTemplate: "/resource/{id}"
        )
        let breadcrumb = try #require(reporter.breadcrumbs.first)
        let captured = try #require(reporter.errors.first)
        #expect(reporter.breadcrumbs.count == 1)
        #expect(reporter.errors.count == 1)
        #expect(captured.requestId == "synthetic-id")
        #expect(captured.metadata == breadcrumb.metadata)
        #expect(captured.metadata["routeTemplate"] == "/resource/{id}")
        #expect(captured.error.domain == NSURLErrorDomain)
        #expect(captured.error.code == URLError.Code.timedOut.rawValue)
        #expect(captured.error.sanitizedDescription == ObservabilitySanitizer.redacted)

        observability.recordHTTPFailure(
            URLError(.badURL),
            requestId: "private note",
            method: "private note",
            statusCode: 999,
            routeTemplate: "/resource?private"
        )
        let invalid = try #require(reporter.errors.last)
        #expect(invalid.requestId == nil)
        #expect(invalid.metadata.isEmpty)
    }
}

import CoreObservability
import Foundation
import Testing

struct ObservabilityRuntimeTests {
    @Test func existingRecordAPIRemainsCallable() async {
        let observability = Observability()
        let finished = await Task.detached {
            observability.record("scaffold.ready")
            return true
        }.value
        #expect(finished)
    }

    @Test @MainActor func startRunsUnderFiftyMillisecondsOnMainThread() {
        let observability = Observability()
        let result = observability.start(
            configuration: ObservabilityConfiguration.load(from: [:]),
            crashReporter: RecordingCrashReporter(),
            analyticsTracker: RecordingAnalyticsTracker()
        )
        #expect(result.duration < .milliseconds(50))
        #expect(result.duration >= .zero)
    }

    @Test func breadcrumbsEventsAndErrorsSanitizeBeforeAdapters() throws {
        let reporter = RecordingCrashReporter()
        let tracker = RecordingAnalyticsTracker()
        let observability = Observability(
            crashReporter: reporter,
            analyticsTracker: tracker
        )
        let email = "person" + "@" + "example.invalid"
        let bearer = "Bear" + "er " + String(repeating: "b", count: 24)

        observability.track(
            "checkout.started",
            properties: [
                "Authorization": bearer,
                "path": "/pay?token=abc",
                "note": email,
            ]
        )
        observability.addBreadcrumb(
            category: "network",
            message: "failed \(bearer)",
            metadata: [
                "Cookie": "session=abc",
                "requestId": "req-1",
            ]
        )
        observability.captureError(
            SampleObservabilityError(),
            requestId: "req-1",
            metadata: [
                "Authorization": bearer,
                "email": email,
                "path": "/pay?token=abc",
            ]
        )

        let event = try #require(tracker.events.first)
        #expect(event.name == "checkout.started")
        #expect(event.properties["Authorization"] == ObservabilitySanitizer.redacted)
        #expect(event.properties["path"]?.contains("token=abc") == false)
        #expect(event.properties["note"]?.contains(email) == false)

        let breadcrumb = try #require(reporter.breadcrumbs.first)
        #expect(breadcrumb.message.contains(bearer) == false)
        #expect(breadcrumb.metadata["Cookie"] == ObservabilitySanitizer.redacted)
        #expect(breadcrumb.metadata["requestId"] == "req-1")

        let captured = try #require(reporter.errors.first)
        #expect(captured.requestId == "req-1")
        #expect(captured.metadata["Authorization"] == ObservabilitySanitizer.redacted)
        #expect(captured.metadata["email"] == ObservabilitySanitizer.redacted)
        #expect(captured.metadata["path"]?.contains("token=abc") == false)
    }
}

private struct SampleObservabilityError: Error {}

private final class RecordingCrashReporter: CrashReporter, @unchecked Sendable {
    struct CapturedError: Sendable {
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

    func captureError(_ error: any Error, requestId: String?, metadata: [String: String]) {
        _ = error
        lock.lock()
        storedErrors.append(CapturedError(requestId: requestId, metadata: metadata))
        lock.unlock()
    }
}

private final class RecordingAnalyticsTracker: AnalyticsTracker, @unchecked Sendable {
    private let lock = NSLock()
    private var storedEvents: [ObservabilityEvent] = []

    var events: [ObservabilityEvent] {
        lock.lock()
        defer { lock.unlock() }
        return storedEvents
    }

    func start(configuration: ObservabilityConfiguration) {
        _ = configuration
    }

    func track(_ event: ObservabilityEvent) {
        lock.lock()
        storedEvents.append(event)
        lock.unlock()
    }
}

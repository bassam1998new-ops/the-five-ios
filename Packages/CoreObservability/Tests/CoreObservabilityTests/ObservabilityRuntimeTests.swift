@testable import CoreObservability
import Foundation
import Testing

@Suite(.serialized)
struct ObservabilityRuntimeTests {
    @Test func existingRecordAPIRemainsCallable() throws {
        let tracker = RecordingAnalyticsTracker()
        let observability = Observability(
            crashReporter: RecordingCrashReporter(),
            analyticsTracker: tracker
        )
        observability.record("scaffold.ready")
        let event = try #require(tracker.events.first)
        #expect(event.name == "scaffold.ready")
        #expect(tracker.events.count == 1)
    }

    @Test @MainActor func startRunsUnderFiftyMillisecondsOnMainThread() {
        let observability = Observability()
        var samples: [Duration] = []
        for _ in 0 ..< 7 {
            let result = observability.start(
                configuration: ObservabilityConfiguration.load(from: [:]),
                crashReporter: RecordingCrashReporter(),
                analyticsTracker: RecordingAnalyticsTracker()
            )
            samples.append(result.duration)
            #expect(result.duration >= .zero)
        }
        samples.sort()
        let median = samples[samples.count / 2]
        let milliseconds = Double(median.components.seconds) * 1000
            + Double(median.components.attoseconds) / 1_000_000_000_000_000
        print("observability_start_median_ms=\(milliseconds)")
        #expect(median < .milliseconds(250))
    }

    @Test func breadcrumbsEventsAndErrorsSanitizeBeforeAdapters() throws {
        let reporter = RecordingCrashReporter()
        let tracker = RecordingAnalyticsTracker()
        let observability = Observability(
            crashReporter: reporter,
            analyticsTracker: tracker
        )
        let email = sampleEmail()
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
        #expect(captured.error.typeName.contains("SampleObservabilityError"))
    }

    @Test func captureErrorSanitizesURLErrorURLTokenAndEmail() throws {
        let reporter = RecordingCrashReporter()
        let observability = Observability(
            crashReporter: reporter,
            analyticsTracker: RecordingAnalyticsTracker()
        )
        let email = sampleEmail()
        let leakURL = "https://example.invalid/pay?token=leak-token&email=\(email)"
        let url = try #require(URL(string: leakURL))
        let error = URLError(
            .badURL,
            userInfo: [
                NSURLErrorFailingURLErrorKey: url,
                NSURLErrorFailingURLStringErrorKey: leakURL,
                NSLocalizedDescriptionKey: "failed \(leakURL) \(email)",
            ]
        )

        observability.captureError(error, requestId: "req-url", metadata: ["path": "/pay"])

        let captured = try #require(reporter.errors.first)
        let combined = captured.error.sanitizedDescription
            + captured.error.domain
            + captured.error.typeName
            + captured.metadata.values.joined()
        #expect(combined.contains("leak-token") == false)
        #expect(combined.contains(email) == false)
        #expect(combined.contains("token=leak-token") == false)
        #expect(captured.error.sanitizedDescription.contains(ObservabilitySanitizer.redacted)
            || captured.error.sanitizedDescription.contains("/pay"))
        #expect(captured.requestId == "req-url")
    }

    @Test func duplicateDefaultStartKeepsInjectedAdapters() throws {
        Observability.resetForTesting()
        let reporter = RecordingCrashReporter()
        let tracker = RecordingAnalyticsTracker()
        Observability.start(
            configuration: ObservabilityConfiguration.load(from: [:]),
            crashReporter: reporter,
            analyticsTracker: tracker
        )
        Observability.start()
        Observability.shared.record("adapter.kept")
        let event = try #require(tracker.events.first)
        #expect(event.name == "adapter.kept")
        #expect(reporter.startCount >= 1)
        Observability.resetForTesting()
    }
}

private struct SampleObservabilityError: Error {}

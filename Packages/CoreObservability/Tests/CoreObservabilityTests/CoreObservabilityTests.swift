import CoreObservability
import Testing

struct CoreObservabilityTests {
    @Test func recordCanRunOffTheCallingTask() async throws {
        let tracker = RecordingAnalyticsTracker()
        let observability = Observability(
            crashReporter: RecordingCrashReporter(),
            analyticsTracker: tracker
        )
        await Task.detached {
            observability.record("scaffold.ready")
        }.value
        let event = try #require(tracker.events.first)
        #expect(event.name == "scaffold.ready")
        #expect(event.properties.isEmpty)
    }
}

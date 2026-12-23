@testable import CoreObservability
import Testing

struct CoreObservabilityTests {
    @Test func recordCanRunOffTheCallingTask() async {
        let observability = Observability()
        let finished = await Task.detached {
            observability.record("scaffold.ready")
            return true
        }.value
        #expect(finished)
    }
}

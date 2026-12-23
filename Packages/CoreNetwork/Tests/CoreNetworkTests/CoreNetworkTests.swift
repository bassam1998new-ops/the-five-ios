import CoreObservability
import Testing
@testable import CoreNetwork

struct CoreNetworkTests {
    @Test func clientKeepsInjectedObservability() {
        let observability = Observability()
        let client = NetworkClient(observability: observability)
        client.observability.record("network.ready")
        #expect(type(of: client.observability) == Observability.self)
    }
}

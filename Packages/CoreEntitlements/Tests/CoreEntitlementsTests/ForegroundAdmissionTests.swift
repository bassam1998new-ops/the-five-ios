@testable import CoreEntitlements
import Testing

struct ForegroundAdmissionTests {
    @Test func backgroundRetiresQueuedAuthorizationUntilCurrentForegroundValidation() throws {
        var gate = ForegroundAdmission()
        #expect(!gate.canAdmit)
        let firstTicket = gate.transition(active: true)
        let first = try #require(firstTicket)
        #expect(!gate.canAdmit)
        let firstFinished = gate.finish(first)
        #expect(firstFinished)
        #expect(gate.canAdmit)

        _ = gate.transition(active: false)
        let staleWhenInactive = gate.finish(first)
        #expect(!staleWhenInactive)
        #expect(!gate.canAdmit)

        let secondTicket = gate.transition(active: true)
        let second = try #require(secondTicket)
        #expect(!gate.canAdmit)
        let staleWhenActive = gate.finish(first)
        #expect(!staleWhenActive)
        let secondFinished = gate.finish(second)
        #expect(secondFinished)
        #expect(gate.canAdmit)
    }
}

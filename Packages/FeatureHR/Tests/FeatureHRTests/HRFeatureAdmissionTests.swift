import CoreNetwork
@testable import FeatureHR
import Testing

@MainActor
private final class FeatureAdmissionTestState {
    var current = true
    var calls = 0
    var refreshes = 0
}

@MainActor
struct HRFeatureAdmissionTests {
    @Test func retirementIsOneShotAndDoesNotResurrectOrRetireReplacement() async throws {
        let person = try await SignedIn(.owner)
        let base = try await person.context(features: [.dina], destinations: [.management(.home)])
        let lease = HRFeatureRetirement()
        let state = FeatureAdmissionTestState()
        let context = HRFeatureContext(
            scope: base.scope, api: base.api, space: .management, organizationName: base.organizationName,
            employeeID: base.employeeID, destinations: base.destinations,
            features: base.features, language: base.language, open: base.open, report: base.report,
            account: base.account, admission: { state.current }, retirement: lease,
            refreshConfiguration: { state.refreshes += 1 }
        )
        let replacement = HRFeatureRetirement()
        context.onRetirement { state.calls += 1 }
        let removed = try #require(context.onRetirement { state.calls += 100 })
        context.removeRetirement(removed)
        #expect(context.isCurrent() && context.has(.dina) && context.can(.management(.home)))
        await context.refreshConfiguration()
        state.current = false
        #expect(!context.isCurrent() && !context.has(.dina) && !context.can(.management(.home)))
        lease.retire()
        lease.retire()
        state.current = true
        #expect(!context.isCurrent())
        context.onRetirement { state.calls += 1 }
        await context.refreshConfiguration()
        #expect(state.calls == 2 && state.refreshes == 1 && !replacement.isRetired)
    }
}

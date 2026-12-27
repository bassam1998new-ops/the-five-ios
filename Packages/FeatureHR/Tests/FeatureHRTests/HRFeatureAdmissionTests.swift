import CoreNetwork
@testable import FeatureHR
import Testing

@MainActor
struct HRFeatureAdmissionTests {
    @Test func retirementIsOneShotAndDoesNotResurrectOrRetireReplacement() async throws {
        let person = try await SignedIn(.owner)
        let base = try await person.context(features: [.dina], destinations: [.management(.home)])
        let lease = HRFeatureRetirement()
        var current = true
        var calls = 0
        var refreshes = 0
        let context = HRFeatureContext(
            scope: base.scope, api: base.api, space: .management, organizationName: base.organizationName,
            employeeID: base.employeeID, destinations: base.destinations,
            features: base.features, language: base.language, open: base.open, report: base.report,
            account: base.account, admission: { current }, retirement: lease,
            refreshConfiguration: { refreshes += 1 }
        )
        let replacement = HRFeatureRetirement()
        context.onRetirement { calls += 1 }
        let removed = try #require(context.onRetirement { calls += 100 })
        context.removeRetirement(removed)
        #expect(context.isCurrent() && context.has(.dina) && context.can(.management(.home)))
        await context.refreshConfiguration()
        current = false
        #expect(!context.isCurrent() && !context.has(.dina) && !context.can(.management(.home)))
        lease.retire()
        lease.retire()
        current = true
        #expect(!context.isCurrent())
        context.onRetirement { calls += 1 }
        await context.refreshConfiguration()
        #expect(calls == 2 && refreshes == 1 && !replacement.isRetired)
    }
}

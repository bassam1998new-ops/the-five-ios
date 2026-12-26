import CoreContracts
import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Paid payroll Finance option")
struct PaidPayrollFinanceTests {
    private let dual: Set<HRSpaceDestination> = [.management(.finance), .management(.payrollOverview)]

    private func setup(
        _ destinations: Set<HRSpaceDestination>, date: String = "2026-12-15T12:00:00Z",
        features: Set<HRServerFeature> = [.finance, .payroll, .reportCharts]
    ) async throws -> (SignedIn, PaidPayrollFinanceModel) {
        let now = try #require(ISO8601DateFormatter().date(from: date))
        let fixed = try #require(ISO8601DateFormatter().date(from: "2026-12-15T12:00:00Z"))
        let server = PreviewServer(enabling: Set(features.map(\.rawValue)), paidReportNow: fixed)
        let signedIn = try await SignedIn(.owner, server: server)
        let context = try await signedIn.context(features: features, destinations: destinations)
        return (signedIn, PaidPayrollFinanceModel(context: context, now: { now }))
    }

    @Test func noReadWithoutBothAdmittedDestinationsAndPublishedReport() async throws {
        for destinations in [Set<HRSpaceDestination>(), [.management(.finance)], [.management(.payrollOverview)]] {
            let (signedIn, model) = try await setup(destinations)
            let before = await signedIn.server.requests
            await model.load()
            #expect(!model.isOffered && model.summary.value == nil)
            #expect(await signedIn.server.requests == before)
        }
        let (signedIn, model) = try await setup(dual, features: [.finance, .payroll])
        let before = await signedIn.server.requests
        await model.load()
        #expect(!model.isOffered && model.summary.value == nil)
        #expect(await signedIn.server.requests == before)
    }

    @Test func currentCairoMonthIsNotReplacedByHistoricalPaidMonth() async throws {
        // It is already 1 December in Cairo while UTC is still 30 November.
        let (signedIn, model) = try await setup(dual, date: "2026-11-30T22:30:00Z")
        await model.load()
        let current = try #require(model.summary.value)
        #expect(current.period == "2026-12" && current.rows.isEmpty)
        #expect(await signedIn.server.requests.contains("GET /v1/reports/charts"))
        #expect(await signedIn.server.requests
            .allSatisfy { !$0.contains("/finance/summary") && !$0.contains("/billing/") })
    }

    @Test func mismatchWithCurrentCairoMonthDoesNotInventAReport() async throws {
        let (_, model) = try await setup(dual, date: "2026-11-15T12:00:00Z")
        await model.load()
        #expect(model.summary.value == nil && model.summary.problem?.kind == .unreachable)
    }

    @Test(arguments: ["finance", "payroll"])
    func omittedProtectedPayrollPartClearsPreviouslyVerifiedRead(revoked: String) async throws {
        let (signedIn, model) = try await setup(dual)
        await model.load()
        #expect(model.summary.value != nil)
        await signedIn.server.setReach(revoked, "none", for: .owner)
        await model.load()
        #expect(model.summary.value == nil && model.summary.problem?.kind == .notAvailable)
        #expect(await signedIn.server.requests.allSatisfy { !$0.contains("/finance/summary") })
    }

    @Test func aDifferentFixtureMonthUsesItsOwnCurrentCairoPeriod() async throws {
        let date = try #require(ISO8601DateFormatter().date(from: "2027-01-01T00:30:00Z"))
        let features: Set<HRServerFeature> = [.finance, .payroll, .reportCharts]
        let server = PreviewServer(enabling: Set(features.map(\.rawValue)), paidReportNow: date)
        let signedIn = try await SignedIn(.owner, server: server)
        let context = try await signedIn.context(features: features, destinations: dual)
        let model = PaidPayrollFinanceModel(context: context, now: { date })
        await model.load()
        let summary = try #require(model.summary.value)
        #expect(summary.period == "2027-01" && summary.rows.isEmpty)
    }
}

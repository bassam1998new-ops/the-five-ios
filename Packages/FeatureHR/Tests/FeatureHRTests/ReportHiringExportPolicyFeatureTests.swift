import CoreContracts
@testable import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Advisory hiring export policy respects current report admission")
struct ReportHiringExportPolicyFeatureTests {
    private func setup(
        space: HRSpace = .management,
        features: Set<HRServerFeature> = [.reports, .reportCharts],
        destinations: Set<HRSpaceDestination> = [.management(.reports)]
    ) async throws -> (SignedIn, ReportChartsModel) {
        let server = PreviewServer(enabling: ["reports", "report_charts"])
        let signedIn = try await SignedIn(.owner, server: server)
        let context = try await signedIn.context(features: features, destinations: destinations, space: space)
        return (signedIn, ReportChartsModel(context: context))
    }

    /// An already-authorized synthetic adapter result; CoreNetwork tests prove the generated wire mapping.
    private func seed(_ model: ReportChartsModel) {
        model.charts.replace(ReportCharts(
            attendance: nil, paidPayroll: nil, hiringFunnel: [],
            openRoles: ReportCharts.OpenRoles(total: 0, recruiters: []),
            hiringExportPolicy: ReportCharts.HiringExportPolicy(funnel: .allowed, recruiterLeaderboard: .blocked),
            unavailable: []
        ))
    }

    @Test func latestAdvisoryIsReadableButRetiredSessionNeverReturnsAllowed() async throws {
        let (signedIn, model) = try await setup()
        seed(model)
        #expect(await model.hiringExportStatus(for: .funnel) == .allowed)
        #expect(await model.hiringExportStatus(for: .recruiterLeaderboard) == .blocked)
        _ = await signedIn.session.signOut()
        #expect(await model.hiringExportStatus(for: .funnel) == .unavailable)
        #expect(await model.hiringExportStatus(for: .recruiterLeaderboard) == .unavailable)
    }

    @Test func missingCurrentManagementReportAdmissionDoesNotOfferEitherStatus() async throws {
        let (_, employee) = try await setup(space: .employee)
        let (_, finance) = try await setup(destinations: [.management(.finance)])
        let (_, unpublished) = try await setup(features: [.reportCharts])
        for model in [employee, finance, unpublished] {
            seed(model)
            #expect(await model.hiringExportStatus(for: .funnel) == .unavailable)
            #expect(await model.hiringExportStatus(for: .recruiterLeaderboard) == .unavailable)
        }
    }

    @Test func failedFreshReadDiscardsPriorAdvisory() async throws {
        let (signedIn, model) = try await setup()
        seed(model)
        #expect(await model.hiringExportStatus(for: .funnel) == .allowed)
        await signedIn.server.failNext("/v1/reports/charts", .offline)
        await model.load()
        #expect(model.charts.value == nil && model.charts.problem?.kind == .unreachable)
        #expect(await model.hiringExportStatus(for: .funnel) == .unavailable)
    }

    @Test func olderServerOrRevokedReportReachNeverClaimsExportPermission() async throws {
        let (signedIn, model) = try await setup()
        await model.load()
        #expect(model.charts.value?.hiringFunnel != nil)
        #expect(await model.hiringExportStatus(for: .funnel) == .unavailable)
        #expect(model.charts.value?.paidPayroll == nil)
        await signedIn.server.setReach("reports", "none", for: .owner)
        await model.load()
        #expect(model.charts.value?.hiringFunnel == nil && model.charts.value?.hiringExportPolicy == nil)
        #expect(await model.hiringExportStatus(for: .funnel) == .unavailable)
    }
}

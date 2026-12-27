import CoreContracts
import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Business page lifetime and same-scope replacement")
struct BusinessRetirementTests {
    private let features: Set<HRServerFeature> = [
        .company, .support, .audit, .reports, .reportCharts, .finance, .payroll,
    ]

    private func context(_ me: SignedIn, retirement: HRFeatureRetirement) async throws -> HRFeatureContext {
        let base = try await me.context(
            features: features, destinations: [
                .management(.settings), .management(.support), .management(.audit), .management(.reports),
                .management(.finance), .management(.payrollOverview), .management(.payrollRuns),
            ], space: .management
        )
        return HRFeatureContext(
            scope: base.scope, api: base.api, space: base.space, organizationName: base.organizationName,
            employeeID: base.employeeID, destinations: base.destinations, features: base.features,
            language: base.language, open: { _ in }, report: { _ in }, account: base.account,
            retirement: retirement
        )
    }

    @Test func aRetiredLoadCannotPublishAnOriginalLateValue() async {
        let load = LiveLoad<String>()
        load.replace("previous")
        let gate = BillingPDFGate()
        let task = Task {
            await load.load {
                await gate.hold()
                return .success("late")
            }
        }
        let arrived = await gate.waitForArrival()
        #expect(arrived)
        load.retire(APIProblem(.notAvailable))
        #expect(load.value == nil && !load.isLoading && load.problem?.kind == .notAvailable)
        gate.finish()
        _ = await task.value
        #expect(load.value == nil && load.problem?.kind == .notAvailable)
    }

    @Test func currentBusinessPagesRetireRecordsAndDraftsTogether() async throws {
        let fixed = try #require(ISO8601DateFormatter().date(from: "2026-12-15T12:00:00Z"))
        let server = PreviewServer(enabling: Set(features.map(\.rawValue)), paidReportNow: fixed)
        let me = try await SignedIn(.owner, server: server)
        let retirement = HRFeatureRetirement()
        let context = try await context(me, retirement: retirement)
        let company = CompanyModel(context: context)
        let support = SupportModel(context: context)
        await company.load()
        await support.load()
        #expect(company.settings.value != nil)
        let ticket = try #require(support.tickets.value?.tickets.first)
        let thread = support.threadModel(for: ticket)
        await thread.load()
        #expect(thread.canReply)
        company.draft[.industry] = "Synthetic unsent change"
        thread.text = "Synthetic unsent reply"
        let form = SupportFormModel(context: context, reload: support.load)
        form.subject = "Synthetic unsent subject"
        form.body = "Synthetic unsent body"

        retirement.retire()
        #expect(company.settings.value == nil && company.draft.isEmpty && !company.canWrite)
        #expect(support.tickets.value == nil && thread.thread.value == nil && !thread.canReply && thread.text.isEmpty)
        #expect(form.subject.isEmpty && form.body.isEmpty)
        let before = await server.requests
        await company.save()
        await support.load()
        await thread.send()
        #expect(await !form.save())
        #expect(await server.requests == before)
        #expect(await me.session.owns(me.scope))
    }

    @Test func retiredReportAndAuditViewsKeepNoOldAmountsCountsOrEntries() async throws {
        let fixed = try #require(ISO8601DateFormatter().date(from: "2026-12-15T12:00:00Z"))
        let server = PreviewServer(enabling: Set(features.map(\.rawValue)), paidReportNow: fixed)
        let me = try await SignedIn(.owner, server: server)
        let retirement = HRFeatureRetirement()
        let context = try await context(me, retirement: retirement)
        let audit = AuditModel(context: context)
        let report = ReportsModel(context: context)
        let charts = ReportChartsModel(context: context)
        let finance = PaidPayrollFinanceModel(context: context, now: { fixed })
        await audit.load()
        await report.load()
        await charts.load()
        await finance.load()
        #expect(audit.log.value != nil && report.reports.value != nil)
        #expect(charts.charts.value != nil && finance.summary.value != nil)

        retirement.retire()
        #expect(audit.log.value == nil && report.reports.value == nil)
        #expect(charts.charts.value == nil && finance.summary.value == nil)
        let before = await server.requests
        await audit.loadMore()
        await report.load()
        await charts.load()
        await finance.load()
        #expect(await server.requests == before)
        #expect(await me.session.owns(me.scope))
    }

    @Test func oldPayrollContextCannotReadSendOrRetireItsReplacement() async throws {
        let me = try await SignedIn(.owner, server: PreviewServer(enabling: features))
        let retirement = HRFeatureRetirement()
        let original = try await context(me, retirement: retirement)
        let overview = PayrollOverviewModel(context: original)
        let runs = PayrollRunsModel(context: original)
        await overview.load()
        await runs.load()
        await runs.loadCurrency()
        #expect(overview.hub.value != nil && runs.runs.value != nil && runs.currency.value != nil)
        let oldSession = runs.session
        let oldCommand = runs.write
        retirement.retire()
        #expect(!oldSession.isCurrent && overview.hub.value == nil)
        #expect(runs.runs.value == nil && runs.currency.value == nil && oldCommand.unconfirmedDraft == nil)
        let before = await me.server.requests
        await overview.load()
        await runs.create()
        _ = await oldCommand.send(PayrollNewRun(period: "2030-01", currency: "EGP"))
        #expect(await me.server.requests == before)

        let replacement = HRFeatureRetirement()
        let current = try await context(me, retirement: replacement)
        let fresh = PayrollRunsModel(context: current)
        await fresh.load()
        #expect(fresh.session !== oldSession && fresh.session.isCurrent && fresh.runs.value != nil)
        let stale = PayrollRunsModel(context: original)
        #expect(!stale.session.isCurrent && fresh.session.isCurrent)
        #expect(overview.hub.value == nil && runs.runs.value == nil)
        replacement.retire()
        #expect(fresh.runs.value == nil)
    }
}

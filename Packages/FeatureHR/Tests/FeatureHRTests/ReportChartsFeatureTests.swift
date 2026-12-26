import CoreContracts
import CoreNetwork
@testable import DesignSystem
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Report charts")
struct ReportChartsFeatureTests {
    private let copy = ReportChartsCopy(language: .english)

    private func model(
        _ person: PreviewPerson,
        _ features: Set<HRServerFeature> = [.reportCharts, .finance, .payroll],
        destinations: Set<HRSpaceDestination> = [.management(.finance), .management(.payrollOverview)]
    ) async throws -> (SignedIn, ReportChartsModel) {
        let fixed = try #require(ISO8601DateFormatter().date(from: "2026-12-15T12:00:00Z"))
        let server = PreviewServer(enabling: Set(features.map(\.rawValue)), paidReportNow: fixed)
        let signedIn = try await SignedIn(person, server: server)
        return try await (
            signedIn,
            ReportChartsModel(context: signedIn.context(features: features, destinations: destinations))
        )
    }

    @Test func theOwnerGetsEveryReport() async throws {
        let (_, model) = try await model(.owner)
        await model.load()
        let charts = try #require(model.charts.value)
        #expect(charts.attendance != nil && charts.paidPayroll != nil)
        #expect(charts.hiringFunnel != nil && charts.openRoles?.recruiters != nil)
    }

    @Test func reportsOnlyDoesNotRetainPayrollFiguresWithoutIndependentAccess() async throws {
        let (signedIn, model) = try await model(
            .owner,
            [.reportCharts, .payroll],
            destinations: [.management(.reports)]
        )
        await model.load()
        #expect(!model.isPaidPayrollOffered)
        #expect(model.charts.value?.attendance != nil)
        #expect(model.charts.value?.paidPayroll == nil)
        #expect(model.charts.value?.unavailable.contains(.paidPayroll) == false)
        #expect(await signedIn.server.requests.allSatisfy { !$0.contains("/finance/summary") })
    }

    @Test func eachSingleDestinationWithoutTheOtherCannotExposePayrollCharts() async throws {
        for destination in [HRSpaceDestination.management(.finance), .management(.payrollOverview)] {
            let (_, model) = try await model(.owner, destinations: [destination])
            await model.load()
            #expect(!model.isPaidPayrollOffered && model.charts.value?.paidPayroll == nil)
        }
    }

    @Test func payrollDestinationWithoutPublishedPayrollFeatureDoesNotExposeCharts() async throws {
        let (_, model) = try await model(.owner, [.reportCharts])
        await model.load()
        #expect(!model.isPaidPayrollOffered && model.charts.value?.paidPayroll == nil)
    }

    @Test func aFailedPaidChartRefreshCannotRetainPreviouslyVisibleSalaryAmounts() async throws {
        let (signedIn, model) = try await model(.owner)
        await model.load()
        #expect(model.charts.value?.paidPayroll != nil)
        await signedIn.server.failNext("/v1/reports/charts", .offline)
        await model.load()
        #expect(model.charts.value == nil && model.charts.problem?.kind == .unreachable)
    }

    @Test func nothingIsAskedWhileTheServerHasNoCharts() async throws {
        let (_, model) = try await model(.owner, [.reports])
        await model.load()
        #expect(!model.isOffered && model.charts.value == nil && model.charts.problem == nil)
    }

    @Test func aMonthWithoutPayIsNotDrawnAsZero() async throws {
        let (_, model) = try await model(.owner)
        await model.load()
        let payroll = try #require(model.charts.value?.paidPayroll)
        let pounds = try #require(payroll.series.first)
        let chart = copy.payroll(pounds, periods: payroll.periods)
        #expect(chart.entries.count == 12)
        let march = try #require(chart.entries.first { $0.id == "2026-03" })
        #expect(march.values.allSatisfy { $0.amount == nil })
        #expect(chart.reading(march) == "Net paid: Nothing paid · Employer cost: Nothing paid")
        #expect(payroll.series.map(\.currency) == ["EGP", "USD"])
    }

    @Test func anUnknownScheduleHasNoBarAndSaysSo() async throws {
        let (_, model) = try await model(.owner)
        await model.load()
        let chart = try copy.attendance(#require(model.charts.value?.attendance))
        let day = try #require(chart.entries.first { $0.id == "2026-12-04" })
        #expect(day.values.map(\.amount) == [9, 1, nil])
        #expect(chart.reading(day) == "Present: 9 · Late: 1 · Expected: Not known · No check-out: 0 · On leave: 1")
    }

    @Test func arabicKeepsWesternDigits() async throws {
        let (_, model) = try await model(.owner)
        await model.load()
        let arabic = ReportChartsCopy(language: .arabic)
        let chart = try arabic.attendance(#require(model.charts.value?.attendance))
        let day = try #require(chart.entries.first)
        #expect(day.axis == "1")
        #expect(chart.reading(day).contains("9"))
    }
}

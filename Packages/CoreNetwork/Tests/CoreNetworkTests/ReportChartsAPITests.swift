import CoreAuth
@testable import CoreNetwork
import Foundation
import Testing

private struct ReportsCredential: RefreshCredentialStore {
    let person: PreviewPerson

    func read() throws -> String? {
        person.refreshCredential
    }

    func write(_: String) throws {}
    func clear() throws {}
}

@Suite("Report charts adapter")
struct ReportChartsAPITests {
    private func charts(_ person: PreviewPerson) async throws -> ReportCharts {
        let fixed = try #require(ISO8601DateFormatter().date(from: "2026-12-15T12:00:00Z"))
        let connection = try #require(ServerConnection.preview(PreviewServer(
            enabling: ["report_charts"],
            paidReportNow: fixed
        )))
        let session = AuthSession(
            store: ReportsCredential(person: person), transport: connection.sessionTransport
        )
        guard case let .authorized(scope) = await session.restore() else { throw SessionError.signedOut }
        return try await connection.api(authorization: session).reportCharts(scope, includePaidPayroll: true).get()
    }

    @Test func amountsStayExactAndCurrenciesApart() async throws {
        let payroll = try #require(try await charts(.owner).paidPayroll)
        #expect(payroll.series.map(\.currency) == ["EGP", "USD"])
        #expect(payroll.series.last?.months.first?.net == Decimal(string: "12500"))
        #expect(payroll.series.first?.months.contains { $0.period == "2026-03" } == false)
    }

    @Test func aReportThePersonMayNotSeeIsMissingNotEmpty() async throws {
        let charts = try await charts(.employee)
        #expect(charts.attendance == nil && charts.paidPayroll == nil)
        #expect(charts.hiringFunnel == nil && charts.openRoles == nil)
        #expect(charts.unavailable.isEmpty)
    }
}

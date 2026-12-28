import CoreAuth
@testable import CoreNetwork
import Foundation
import HTTPTypes
import OpenAPIRuntime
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

    @Test func anUnavailableMarkerOverridesEvenAWellFormedPaidPayrollPayload() async throws {
        let fixed = try #require(ISO8601DateFormatter().date(from: "2026-12-15T12:00:00Z"))
        let server = PreviewServer(enabling: ["report_charts"], paidReportNow: fixed)
        let signedIn = try await SignedIn(.owner, server: server)
        let api = LiveAPI(
            serverURL: signedIn.api.serverURL, network: signedIn.api.network, authorization: signedIn.session,
            transport: ContradictoryPaidReport(server: server)
        )
        let admitted = try await api.reportCharts(signedIn.scope, includePaidPayroll: true).get()
        #expect(admitted.paidPayroll == nil && admitted.unavailable.contains(.paidPayroll))
        #expect(admitted.attendance != nil && admitted.hiringFunnel != nil)
        let refused = try await api.reportCharts(signedIn.scope, includePaidPayroll: false).get()
        #expect(refused.paidPayroll == nil && !refused.unavailable.contains(.paidPayroll))
    }

    @Test func aReportThePersonMayNotSeeIsMissingNotEmpty() async throws {
        let charts = try await charts(.employee)
        #expect(charts.attendance == nil && charts.paidPayroll == nil)
        #expect(charts.hiringFunnel == nil && charts.openRoles == nil)
        #expect(charts.unavailable.isEmpty)
    }
}

/// Preserves the real typed fixture's valid paid data but marks that component unavailable.
private struct ContradictoryPaidReport: ClientTransport {
    let server: PreviewServer

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let (response, answer) = try await server.send(request, body: body, baseURL: baseURL, operationID: operationID)
        guard operationID == "getReportsCharts", let answer else { return (response, answer) }
        let bytes = try await Data(collecting: answer, upTo: 128 * 1024)
        guard var envelope = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              var data = envelope["data"] as? [String: Any], data["paidPayroll"] != nil
        else { throw APIProblem(.unreachable) }
        data["unavailable"] = ["paidPayroll"]
        envelope["data"] = data
        return try (response, HTTPBody(JSONSerialization.data(withJSONObject: envelope)))
    }
}

import CoreAuth
@testable import CoreNetwork
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

/// Only synthetic generated-client responses. The old fixture intentionally has no advisory policy.
private enum HiringExportResponse: Sendable {
    case both, missing, partial, totalOnly, unavailableMarker, unknown, falseSuccess
}

private struct HiringPolicyWire: ClientTransport {
    let server: PreviewServer
    let scenario: HiringExportResponse

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let (response, answer) = try await server.send(request, body: body, baseURL: baseURL, operationID: operationID)
        guard operationID == "getReportsCharts", let answer else { return (response, answer) }
        let bytes = try await Data(collecting: answer, upTo: 128 * 1024)
        guard var envelope = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              var data = envelope["data"] as? [String: Any] else { throw APIProblem(.unreachable) }
        switch scenario {
        case .both, .falseSuccess:
            data["hiringExportPolicy"] = ["funnel": "allowed", "recruiterLeaderboard": "blocked"]
            if case .falseSuccess = scenario { envelope["ok"] = false }
        case .missing:
            data.removeValue(forKey: "hiringExportPolicy")
        case .partial:
            data["hiringExportPolicy"] = ["funnel": "blocked"]
        case .totalOnly:
            data.removeValue(forKey: "hiringFunnel")
            data["openRoles"] = ["total": 5]
            data["hiringExportPolicy"] = ["funnel": "allowed", "recruiterLeaderboard": "allowed"]
        case .unavailableMarker:
            data["unavailable"] = ["hiringFunnel", "openRoles"]
            data["hiringExportPolicy"] = ["funnel": "allowed", "recruiterLeaderboard": "allowed"]
        case .unknown:
            data["hiringExportPolicy"] = ["funnel": "future_unknown", "recruiterLeaderboard": "allowed"]
        }
        envelope["data"] = data
        return try (response, HTTPBody(JSONSerialization.data(withJSONObject: envelope)))
    }
}

@Suite("Generated hiring export-policy advisory")
struct ReportHiringExportPolicyAPITests {
    private func read(
        _ scenario: HiringExportResponse, includePolicy: Bool = true
    ) async throws -> Result<ReportCharts, APIProblem> {
        let server = PreviewServer(enabling: ["report_charts"])
        let signedIn = try await SignedIn(.owner, server: server)
        let api = LiveAPI(
            serverURL: signedIn.api.serverURL, network: signedIn.api.network, authorization: signedIn.session,
            transport: HiringPolicyWire(server: server, scenario: scenario)
        )
        return await api.reportCharts(
            signedIn.scope, includePaidPayroll: false, includeHiringExportPolicy: includePolicy
        )
    }

    @Test func advisoryStatusesAreIndependentAndNoPayrollAmountsAreRetained() async throws {
        let charts = try await read(.both).get()
        let policy = try #require(charts.hiringExportPolicy)
        #expect(policy.status(for: .funnel) == .allowed)
        #expect(policy.status(for: .recruiterLeaderboard) == .blocked)
        #expect(charts.paidPayroll == nil && !charts.unavailable.contains(.paidPayroll))
        let notRequested = try await read(.both, includePolicy: false).get()
        #expect(notRequested.hiringExportPolicy == nil && notRequested.paidPayroll == nil)
    }

    @Test func falseSuccessEnvelopeCannotAdmitAValidPositivePolicy() async throws {
        // The same synthetic HTTP 200 fixture as the positive test, with only the success flag false.
        let result = try await read(.falseSuccess)
        #expect(result == .failure(APIProblem(.unreachable)))
    }

    @Test func missingPolicyOrMissingComponentStatusNeverMeansAllowed() async throws {
        let old = try await read(.missing).get()
        let policy = try #require(old.hiringExportPolicy)
        #expect(policy.status(for: .funnel) == .unavailable)
        #expect(policy.status(for: .recruiterLeaderboard) == .unavailable)
        let partial = try await read(.partial).get()
        #expect(partial.hiringExportPolicy?.status(for: .funnel) == .blocked)
        #expect(partial.hiringExportPolicy?.status(for: .recruiterLeaderboard) == .unavailable)
    }

    @Test func policyCannotAdmitAHiddenOrUnavailableReportOrTotalOnlyRecruiterBoard() async throws {
        for scenario in [HiringExportResponse.totalOnly, .unavailableMarker] {
            let charts = try await read(scenario).get()
            #expect(charts.hiringExportPolicy == nil && charts.paidPayroll == nil)
        }
    }

    @Test func unknownPolicyNeverBecomesAnAllowedAdvisory() async throws {
        // A strict generated enum can refuse the entire malformed response. If the generator
        // admits an unknown enum value, the adapter must map the value to unavailable.
        switch try await read(.unknown) {
        case let .success(charts):
            #expect(charts.hiringExportPolicy?.status(for: .funnel) == .unavailable)
        case let .failure(problem):
            #expect(problem.kind == .unreachable)
        }
    }
}

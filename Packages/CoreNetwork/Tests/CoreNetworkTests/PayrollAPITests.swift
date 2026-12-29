import CoreAuth
@testable import CoreNetwork
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

/// Answers every request with one fixed `data` value, to hand the adapters a chosen answer.
private struct FixedPayrollAnswer: ClientTransport {
    let data: String
    var status = HTTPResponse.Status.ok
    var replayed = false

    func send(
        _: HTTPRequest, body _: HTTPBody?, baseURL _: URL, operationID _: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let json = #"{"ok":true,"data":\#(data),"meta":{"requestId":"1","serverTime":"2026-01-01T00:00:00Z"}}"#
        var response = HTTPResponse(status: status, headerFields: [.contentType: "application/json"])
        if replayed, let name = HTTPField.Name("Idempotency-Replayed") {
            response.headerFields[name] = "true"
        }
        return (response, HTTPBody(json))
    }
}

private extension SignedIn {
    func answering(_ transport: FixedPayrollAnswer) -> LiveAPI {
        LiveAPI(serverURL: api.serverURL, network: api.network, authorization: api.authorization, transport: transport)
    }
}

private func refusal(_ result: Result<some Any, APIProblem>) -> APIProblem.Kind? {
    if case let .failure(problem) = result {
        return problem.kind
    }
    return nil
}

private func hubAnswer(currency: String, net: Int, waiting: Int = 0) -> FixedPayrollAnswer {
    let kpis = """
    {"enrolledEmployees":1,"activeRuns":0,"pendingReviewCount":\(waiting),"pendingApprovalCount":0,
    "latestPaidNetMinor":\(net)}
    """
    return FixedPayrollAnswer(data: """
    {"orgId":"\(PreviewClock.id(1))","currency":"\(currency)","payDay":null,"kpis":\(kpis),
    "activeRun":null,"recentRuns":[]}
    """)
}

@Suite("Payroll adapter")
struct PayrollAPITests {
    private func owner() async throws -> SignedIn {
        try await SignedIn(.owner, server: PreviewServer(enabling: ["payroll"]))
    }

    @Test(arguments: [("EGP", 1_234_567, "12345.67"), ("KWD", 12345, "123.45"), ("JPY", -150, "-1.5")])
    func amountsStayExactInTheServersHundredths(currency: String, minor: Int, expected: String) async throws {
        let me = try await owner()
        let hub = try await me.answering(hubAnswer(currency: currency, net: minor)).payrollHub(me.scope).get()
        #expect(hub.latestPaidNet == Decimal(string: expected))
        #expect(hub.currency == currency)
    }

    /// Payroll totals are hundredths even where the currency has three decimals, and each currency stays apart.
    @Test func financeTotalsKeepPayrollHundredthsPerCurrency() async throws {
        let me = try await owner()
        let answer = """
        {"period":"2026-11","latestPaidPeriod":null,"totals":[\
        {"currency":"KWD","payslips":1,"grossTotalMinor":123456,"netTotalMinor":100000,\
        "deductionsTotalMinor":23456,"employerCostTotalMinor":130000},\
        {"currency":"EGP","payslips":2,"grossTotalMinor":200,"netTotalMinor":150,\
        "deductionsTotalMinor":50,"employerCostTotalMinor":250}]}
        """
        let summary = try await me.answering(FixedPayrollAnswer(data: answer)).financeSummary(me.scope).get()
        #expect(summary.totals.map(\.currency) == ["KWD", "EGP"])
        #expect(summary.totals.first?.gross == Decimal(string: "1234.56"))
        #expect(summary.totals.first?.net == 1000)
    }

    @Test func anImpossibleAnswerFailsInsteadOfShowingSomething() async throws {
        let me = try await owner()
        for bad in [hubAnswer(currency: "egp", net: 1), hubAnswer(currency: "EGP", net: 1, waiting: -1)] {
            let result = await me.answering(bad).payrollHub(me.scope)
            #expect(refusal(result) == .unreachable)
        }
    }

    @Test func onlyAMarkedRepeatMayLackTheDetails() async throws {
        let me = try await owner()
        let data = #"{"id":"\#(PreviewClock.id(799))","status":"draft"}"#
        let marked = me.answering(FixedPayrollAnswer(data: data, status: .created, replayed: true))
        let repeated = await marked.createPayrollRun(me.scope, key: UUID(), period: "2026-03", currency: "EGP")
        #expect(refusal(repeated) == .savedEarlier)

        let unmarked = me.answering(FixedPayrollAnswer(data: data, status: .created))
        let short = await unmarked.createPayrollRun(me.scope, key: UUID(), period: "2026-03", currency: "EGP")
        #expect(refusal(short) == .unreachable)
    }

    @Test func onlyACurrentMatchingCalculationIsAReceipt() async throws {
        let me = try await owner()
        let id = try #require(UUID(uuidString: PreviewClock.id(799)))
        func answer(version: String, input: Int = 7, state: String, status: String = "draft") -> FixedPayrollAnswer {
            FixedPayrollAnswer(data: """
            {"id":"\(id.uuidString.lowercased())","period":"2026-03","status":"\(status)","currency":"EGP",
            "createdBy":null,"reviewedBy":null,"reviewedAt":null,"approvedBy":null,"approvedAt":null,"paidAt":null,
            "inputVersion":\(input),"calculationVersion":\(version),"calculationState":"\(state)","calculatedAt":null,
            "totals":{"itemCount":0,"grossMinor":0,"incomeTaxMinor":0,"employeeInsuranceMinor":0,
            "employerInsuranceMinor":0,"martyrsFundMinor":0,"totalDeductionsMinor":0,"netMinor":0,
            "employerCostMinor":0},"items":[]}
            """)
        }
        for invalid in [
            answer(version: "null", state: "current"),
            answer(version: "0", input: 0, state: "current"),
            answer(version: "6", state: "current"),
            answer(version: "7", state: "stale"),
            answer(version: "7", state: "failed"),
            answer(version: "7", state: "current", status: "reviewed"),
        ] {
            let result = await me.answering(invalid).calculatePayrollRun(me.scope, key: UUID(), id: id)
            #expect(refusal(result) == .unreachable)
        }
        let valid = await me.answering(answer(version: "7", state: "current"))
            .calculatePayrollRun(me.scope, key: UUID(), id: id)
        #expect(try valid.get() == 7)
    }

    @Test func payrollNeedsCompanyWideAccessAndTheFeature() async throws {
        let employee = try await SignedIn(.employee, server: PreviewServer(enabling: ["payroll"]))
        #expect(await refusal(employee.api.payrollHub(employee.scope)) == .denied)
        let off = try await SignedIn(.owner)
        #expect(await refusal(off.api.payrollHub(off.scope)) == .notAvailable)
    }
}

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

    /// The finance page mixes payroll totals with invoices, which the server counts differently.
    @Test func financeTotalsUseTheServersUnitForEachKindOfAmount() async throws {
        let me = try await owner()
        let answer = """
        {"currency":"KWD","payrollRunsCount":1,"finalizedRunsCount":1,"grossTotalMinor":123456,\
        "netTotalMinor":100000,"deductionsTotalMinor":23456,"employerCostTotalMinor":130000,"invoicesCount":2,\
        "paidInvoicesTotalMinor":12500,"openInvoicesTotalMinor":500,"latestPaidPeriod":null}
        """
        let summary = try await me.answering(FixedPayrollAnswer(data: answer)).financeSummary(me.scope).get()
        #expect(summary.gross == Decimal(string: "1234.56"))
        #expect(summary.net == 1000)
        #expect(summary.paidInvoices == Decimal(string: "12.5"))
    }

    @Test func anImpossibleAnswerFailsInsteadOfShowingSomething() async throws {
        let me = try await owner()
        for bad in [hubAnswer(currency: "egp", net: 1), hubAnswer(currency: "EGP", net: 1, waiting: -1)] {
            let result = await me.answering(bad).payrollHub(me.scope)
            #expect(refusal(result) == .unreachable)
        }
    }

    @Test func aRepeatedCreateAnswerStillNamesTheMonth() async throws {
        let me = try await owner()
        let id = PreviewClock.id(799)
        let api = me.answering(FixedPayrollAnswer(
            data: #"{"id":"\#(id)","status":"draft"}"#, status: .created, replayed: true
        ))
        let receipt = try await api.createPayrollRun(me.scope, key: UUID(), period: "2026-03", currency: "EGP").get()
        #expect(receipt.id == UUID(uuidString: id))
        #expect(receipt.period == "2026-03" && receipt.currency == "EGP")

        let short = me.answering(FixedPayrollAnswer(data: #"{"id":"\#(id)","status":"draft"}"#, status: .created))
        let unmarked = await short.createPayrollRun(me.scope, key: UUID(), period: "2026-03", currency: "EGP")
        #expect(refusal(unmarked) == .unreachable, "only a marked repeat may be completed")
    }

    @Test func payrollNeedsCompanyWideAccessAndTheFeature() async throws {
        let employee = try await SignedIn(.employee, server: PreviewServer(enabling: ["payroll"]))
        #expect(await refusal(employee.api.payrollHub(employee.scope)) == .denied)
        let off = try await SignedIn(.owner)
        #expect(await refusal(off.api.payrollHub(off.scope)) == .notAvailable)
    }
}

import CoreAuth
@testable import CoreNetwork
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

/// Answers every request with one fixed `data` value, to hand the adapters a bad answer.
private struct FixedAnswer: ClientTransport {
    let data: String

    func send(
        _: HTTPRequest, body _: HTTPBody?, baseURL _: URL, operationID _: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let json = #"{"ok":true,"data":\#(data),"meta":{"requestId":"1","serverTime":"2026-01-01T00:00:00Z"}}"#
        let response = HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"])
        return (response, HTTPBody(json))
    }
}

private extension SignedIn {
    func answering(_ data: String) -> LiveAPI {
        LiveAPI(
            serverURL: api.serverURL, network: api.network, authorization: api.authorization,
            transport: FixedAnswer(data: data)
        )
    }
}

@Suite("Own leave and payslips")
struct EmployeeAPITests {
    private func submission(_ me: SignedIn) async throws -> LeaveSubmission {
        let start = PreviewClock.day(60)
        let end = PreviewClock.day(66)
        let quote = try await me.api.leaveWorkdays(me.scope, start: start, end: end).get()
        return try LeaveSubmission(
            typeID: #require(UUID(uuidString: PreviewLeave.annual)), startDate: start, endDate: end, reason: "Trip",
            workdays: quote.workdays, revision: quote.revision
        )
    }

    @Test func aRequestIsSentOnceAndWithdrawnOnlyByItsOwner() async throws {
        let me = try await SignedIn(.employee)
        let draft = try await submission(me)
        let key = UUID()
        await me.server.failNext("/v1/leave/requests", .answerLost)
        let lost = await me.api.createLeaveRequest(me.scope, key: key, draft)
        #expect(lost == .failure(APIProblem(.unreachable)))
        let receipt = try await me.api.createLeaveRequest(me.scope, key: key, draft).get()
        #expect(receipt.status == .pending)
        #expect(receipt.workdays == Decimal(draft.workdays))
        let mine = try await me.api.leaveRequests(me.scope, of: .me).get()
        #expect(mine.filter { $0.startDate == draft.startDate }.map(\.id) == [receipt.id])

        let other = try await SignedIn(.lead, server: me.server)
        let stolen = await other.api.cancelLeaveRequest(other.scope, key: UUID(), id: receipt.id)
        #expect(stolen.problem?.kind == .notFound)
        #expect(try await me.api.cancelLeaveRequest(me.scope, key: UUID(), id: receipt.id).get() == receipt.id)
        let again = await me.api.cancelLeaveRequest(me.scope, key: UUID(), id: receipt.id)
        #expect(again.problem?.message == "This request is no longer open.")
    }

    @Test func payslipsBelongToOnePersonAndKeepTheirDecimals() async throws {
        let me = try await SignedIn(.employee)
        let list = try await me.api.myPayslips(me.scope).get()
        let first = try #require(list.first)
        #expect(first.net == Decimal(string: "10350.5"))
        let detail = try await me.api.myPayslip(me.scope, id: first.id).get()
        #expect(detail.totalDeductions == Decimal(string: "1449.5"))
        #expect(detail.paymentMethod == .bank)

        let other = try await SignedIn(.lead, server: me.server)
        #expect(await other.api.myPayslip(other.scope, id: first.id).problem?.kind == .notFound)
        let unlinked = try await SignedIn(.office, server: me.server)
        #expect(try await unlinked.api.myPayslips(unlinked.scope).get().isEmpty)
    }

    @Test(arguments: [
        #""id":"00000000-0000-4000-8000-000000000001","period":"2026-13","currency":"EGP","net":1"#,
        #""id":"nope","period":"2026-01","currency":"EGP","net":1"#,
        #""id":"00000000-0000-4000-8000-000000000001","period":"2026-01","currency":" ","net":1"#,
    ])
    func aMalformedPayslipIsNotGuessed(row: String) async throws {
        let me = try await SignedIn(.employee)
        let api = me.answering(#"{"payslips":[{\#(row),"paidAt":null}]}"#)
        #expect(await api.myPayslips(me.scope) == .failure(APIProblem(.unreachable)))
    }

    @Test func aCountForOtherDatesIsRefused() async throws {
        let me = try await SignedIn(.employee)
        let api = me.answering(
            #"{"startDate":"2026-01-02","endDate":"2026-01-02","workdays":1,"revision":"a","standardWeekendDays":0}"#
        )
        let answer = await api.leaveWorkdays(me.scope, start: "2026-01-01", end: "2026-01-02")
        #expect(answer == .failure(APIProblem(.unreachable)))
    }

    @Test func thePDFIsOfferedOnlyWhenOnAndMustBeAPDF() async throws {
        let off = try await SignedIn(.employee)
        let id = try #require(try await off.api.myPayslips(off.scope).get().first?.id)
        let refused = await off.api.myPayslipPDF(off.scope, id: id) { _ in Data() }
        #expect(refused.problem?.kind == .notAvailable)

        let on = try await SignedIn(.employee, server: PreviewServer(enabling: ["payslip_pdf"]))
        let page = await on.api.myPayslipPDF(on.scope, id: id) { _ in Data("<html>".utf8) }
        #expect(page == .failure(APIProblem(.unreachable)))
        let file = await on.api.myPayslipPDF(on.scope, id: id) { _ in Data("%PDF-1.7".utf8) }
        #expect(try file.get() == Data("%PDF-1.7".utf8))
    }
}

private extension Result where Failure == APIProblem {
    var problem: APIProblem? {
        if case let .failure(problem) = self {
            return problem
        }
        return nil
    }
}

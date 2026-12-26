import CoreAuth
@testable import CoreNetwork
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

private struct RosterAnswer: ClientTransport {
    let data: String

    func send(
        _: HTTPRequest, body _: HTTPBody?, baseURL _: URL, operationID _: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let wrapper = #"{"ok":true,"data":\#(data),"meta":{"requestId":"qa","serverTime":"2026-12-26T00:00:00Z"}}"#
        return (.init(status: .ok, headerFields: [.contentType: "application/json"]), HTTPBody(wrapper))
    }
}

@Suite("Payroll roster wire metadata")
struct PayrollRosterAPITests {
    private let profile = UUID()
    private let employee = UUID()

    private func item(enrollment: String, basis: String = "hourly", effective: String = "\"2026-12-01\"") -> String {
        """
        {"id":"\(profile)","employeeId":"\(employee)","enrollmentStatus":"\(enrollment)","active":true,
        "baseSalaryMinor":125075,"currency":"EGP","paymentMethod":"wallet","calcMethod":"\(basis)",
        "effectiveFrom":\(effective),"updatedAt":"2026-12-26T00:00:00Z"}
        """
    }

    private func answer(_ me: SignedIn, items: [String], page: Int = 1, limit: Int = 2) -> LiveAPI {
        let data = """
        {"items":[\(items.joined(separator: ","))],"page":\(page),"limit":\(limit),"total":null,"hasMore":false}
        """
        return LiveAPI(serverURL: me.api.serverURL, network: me.api.network, authorization: me.api.authorization,
                       transport: RosterAnswer(data: data))
    }

    @Test(arguments: [
        ("confirmed", "hourly"),
        ("needs_review", "daily"),
        ("excluded", "monthly"),
        ("new_word", "new_basis"),
    ])
    func keepsKnownStatesWithoutInventingUnknownWording(enrollment: String, basis: String) async throws {
        let me = try await SignedIn(.owner)
        let page = try await answer(me, items: [item(enrollment: enrollment, basis: basis)])
            .payrollEmployees(me.scope, page: 1, limit: 2).get()
        let row = try #require(page.items.first)
        #expect(row.id == profile && row.employeeID == employee)
        #expect(row.baseSalary == Decimal(string: "1250.75"))
        #expect(row.enrollment.rawValue == (enrollment == "new_word" ? "unknown" : enrollment))
        #expect(row.calculation.rawValue == (basis == "new_basis" ? "unknown" : basis))
        #expect(row.effectiveFrom == "2026-12-01" && row.method == .wallet && page.total == nil)
    }

    @Test func rejectsDuplicateWrongPageOrMalformedEffectiveDate() async throws {
        let me = try await SignedIn(.owner)
        let valid = item(enrollment: "confirmed")
        let invalid = [
            answer(me, items: [valid, valid]),
            answer(me, items: [valid], page: 2),
            answer(me, items: [valid], limit: 5),
            answer(me, items: [item(enrollment: "confirmed", effective: "\"2026-02-31\"")]),
        ]
        for api in invalid {
            guard case let .failure(problem) = await api.payrollEmployees(me.scope, page: 1, limit: 2) else {
                Issue.record("Invalid payroll page accepted")
                continue
            }
            #expect(problem.kind == .unreachable)
        }
    }
}

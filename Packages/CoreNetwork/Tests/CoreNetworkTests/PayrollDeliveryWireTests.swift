import CoreAuth
@testable import CoreNetwork
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

private struct DeliveryAnswer: ClientTransport {
    let data: String

    func send(
        _: HTTPRequest, body _: HTTPBody?, baseURL _: URL, operationID _: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let envelope = #"{"ok":true,"data":\#(data),"meta":{"requestId":"qa","serverTime":"2026-12-26T00:00:00Z"}}"#
        return (.init(status: .ok, headerFields: [.contentType: "application/json"]), HTTPBody(envelope))
    }
}

@Suite("Payroll delivery generated response")
struct PayrollDeliveryWireTests {
    private let run = UUID()
    private let employee = UUID()

    private func item(id: UUID = UUID(), status: String) -> String {
        """
        {"itemId":"\(id)","employeeId":"\(employee)","employeeName":"Sample","emailStatus":"\(status)","emailedAt":null}
        """
    }

    private func api(
        _ me: SignedIn, rows: [String], sent: Int, failed: Int, pending: Int, id: UUID? = nil,
        period: String = "2026-12"
    ) -> LiveAPI {
        let data = """
        {"runId":"\(id ?? run)","period":"\(period)","counts":{"total":\(rows.count),
        "sent":\(sent),"failed":\(failed),"pending":\(pending)},"items":[\(rows.joined(separator: ","))]}
        """
        return LiveAPI(serverURL: me.api.serverURL, network: me.api.network, authorization: me.api.authorization,
                       transport: DeliveryAnswer(data: data))
    }

    @Test func mapsExactStatusesWithoutCallingUnknownDelivered() async throws {
        let me = try await SignedIn(.owner)
        let rows = ["sent", "delivered", "failed", "bounced", "pending", "new_status"].map { item(status: $0) }
        let answer = try await api(me, rows: rows, sent: 2, failed: 2, pending: 2).payrollDelivery(me.scope, id: run)
            .get()
        #expect(answer.runID == run && answer.period == "2026-12" && answer.total == 6)
        #expect(answer.items.map(\.status) == [.sent, .delivered, .failed, .bounced, .pending, .other])
    }

    @Test func mismatchedCountsDuplicateIdsWrongRunAndBadPeriodFailClosed() async throws {
        let me = try await SignedIn(.owner)
        let first = item(status: "sent")
        for invalid in [
            api(me, rows: [first], sent: 0, failed: 1, pending: 0),
            api(me, rows: [first, first], sent: 2, failed: 0, pending: 0),
            api(me, rows: [first], sent: 1, failed: 0, pending: 0, id: UUID()),
            api(me, rows: [first], sent: 1, failed: 0, pending: 0, period: "2026-13"),
        ] {
            guard case let .failure(problem) = await invalid.payrollDelivery(me.scope, id: run) else {
                Issue.record("Untrusted delivery response accepted")
                continue
            }
            #expect(problem.kind == .unreachable)
        }
    }
}

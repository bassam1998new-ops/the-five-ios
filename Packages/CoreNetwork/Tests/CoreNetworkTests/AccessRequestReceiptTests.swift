import CoreAuth
@testable import CoreNetwork
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

private struct FixedAccessRequestAnswer: ClientTransport {
    let ok: Bool
    let data: String

    func send(
        _: HTTPRequest, body _: HTTPBody?, baseURL _: URL, operationID _: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let json = #"{"ok":\#(ok),"data":\#(data),"meta":{"requestId":"1","serverTime":"2026-01-01T00:00:00Z"}}"#
        return (HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]), HTTPBody(json))
    }
}

@Suite("Access request receipts")
struct AccessRequestReceiptTests {
    private func answer(
        _ me: SignedIn, ok: Bool = true, id: String = "synthetic-request", section: String = "reports",
        status: String = "pending", count: Int = 1
    ) -> LiveAPI {
        let response = #"{"id":"\#(id)","section":"\#(section)","status":"\#(status)","grantorCount":\#(count)}"#
        return LiveAPI(
            serverURL: me.api.serverURL, network: me.api.network, authorization: me.api.authorization,
            transport: FixedAccessRequestAnswer(ok: ok, data: response)
        )
    }

    @Test func onlyTheExactPendingReceiptIsAccepted() async throws {
        let me = try await SignedIn(.lead)
        let key = UUID()
        let draft = AccessAskDraft(section: "reports", note: "Synthetic request")
        for response in [
            answer(me, ok: false), answer(me, id: " "), answer(me, section: "finance"),
            answer(me, status: "approved"), answer(me, count: -1), answer(me, count: 9_007_199_254_740_992),
        ] {
            let result = await response.createAccessRequest(me.scope, key: key, draft)
            guard case let .failure(problem) = result else {
                Issue.record("A contradictory access response was accepted")
                continue
            }
            #expect(problem.kind == .unreachable)
        }
        let receipt = try await answer(me).createAccessRequest(me.scope, key: key, draft).get()
        #expect(receipt == AccessRequestReceipt(id: "synthetic-request", section: "reports", grantorCount: 1))
    }
}

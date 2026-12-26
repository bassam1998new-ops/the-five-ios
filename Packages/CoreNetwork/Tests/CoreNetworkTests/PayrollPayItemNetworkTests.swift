import CoreAuth
@testable import CoreNetwork
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

/// Fictional envelope injected below the generated client, including mismatched and unusable data.
private struct PayItemTransport: ClientTransport {
    let data: String
    func send(_: HTTPRequest, body _: HTTPBody?, baseURL _: URL, operationID _: String) async throws
        -> (HTTPResponse, HTTPBody?)
    {
        let envelope = #"{"ok":true,"data":\#(data),"meta":{"requestId":"qa","serverTime":"2026-01-01T00:00:00Z"}}"#
        return (.init(status: .ok, headerFields: [.contentType: "application/json"]), HTTPBody(envelope))
    }
}

@Suite("Generated per-person payroll operations")
struct PayrollPayItemNetworkTests {
    private let subject = PayItemSubject(run: UUID(), employee: UUID())

    private func data(_ subject: PayItemSubject, version: Int = 2, block: String = "null",
                      rows: [String] = []) -> String
    {
        """
        {"runId":"\(subject.run)","employeeId":"\(subject.employee)","period":"2026-12","currency":"EGP",
        "inputVersion":\(version),"needsCalculation":false,"blocked":\(block),"items":[\(rows.joined(separator: ","))]}
        """
    }

    private func answering(_ text: String, as me: SignedIn) -> LiveAPI {
        LiveAPI(serverURL: me.api.serverURL, network: me.api.network, authorization: me.api.authorization,
                transport: PayItemTransport(data: text))
    }

    @Test func wrongPersonWrongRunAndDuplicateIDsNeverShowPay() async throws {
        let owner = try await SignedIn(.owner)
        let item = """
        {"id":"\(UUID())","type":"reimbursement","label":"Expenses","amountMinor":101,"currency":"EGP",
        "totalMinor":null,"remainingMinor":null,"canChange":false,"canRemove":false}
        """
        for body in [
            data(.init(run: UUID(), employee: subject.employee)),
            data(.init(run: subject.run, employee: UUID())),
            data(subject, rows: [item, item]),
            data(subject, version: 0),
        ] {
            let result = await answering(body, as: owner).payItems(owner.scope, subject)
            guard case let .failure(problem) = result else { Issue.record("untrusted payroll reached UI"); continue }
            #expect(problem.kind == .unreachable)
        }
    }

    @Test(arguments: ["read_only", "locked", "not_draft", "correction"])
    func serverBlocksKeepReadOnlyRowsAndRejectDrafts(block: String) async throws {
        let owner = try await SignedIn(.owner)
        let snapshot = try await answering(data(subject, block: "\"\(block)\""), as: owner)
            .payItems(owner.scope, subject).get()
        #expect(snapshot.blocked?.rawValue == block)
        #expect(PayItemIntent(
            snapshot: snapshot,
            change: .add(kind: .bonus, label: "Test", minor: 1, installments: nil)
        ) == nil)
    }

    @Test func receiptsMustBindTheRunPersonAndAdvanceTheVersion() async throws {
        let owner = try await SignedIn(.owner)
        let previous = try await answering(data(subject), as: owner).payItems(owner.scope, subject).get()
        let intent = try #require(PayItemIntent(snapshot: previous,
                                                change: .add(kind: .bonus, label: "Test", minor: 1, installments: nil)))
        for body in [data(subject), data(.init(run: subject.run, employee: UUID()), version: 3)] {
            let result = await answering(body, as: owner).changePayItem(owner.scope, key: UUID(), intent)
            guard case let .failure(problem) = result else { Issue.record("invalid receipt accepted"); continue }
            #expect(problem.kind == .unreachable)
        }
    }
}

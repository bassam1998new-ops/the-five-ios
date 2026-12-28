@testable import CoreNetwork
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

private actor ShiftTemplateWireRecorder: ClientTransport {
    let server: PreviewServer
    private(set) var bodies: [String] = []
    private let badReceipt: Bool

    init(_ server: PreviewServer, badReceipt: Bool = false) {
        self.server = server
        self.badReceipt = badReceipt
    }

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let bytes: Data? = if let body { try await Data(collecting: body, upTo: 1024 * 1024) } else { nil }
        if let bytes, operationID.hasPrefix("postAttendanceShiftsIdTemplate") {
            let text = try #require(String(data: bytes, encoding: .utf8))
            bodies.append(text)
        }
        let (response, content) = try await server.send(request, body: bytes.map { HTTPBody($0) }, baseURL: baseURL,
                                                        operationID: operationID)
        guard badReceipt, operationID == "postAttendanceShiftsIdTemplate",
              let content else { return (response, content) }
        let data = try await Data(collecting: content, upTo: 1024 * 1024)
        var envelope = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var receipt = try #require(envelope["data"] as? [String: Any])
        receipt["version"] = 3
        envelope["data"] = receipt
        return try (response, HTTPBody(JSONSerialization.data(withJSONObject: envelope)))
    }
}

@Suite("Reviewed shared shift template")
struct ShiftTemplateNetworkTests {
    private func api(_ owner: SignedIn, transport: ShiftTemplateWireRecorder) -> LiveAPI {
        LiveAPI(serverURL: owner.api.serverURL, network: owner.api.network, authorization: owner.api.authorization,
                transport: transport)
    }

    @Test func pagesAndExactReceiptUseRequiredNullsAndSameKey() async throws {
        let id = try #require(UUID(uuidString: PreviewShiftTemplate.shiftID))
        let owner = try await SignedIn(.owner, server: PreviewServer(enabling: ["attendance_team"]))
        let transport = ShiftTemplateWireRecorder(owner.server)
        let api = api(owner, transport: transport)
        let details = try await api.shiftTemplate(owner.scope, shift: id).get()
        #expect(details.template.name == "Morning")
        var edit = details.template
        edit.name = "Reviewed Morning"
        edit.placeID = nil
        edit.paidHours = nil
        edit.overtimeAfterHours = nil
        edit.hasBreak = true
        edit.weekdayHours = [.init(day: 0, start: "10:00", end: "18:00")]
        let first = try await api.previewShiftTemplate(owner.scope, shift: id, edit: edit).get()
        #expect(first.people.count == 25 && first.nextOffset == 25)
        #expect(first.confirmation(reviewed: false) == nil)
        let second = try await api.previewShiftTemplate(owner.scope, shift: id, edit: edit, after: first).get()
        let whole = try #require(first.appending(second))
        #expect(whole.nextOffset == nil && whole.people.count == 26)
        #expect(whole.appending(second) == nil)
        let confirmation = try #require(whole.confirmation(reviewed: true))
        let key = UUID()
        await owner.server.failNext("/template", .answerLost)
        guard case let .failure(problem) = await api.applyShiftTemplate(owner.scope, key: key, confirmation) else {
            Issue.record("expected unknown write outcome")
            return
        }
        #expect(problem.leavesWriteUnconfirmed)
        let receipt = try await api.applyShiftTemplate(owner.scope, key: key, confirmation).get()
        #expect(receipt.operationID == key && receipt.shiftID == id && receipt.targetCount == 26)
        #expect(try await api.shiftTemplate(owner.scope, shift: id).get().template.name == edit.name)
        let bodies = await transport.bodies
        try #require(bodies.count == 4)
        #expect(bodies[2] == bodies[3])
        let firstBody = try #require(JSONSerialization.jsonObject(with: Data(bodies[0].utf8)) as? [String: Any])
        let fields = try #require(firstBody["edit"] as? [String: Any])
        #expect(firstBody["previousToken"] is NSNull)
        #expect(fields["placeId"] is NSNull && fields["paidHours"] is NSNull && fields["overtimeAfterHours"] is NSNull)
        let keys = await owner.server.writeKeys
        #expect(keys == [key.uuidString.lowercased(), key.uuidString.lowercased()])
        await owner.server.setReach("fingerprint", "self", for: .owner)
        guard case let .failure(denied) = await api.applyShiftTemplate(owner.scope, key: key, confirmation) else {
            Issue.record("revoked caller received a stored receipt")
            return
        }
        #expect(denied.kind == .denied)
    }

    @Test func teamOnlyAndWrongShiftNeverReadAFullTemplate() async throws {
        let id = try #require(UUID(uuidString: PreviewShiftTemplate.shiftID))
        let server = PreviewServer(enabling: ["attendance_team"])
        let lead = try await SignedIn(.lead, server: server)
        guard case let .failure(refused) = await lead.api.shiftTemplate(lead.scope, shift: id) else {
            Issue.record("team-only caller received the template")
            return
        }
        #expect(refused.kind == .denied)
        let owner = try await SignedIn(.owner, server: server)
        guard case let .failure(problem) = await owner.api.shiftTemplate(owner.scope, shift: UUID()) else {
            Issue.record("wrong shift returned another template")
            return
        }
        #expect(problem.kind == .notFound)
    }

    @Test func anotherAcceptedEditInvalidatesTheEarlierPreview() async throws {
        let id = try #require(UUID(uuidString: PreviewShiftTemplate.shiftID))
        let actor = try await SignedIn(.owner, server: PreviewServer(enabling: ["attendance_team"]))
        var original = try await actor.api.shiftTemplate(actor.scope, shift: id).get().template
        original.name = "Original change"
        let first = try await actor.api.previewShiftTemplate(actor.scope, shift: id, edit: original).get()
        let old = try #require(first.confirmation(reviewed: true))
        original.name = "Newer change"
        let newer = try await actor.api.previewShiftTemplate(actor.scope, shift: id, edit: original).get()
        let confirmed = try #require(newer.confirmation(reviewed: true))
        _ = try await actor.api.applyShiftTemplate(actor.scope, key: UUID(), confirmed).get()
        guard case let .failure(problem) = await actor.api.applyShiftTemplate(actor.scope, key: UUID(), old) else {
            Issue.record("stale earlier preview was accepted")
            return
        }
        #expect(problem.kind == .conflict)
        #expect(try await actor.api.shiftTemplate(actor.scope, shift: id).get().template.name == original.name)
    }

    @Test func wrongVersionIsNeverAConfirmedReceipt() async throws {
        let id = try #require(UUID(uuidString: PreviewShiftTemplate.shiftID))
        let owner = try await SignedIn(.owner, server: PreviewServer(enabling: ["attendance_team"]))
        let api = api(owner, transport: ShiftTemplateWireRecorder(owner.server, badReceipt: true))
        var edit = try await api.shiftTemplate(owner.scope, shift: id).get().template
        edit.name = "Renamed"
        let preview = try await api.previewShiftTemplate(owner.scope, shift: id, edit: edit).get()
        let confirmation = try #require(preview.confirmation(reviewed: true))
        guard case let .failure(problem) = await api.applyShiftTemplate(owner.scope, key: UUID(), confirmation) else {
            Issue.record("wrong receipt version was treated as saved")
            return
        }
        #expect(problem.leavesWriteUnconfirmed)
    }
}
